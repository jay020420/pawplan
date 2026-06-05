// 이 파일은 animalclinicfee.or.kr 스냅샷을 비용 예측 엔진이 쓰기 쉬운 기준값으로 요약합니다.
// 원본 JSON은 시도/시군구까지 크기 때문에, 엔진에는 체중대별 주요 공개 진료비 앵커만 넘깁니다.

import { existsSync, readFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

type PriceRow = {
  itemKey: string;
  midPrice: number | null;
  avgPrice: number | null;
  minPrice: number | null;
  maxPrice: number | null;
};

type FeeItem = {
  key: string;
  category: string;
  label: string;
};

type ClinicFeeSnapshot = {
  source: {
    pageUrl: string;
    scrapedAt: string;
  };
  items: FeeItem[];
  nationalPrices: PriceRow[];
  sidoPrices: PriceRow[];
  districtPrices: PriceRow[];
};

type PriceReference = {
  itemKey: string;
  label: string;
  price: number;
  sourceLevel: "national" | "sido_median" | "district_median";
};

export type ClinicFeeModel = {
  available: boolean;
  source: {
    label: string;
    url: string;
    scrapedAt: string | null;
  };
  weightBracketKg: 5 | 10 | 20;
  weightAnimalTypeCode: "ANITY00006" | "ANITY00007" | "ANITY00008";
  plannedCareMonthlyAnchor: number;
  riskReserveMonthlyAnchor: number;
  components: {
    consultationAnnual: number;
    vaccinationAnnual: number;
    preventionAnnual: number;
    diagnosticAnnual: number;
    eventReserveBasis: number;
  };
  selectedPrices: PriceReference[];
  missingItemKeys: string[];
};

const snapshotPath = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  "../../data/animal-clinic-fees.json",
);

const sourceLabel = "동물병원 진료비용 현황 조사 공개";
const sourceUrl = "https://animalclinicfee.or.kr/info/payInfo.do";

let cachedSnapshot: ClinicFeeSnapshot | null | undefined;

// 공개 진료비 스냅샷 JSON을 한 번만 읽어 메모리에 보관합니다.
// 파일이 없는 배포 환경에서도 예측 엔진이 죽지 않도록 null을 캐시해 이후 호출을 빠르게 통과시킵니다.
function loadSnapshot() {
  if (cachedSnapshot !== undefined) return cachedSnapshot;
  if (!existsSync(snapshotPath)) {
    cachedSnapshot = null;
    return cachedSnapshot;
  }

  cachedSnapshot = JSON.parse(
    readFileSync(snapshotPath, "utf8"),
  ) as ClinicFeeSnapshot;
  return cachedSnapshot;
}

// 원본 행에는 중간값, 평균, 최소, 최대가 모두 있을 수도 있고 일부만 있을 수도 있습니다.
// 예측 기준값에는 대표성이 가장 좋은 중간값을 우선 쓰고, 없으면 평균/최소/최대 순서로 대체합니다.
function priceValue(row: PriceRow) {
  return row.midPrice ?? row.avgPrice ?? row.minPrice ?? row.maxPrice ?? null;
}

// 여러 지역 가격 중 대표값을 고를 때 쓰는 단순 중앙값 계산입니다.
// 0이나 비정상 숫자는 공개 데이터 누락값으로 보고 제외합니다.
function median(values: number[]) {
  const sorted = values
    .filter((value) => Number.isFinite(value) && value > 0)
    .sort((left, right) => left - right);
  if (sorted.length === 0) return null;
  return sorted[Math.floor(sorted.length / 2)];
}

// 스냅샷의 itemKey를 사용자가 이해할 수 있는 진료 항목 라벨로 바꿉니다.
// 항목 메타데이터가 누락된 경우에는 디버깅이 가능하도록 원래 key를 그대로 반환합니다.
function itemLabel(snapshot: ClinicFeeSnapshot, itemKey: string) {
  return snapshot.items.find((item) => item.key === itemKey)?.label ?? itemKey;
}

