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

function priceValue(row: PriceRow) {
  return row.midPrice ?? row.avgPrice ?? row.minPrice ?? row.maxPrice ?? null;
}

function median(values: number[]) {
  const sorted = values
    .filter((value) => Number.isFinite(value) && value > 0)
    .sort((left, right) => left - right);
  if (sorted.length === 0) return null;
  return sorted[Math.floor(sorted.length / 2)];
}

function itemLabel(snapshot: ClinicFeeSnapshot, itemKey: string) {
  return snapshot.items.find((item) => item.key === itemKey)?.label ?? itemKey;
}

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

function dogWeightBracket(weightKg: number): {
  bracket: 5 | 10 | 20;
  animalTypeCode: "ANITY00006" | "ANITY00007" | "ANITY00008";
} {
  if (weightKg <= 7.5) return { bracket: 5, animalTypeCode: "ANITY00006" };
  if (weightKg <= 15) return { bracket: 10, animalTypeCode: "ANITY00007" };
  return { bracket: 20, animalTypeCode: "ANITY00008" };
}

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

function addMissing(
  missing: string[],
  itemKeys: readonly string[],
  refs: readonly (PriceReference | null)[],
) {
  refs.forEach((ref, index) => {
    if (!ref) missing.push(itemKeys[index]);
  });
}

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

export function buildClinicFeeModel(weightKg: number): ClinicFeeModel {
  const snapshot = loadSnapshot();
  if (!snapshot) return unavailableModel(weightKg);

  const weight = dogWeightBracket(weightKg);
  const dogWeightSuffix = weight.animalTypeCode;
  const missing: string[] = [];
  const refs: PriceReference[] = [];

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