// 특정 진료 항목의 기준 가격을 전국값, 시도 중앙값, 시군구 중앙값 순서로 찾습니다.
// 더 넓은 범위의 값이 있으면 지역 편차보다 안정적인 기준으로 보고 우선 사용합니다.
function referenceFor(
  snapshot: ClinicFeeSnapshot,
  itemKey: string,
): PriceReference | null {
  const national = snapshot.nationalPrices.find(
    (row) => row.itemKey === itemKey,
  );
  const nationalPrice = national ? priceValue(national) : null;
  if (nationalPrice && nationalPrice > 0) {
    return {
      itemKey,
      label: itemLabel(snapshot, itemKey),
      price: nationalPrice,
      sourceLevel: "national",
    };
  }

  const sidoMedian = median(
    snapshot.sidoPrices
      .filter((row) => row.itemKey === itemKey)
      .map((row) => priceValue(row) ?? 0),
  );
  if (sidoMedian) {
    return {
      itemKey,
      label: itemLabel(snapshot, itemKey),
      price: sidoMedian,
      sourceLevel: "sido_median",
    };
  }

  const districtMedian = median(
    snapshot.districtPrices
      .filter((row) => row.itemKey === itemKey)
      .map((row) => priceValue(row) ?? 0),
  );
  if (districtMedian) {
    return {
      itemKey,
      label: itemLabel(snapshot, itemKey),
      price: districtMedian,
      sourceLevel: "district_median",
    };
  }

  return null;
}

// 반려견 체중을 공개 진료비 사이트의 체중대 코드로 변환합니다.
// 사이트가 5kg, 10kg, 20kg 구간을 쓰므로 예측 엔진도 같은 기준으로 매핑합니다.
function dogWeightBracket(weightKg: number): {
  bracket: 5 | 10 | 20;
  animalTypeCode: "ANITY00006" | "ANITY00007" | "ANITY00008";
} {
  if (weightKg <= 7.5) return { bracket: 5, animalTypeCode: "ANITY00006" };
  if (weightKg <= 15) return { bracket: 10, animalTypeCode: "ANITY00007" };
  return { bracket: 20, animalTypeCode: "ANITY00008" };
}

// 선택된 진료 항목 가격을 연간/이벤트 기준 비용으로 합산합니다.
// missing 배열은 호출부에서 별도로 채우므로 이 함수는 값이 있는 항목만 더하는 역할에 집중합니다.
function sumPrices(
  refs: readonly (PriceReference | null)[],
  missing: string[],
  weight = 1,
) {
  return refs.reduce((sum, ref) => {
    if (!ref) return sum;
    return sum + ref.price * weight;
  }, 0);
}

// 기대했던 항목 중 가격 기준을 찾지 못한 key를 missing 목록에 기록합니다.
// 예측 결과 설명에서 어떤 공개 데이터가 빠졌는지 확인할 수 있게 하는 진단용 정보입니다.
function addMissing(
  missing: string[],
  itemKeys: readonly string[],
  refs: readonly (PriceReference | null)[],
) {
  refs.forEach((ref, index) => {
    if (!ref) missing.push(itemKeys[index]);
  });
}

// 스냅샷 파일이 없거나 읽을 수 없을 때 반환하는 안전한 빈 모델입니다.
// 비용 예측은 계속 실행하되 공개 진료비 앵커가 없다는 사실을 available=false로 노출합니다.
function unavailableModel(weightKg: number): ClinicFeeModel {
  const weight = dogWeightBracket(weightKg);
  return {
    available: false,
    source: {
      label: sourceLabel,
      url: sourceUrl,
      scrapedAt: null,
    },
    weightBracketKg: weight.bracket,
    weightAnimalTypeCode: weight.animalTypeCode,
    plannedCareMonthlyAnchor: 0,
    riskReserveMonthlyAnchor: 0,
    components: {
      consultationAnnual: 0,
      vaccinationAnnual: 0,
      preventionAnnual: 0,
      diagnosticAnnual: 0,
      eventReserveBasis: 0,
    },
    selectedPrices: [],
    missingItemKeys: [],
  };
}

// 공개 진료비 스냅샷을 비용 예측 엔진의 월간 예방관리비와 돌발진료 예비비 기준으로 변환합니다.
// 체중대별 진찰/예방접종/예방약/검사/처치 항목을 골라 설명 가능한 앵커값을 만듭니다.
export function buildClinicFeeModel(weightKg: number): ClinicFeeModel {
  const snapshot = loadSnapshot();
  if (!snapshot) return unavailableModel(weightKg);

  const weight = dogWeightBracket(weightKg);
  const dogWeightSuffix = weight.animalTypeCode;
  const missing: string[] = [];
  const refs: PriceReference[] = [];

  // 동일한 항목을 여러 비용 묶음에서 참조하더라도 선택 가격 목록에는 한 번씩 축적합니다.
  // 누락 여부는 아래 addMissing에서 항목 그룹별로 따로 계산합니다.
  const lookup = (itemKey: string) => {
    const ref = referenceFor(snapshot, itemKey);
    if (ref) refs.push(ref);
    return ref;
  };

  const consultationKeys = [
    `MEDIT00001:${dogWeightSuffix}`,
    `MEDIT00002:${dogWeightSuffix}`,
  ] as const;
  const vaccinationKeys = [
    "MEDIT00005:ANITY00001",
    "MEDIT00007:none",
    "MEDIT00008:none",
    "MEDIT00009:none",
    "MEDIT00012:none",
  ] as const;
  const preventionKeys = [
    "MEDIT00018:none",
    "MEDIT00019:none",
    "MEDIT00020:none",
  ] as const;
  const diagnosticKeys = [
    "MEDIT00010:none",
    "MEDIT00013:none",
    "MEDIT00014:none",
  ] as const;
  const eventKeys = [
    `MEDIT00004:${dogWeightSuffix}`,
    `MEDIT00011:${dogWeightSuffix}`,
    `MEDIT00015:${dogWeightSuffix}`,
    `MEDIT00016:${dogWeightSuffix}`,
    `MEDIT00017:${dogWeightSuffix}`,
  ] as const;

  const consultationRefs = consultationKeys.map(lookup);
  const vaccinationRefs = vaccinationKeys.map(lookup);
  const preventionRefs = preventionKeys.map(lookup);
  const diagnosticRefs = diagnosticKeys.map(lookup);
  const eventRefs = eventKeys.map(lookup);

  addMissing(missing, consultationKeys, consultationRefs);
  addMissing(missing, vaccinationKeys, vaccinationRefs);
  addMissing(missing, preventionKeys, preventionRefs);
  addMissing(missing, diagnosticKeys, diagnosticRefs);
  addMissing(missing, eventKeys, eventRefs);

  const consultationAnnual = sumPrices(consultationRefs, missing);
  const vaccinationAnnual =
    sumPrices(vaccinationRefs.slice(0, 2), missing) +
    sumPrices(vaccinationRefs.slice(2), missing, 0.35);
  const preventionAnnual =
    (preventionRefs[0]?.price ?? 0) * 6 +
    (preventionRefs[1]?.price ?? 0) * 4 +
    (preventionRefs[2]?.price ?? 0) * 2;
  const diagnosticAnnual = sumPrices(diagnosticRefs, missing, 0.5);

  const hospitalizationDaily = eventRefs[0]?.price ?? 0;
  const xray = eventRefs[1]?.price ?? 0;
  const ultrasound = eventRefs[2]?.price ?? 0;
  const ct = eventRefs[3]?.price ?? 0;
  const mri = eventRefs[4]?.price ?? 0;
  const eventReserveBasis =
    hospitalizationDaily * 2 + xray + ultrasound + ct * 0.35 + mri * 0.2;

  return {
    available: true,
    source: {
      label: sourceLabel,
      url: snapshot.source.pageUrl || sourceUrl,
      scrapedAt: snapshot.source.scrapedAt,
    },
    weightBracketKg: weight.bracket,
    weightAnimalTypeCode: weight.animalTypeCode,
    plannedCareMonthlyAnchor: Math.round(
      (consultationAnnual +
        vaccinationAnnual +
        preventionAnnual +
        diagnosticAnnual) /
        12,
    ),
    riskReserveMonthlyAnchor: Math.round(eventReserveBasis / 18),
    components: {
      consultationAnnual: Math.round(consultationAnnual),
      vaccinationAnnual: Math.round(vaccinationAnnual),
      preventionAnnual: Math.round(preventionAnnual),
      diagnosticAnnual: Math.round(diagnosticAnnual),
      eventReserveBasis: Math.round(eventReserveBasis),
    },
    selectedPrices: refs,
    missingItemKeys: [...new Set(missing)],
  };
}
