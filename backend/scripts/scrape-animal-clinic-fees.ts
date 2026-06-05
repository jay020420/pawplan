// 동물병원 공개 진료비 사이트에서 예측 엔진용 기준 가격 스냅샷을 만드는 CLI 스크립트입니다.
// 공식 문서화 API가 아니라 페이지가 호출하는 JSON 엔드포인트를 사용하므로 요청 간 지연과 dry-run 옵션을 제공합니다.

import { mkdir, writeFile } from "node:fs/promises";
import path from "node:path";

const baseUrl = "https://animalclinicfee.or.kr";
const payInfoPath = "/info/payInfo.do";
const endpoints = {
  page: `${baseUrl}${payInfoPath}`,
  gugunList: "/info/gugunList.json",
  searchPrice: "/info/searchPrice.json",
  searchTotalPrice: "/info/searchTotalPrice.json",
} as const;

type CliOptions = {
  out: string;
  delayMs: number;
  dryRun: boolean;
  totalsOnly: boolean;
  limitItems?: number;
  limitRegions?: number;
};

type FeeItem = {
  key: string;
  mediTypeCode: string;
  animalTypeCode: string;
  category: string;
  title: string;
  detail: string;
  label: string;
};

type Region = {
  sidoCode: string;
  sidoName: string;
  attr: string;
};

type District = {
  sidoCode: string;
  sidoName: string;
  gugunCode: string;
  gugunName: string;
};

type RawDistrict = {
  ADDR2_CD?: unknown;
  ADDR2_NM?: unknown;
};

type RawPriceRow = {
  ADDR1_CD?: unknown;
  ADDR1_NM?: unknown;
  ADDR2_NM?: unknown;
  ANIMAL_TYPE_CD?: unknown;
  ATTR?: unknown;
  AVG_PRICE?: unknown;
  GUGUN_PRICE_SEQ?: unknown;
  MAX_PRICE?: unknown;
  MEDI_TYPE_CD?: unknown;
  MID_PRICE?: unknown;
  MIN_PRICE?: unknown;
  SIDO_CD?: unknown;
  SIDO_NM?: unknown;
};

type PriceFields = {
  midPrice: number | null;
  avgPrice: number | null;
  minPrice: number | null;
  maxPrice: number | null;
};

type NationalPrice = PriceFields & {
  itemKey: string;
  mediTypeCode: string;
  animalTypeCode: string;
};

type SidoPrice = NationalPrice & {
  sidoCode: string;
  sidoName: string;
  attr: string;
};

type DistrictPrice = SidoPrice & {
  gugunCode: string | null;
  gugunName: string;
  gugunPriceSeq: number | null;
};

type Snapshot = {
  schemaVersion: 1;
  source: {
    name: string;
    pageUrl: string;
    endpoints: typeof endpoints;
    scrapedAt: string;
    note: string;
  };
  items: FeeItem[];
  regions: Region[];
  districts: District[];
  nationalPrices: NationalPrice[];
  sidoPrices: SidoPrice[];
  districtPrices: DistrictPrice[];
  summary: {
    itemCount: number;
    regionCount: number;
    districtCount: number;
    nationalPriceCount: number;
    sidoPriceCount: number;
    districtPriceCount: number;
    itemsWithoutNationalPrice: string[];
    itemsWithoutSidoPrice: string[];
    itemsWithoutDistrictPrice: string[];
  };
};

// CLI 도움말 문구를 한곳에서 조립합니다.
// parseArgs와 에러 메시지가 같은 설명을 재사용해 옵션 문구가 서로 어긋나지 않게 합니다.
function usage() {
  return [
    "Usage: npm run scrape:clinic-fees -- -- [options]",
    "",
    "Options:",
    "  --out <path>          Output JSON path. Defaults to data/animal-clinic-fees.json",
    "  --dry-run             Fetch and summarize without writing a file",
    "  --totals-only         Fetch national and sido prices only",
    "  --limit-items <n>     Fetch only the first n fee items for smoke checks",
    "  --limit-regions <n>   Fetch only the first n regions for district smoke checks",
    "  --delay-ms <n>        Delay between government-site requests. Defaults to 120",
  ].join("\n");
}

// 명령행 인자를 스냅샷 생성 옵션으로 변환합니다.
// --flag value와 --flag=value 형식을 모두 받아 로컬 smoke check와 전체 수집을 같은 코드로 처리합니다.
function parseArgs(argv: string[]): CliOptions {
  const options: CliOptions = {
    out: path.join("data", "animal-clinic-fees.json"),
    delayMs: 120,
    dryRun: false,
    totalsOnly: false,
  };

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--") {
      continue;
    }
    if (arg === "--help" || arg === "-h") {
      console.log(usage());
      process.exit(0);
    }
    if (arg === "--dry-run") {
      options.dryRun = true;
      continue;
    }
    if (arg === "--totals-only") {
      options.totalsOnly = true;
      continue;
    }
    if (arg === "--out") {
      options.out = requireValue(argv, i, arg);
      i += 1;
      continue;
    }
    if (arg.startsWith("--out=")) {
      options.out = arg.slice("--out=".length);
      continue;
    }
    if (arg === "--limit-items") {
      options.limitItems = positiveInt(requireValue(argv, i, arg), arg);
      i += 1;
      continue;
    }
    if (arg.startsWith("--limit-items=")) {
      options.limitItems = positiveInt(
        arg.slice("--limit-items=".length),
        "--limit-items",
      );
      continue;
    }
    if (arg === "--limit-regions") {
      options.limitRegions = positiveInt(requireValue(argv, i, arg), arg);
      i += 1;
      continue;
    }
    if (arg.startsWith("--limit-regions=")) {
      options.limitRegions = positiveInt(
        arg.slice("--limit-regions=".length),
        "--limit-regions",
      );
      continue;
    }
    if (arg === "--delay-ms") {
      options.delayMs = nonNegativeInt(requireValue(argv, i, arg), arg);
      i += 1;
      continue;
    }
    if (arg.startsWith("--delay-ms=")) {
      options.delayMs = nonNegativeInt(
        arg.slice("--delay-ms=".length),
        "--delay-ms",
      );
      continue;
    }

    throw new Error(`Unknown option: ${arg}\n${usage()}`);
  }

  return options;
}

// 값이 필요한 옵션 뒤에 실제 값이 있는지 확인합니다.
// 다음 토큰이 또 다른 옵션이면 사용자가 값을 빼먹은 것으로 보고 명확한 에러를 냅니다.
function requireValue(argv: string[], index: number, flag: string) {
  const value = argv[index + 1];
  if (!value || value.startsWith("--")) {
    throw new Error(`${flag} requires a value`);
  }
  return value;
}

// limit 계열 옵션처럼 1 이상의 정수만 허용되는 값을 검증합니다.
// 0이나 음수는 수집 범위를 비워 예외적인 결과를 만들 수 있으므로 거부합니다.
function positiveInt(value: string, flag: string) {
  const parsed = Number(value);
  if (!Number.isInteger(parsed) || parsed < 1) {
    throw new Error(`${flag} must be a positive integer`);
  }
  return parsed;
}

// 요청 지연 시간처럼 0도 의미 있는 옵션을 검증합니다.
// 음수나 소수는 setTimeout 의미가 불명확하므로 정수만 허용합니다.
function nonNegativeInt(value: string, flag: string) {
  const parsed = Number(value);
  if (!Number.isInteger(parsed) || parsed < 0) {
    throw new Error(`${flag} must be a non-negative integer`);
  }
  return parsed;
}

// HTML 페이지를 문자열로 가져옵니다.
// User-Agent를 명시해 반복 실행 시에도 어떤 용도의 요청인지 서버 로그에서 구분되게 합니다.
async function fetchText(url: string) {
  const response = await fetch(url, {
    headers: {
      "User-Agent": "PawPlan animal clinic fee snapshot",
    },
  });
  if (!response.ok) {
    throw new Error(`GET ${url} failed with HTTP ${response.status}`);
  }
  return response.text();
}

// 공개 페이지가 내부적으로 호출하는 JSON 엔드포인트를 호출합니다.
// pathname과 query params를 분리해 지역/진료항목별 요청 조합을 안전하게 만듭니다.
async function fetchJson<T>(
  pathname: string,
  params: Record<string, string>,
): Promise<T> {
  const url = new URL(pathname, baseUrl);
  for (const [key, value] of Object.entries(params)) {
    url.searchParams.set(key, value);
  }

  const response = await fetch(url, {
    headers: {
      "User-Agent": "PawPlan animal clinic fee snapshot",
    },
  });
  if (!response.ok) {
    throw new Error(`GET ${url.toString()} failed with HTTP ${response.status}`);
  }
  return (await response.json()) as T;
}

// HTML input/option 태그에서 속성 key-value를 뽑아냅니다.
// 정식 HTML 파서를 쓰지 않는 대신 대상 페이지의 단순 속성 구조에 맞춘 좁은 파서입니다.
function parseAttributes(tag: string) {
  const attrs: Record<string, string> = {};
  const attrPattern = /([\w-]+)\s*=\s*"([^"]*)"/g;
  for (const match of tag.matchAll(attrPattern)) {
    attrs[match[1]] = decodeHtml(match[2]);
  }
  return attrs;
}

// 페이지 속성값에 들어 있는 기본 HTML 엔티티를 사람이 읽을 수 있는 문자로 되돌립니다.
// 진료 항목 라벨을 만들 때 &amp; 같은 문자열이 그대로 남지 않게 합니다.
function decodeHtml(value: string) {
  return value
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'");
}

// 외부 응답값을 스냅샷에 넣기 전에 공백과 HTML 태그를 정리합니다.
// unknown 입력을 받아도 항상 문자열을 반환해 파싱 단계가 중간에 깨지지 않게 합니다.
function cleanText(value: unknown) {
  return String(value ?? "")
    .replace(/<[^>]+>/g, "")
    .replace(/\s+/g, " ")
    .trim();
}

// 사이트의 큰 분류명이 일관되지 않을 때 예측 엔진이 쓰는 한국어 분류로 보정합니다.
// title까지 함께 확인해 혈액/영상/투약 항목이 잘못된 그룹에 들어가지 않게 합니다.
function normalizeCategory(rawCategory: string, title: string) {
  const raw = rawCategory.replace(/\s+/g, "");
  if (
    raw.includes("혈액") ||
    title.includes("혈액") ||
    title.includes("전혈구") ||
    title.includes("전해질")
  ) {
    return "혈액검사비";
  }
  if (
    raw.includes("영상") ||
    title.includes("엑스선") ||
    title.includes("초음파") ||
    title.includes("컴퓨터단층") ||
    title.includes("MRI")
  ) {
    return "영상검사비";
  }
  if (
    raw.includes("투약") ||
    title.includes("심장사상충") ||
    title.includes("기생충") ||
    title.includes("구충")
  ) {
    return "투약/조제비";
  }
  if (raw.includes("예방접종")) return "예방접종비";
  if (raw.includes("입원")) return "입원비";
  if (raw.includes("진찰")) return "진찰료";
  return rawCategory;
}

// 공개 페이지 HTML에서 진료 항목 input 메타데이터를 수집합니다.
// 같은 mediType/animalType 조합이 여러 번 나오면 detail이 더 풍부한 값으로 보강합니다.
function parseFeeItems(html: string) {
  const itemsByKey = new Map<string, FeeItem>();
  const inputPattern = /<input\b[^>]*data-medi-type="[^"]*"[^>]*>/g;

  for (const match of html.matchAll(inputPattern)) {
    const attrs = parseAttributes(match[0]);
    const mediTypeCode = cleanText(attrs["data-medi-type"]);
    if (!mediTypeCode) continue;

    const animalTypeCode = cleanText(attrs["data-animal-type"]);
    const title = cleanText(attrs["data-title"]);
    const detail = cleanText(attrs["data-detail"]);
    const category = normalizeCategory(cleanText(attrs["data-category"]), title);
    const key = `${mediTypeCode}:${animalTypeCode || "none"}`;
    const existing = itemsByKey.get(key);

    if (!existing) {
      itemsByKey.set(key, {
        key,
        mediTypeCode,
        animalTypeCode,
        category,
        title,
        detail,
        label: buildItemLabel(title, detail),
      });
      continue;
    }

    if (!existing.detail && detail) {
      existing.detail = detail;
      existing.label = buildItemLabel(existing.title, detail);
    }
    if (existing.category !== category && category) {
      existing.category = category;
    }
  }

  return [...itemsByKey.values()].sort((a, b) =>
    a.key.localeCompare(b.key, "en"),
  );
}

// 진료 항목 제목과 세부 설명을 하나의 표시 라벨로 합칩니다.
// detail이 비어 있으면 제목만 남겨 스냅샷 라벨이 불필요한 공백을 갖지 않게 합니다.
function buildItemLabel(title: string, detail: string) {
  return [title, detail].filter(Boolean).join(" ");
}

// 공개 페이지 HTML의 시도 선택 목록을 지역 코드 목록으로 변환합니다.
// 이후 시군구와 지역별 가격 요청의 기준이 되므로 코드와 이름이 모두 있는 항목만 채택합니다.
function parseRegions(html: string) {
  const regionsByCode = new Map<string, Region>();
  const optionPattern =
    /<option\b[^>]*value="([^"]+)"[^>]*data-code="([^"]+)"[^>]*>([\s\S]*?)<\/option>/g;

  for (const match of html.matchAll(optionPattern)) {
    const sidoCode = cleanText(match[1]);
    const attr = cleanText(match[2]);
    const sidoName = cleanText(match[3]);
    if (!sidoCode || !attr || !sidoName) continue;
    regionsByCode.set(sidoCode, { sidoCode, sidoName, attr });
  }

  return [...regionsByCode.values()].sort((a, b) =>
    a.sidoCode.localeCompare(b.sidoCode, "en"),
  );
}

// smoke check 옵션이 있을 때 앞쪽 일부 항목만 남깁니다.
// limit이 없으면 원본 배열을 그대로 반환해 전체 수집 경로와 테스트 경로를 단순하게 유지합니다.
function maybeLimit<T>(values: T[], limit: number | undefined) {
  return typeof limit === "number" ? values.slice(0, limit) : values;
}

// 외부 사이트에 연속 요청을 보내기 전 지정된 시간만큼 쉽니다.
// delay-ms 0은 테스트용으로 즉시 진행하게 허용합니다.
async function pause(delayMs: number) {
  if (delayMs <= 0) return;
  await new Promise((resolve) => setTimeout(resolve, delayMs));
}

// 원본 가격 행에서 중간/평균/최소/최대 가격 필드만 정규화해 뽑습니다.
// 숫자가 아닌 값은 nullableNumber에서 null로 바꿔 후속 계산이 NaN에 오염되지 않게 합니다.
function priceFields(row: RawPriceRow): PriceFields {
  return {
    midPrice: nullableNumber(row.MID_PRICE),
    avgPrice: nullableNumber(row.AVG_PRICE),
    minPrice: nullableNumber(row.MIN_PRICE),
    maxPrice: nullableNumber(row.MAX_PRICE),
  };
}

// 외부 JSON 값 중 숫자로 해석 가능한 값만 number로 변환합니다.
// 빈 문자열과 null 계열은 공개 데이터 누락으로 보고 null을 반환합니다.
function nullableNumber(value: unknown) {
  if (value === null || value === undefined || value === "") return null;
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : null;
}

// 외부 JSON 문자열 필드를 공통 정리 규칙으로 변환합니다.
// 지역명과 코드처럼 화면/스냅샷에 그대로 남는 값도 같은 공백 처리 규칙을 적용합니다.
function stringValue(value: unknown) {
  return cleanText(value);
}

// 시도 목록을 순회하며 시군구 목록을 추가로 불러옵니다.
// 같은 시도/시군구 이름으로 가격 행을 역매핑할 수 있도록 Map도 함께 구성합니다.
async function loadDistricts(regions: Region[], delayMs: number) {
  const districts: District[] = [];
  const bySidoAndName = new Map<string, District>();

  for (const region of regions) {
    const rows = await fetchJson<RawDistrict[]>(endpoints.gugunList, {
      sido: region.sidoCode,
    });

    for (const row of rows) {
      const district = {
        sidoCode: region.sidoCode,
        sidoName: region.sidoName,
        gugunCode: stringValue(row.ADDR2_CD),
        gugunName: stringValue(row.ADDR2_NM),
      };
      districts.push(district);
      bySidoAndName.set(`${region.sidoCode}:${district.gugunName}`, district);
    }
    await pause(delayMs);
  }

  return { districts, bySidoAndName };
}

// HTML 메타데이터와 JSON 가격 엔드포인트를 결합해 최종 스냅샷 객체를 만듭니다.
// totalsOnly 옵션이면 시군구 상세 가격을 건너뛰어 빠른 기준값 갱신에 사용할 수 있습니다.
async function buildSnapshot(options: CliOptions): Promise<Snapshot> {
  const html = await fetchText(endpoints.page);
  const allItems = parseFeeItems(html);
  const allRegions = parseRegions(html);
  const items = maybeLimit(allItems, options.limitItems);
  const regions = maybeLimit(allRegions, options.limitRegions);

  if (items.length === 0) {
    throw new Error("No fee items were discovered from the pay info page");
  }
  if (regions.length === 0) {
    throw new Error("No regions were discovered from the pay info page");
  }

  console.log(
    `Discovered ${allItems.length} fee items and ${allRegions.length} regions`,
  );

  const nationalPrices: NationalPrice[] = [];
  const sidoPrices: SidoPrice[] = [];
  const districtPrices: DistrictPrice[] = [];
  const districtResult = options.totalsOnly
    ? { districts: [] as District[], bySidoAndName: new Map<string, District>() }
    : await loadDistricts(regions, options.delayMs);

  for (const [itemIndex, item] of items.entries()) {
    const totalRows = await fetchJson<RawPriceRow[]>(
      endpoints.searchTotalPrice,
      {
        mediTypeCd: item.mediTypeCode,
        animalTypeCd: item.animalTypeCode,
      },
    );

    for (const row of totalRows) {
      const sidoCode = stringValue(row.SIDO_CD);
      if (sidoCode === "99") {
        nationalPrices.push({
          itemKey: item.key,
          mediTypeCode: item.mediTypeCode,
          animalTypeCode: item.animalTypeCode,
          ...priceFields(row),
        });
        continue;
      }

      sidoPrices.push({
        itemKey: item.key,
        mediTypeCode: item.mediTypeCode,
        animalTypeCode: item.animalTypeCode,
        sidoCode,
        sidoName: stringValue(row.SIDO_NM),
        attr: stringValue(row.ATTR),
        ...priceFields(row),
      });
    }

    await pause(options.delayMs);

    if (!options.totalsOnly) {
      for (const region of regions) {
        const rows = await fetchJson<RawPriceRow[]>(endpoints.searchPrice, {
          sidoCd: region.sidoCode,
          mediTypeCd: item.mediTypeCode,
          animalTypeCd: item.animalTypeCode,
        });

        for (const row of rows) {
          const gugunName = stringValue(row.ADDR2_NM);
          const district = districtResult.bySidoAndName.get(
            `${region.sidoCode}:${gugunName}`,
          );
          districtPrices.push({
            itemKey: item.key,
            mediTypeCode: item.mediTypeCode,
            animalTypeCode: item.animalTypeCode,
            sidoCode: stringValue(row.ADDR1_CD) || region.sidoCode,
            sidoName: stringValue(row.ADDR1_NM) || region.sidoName,
            gugunCode: district?.gugunCode ?? null,
            gugunName,
            gugunPriceSeq: nullableNumber(row.GUGUN_PRICE_SEQ),
            attr: stringValue(row.ATTR),
            ...priceFields(row),
          });
        }
        await pause(options.delayMs);
      }
    }

    console.log(
      `Fetched ${item.key} (${itemIndex + 1}/${items.length}) ${item.label}`,
    );
  }

  // 수집된 가격 row가 어떤 진료 항목을 실제로 덮었는지 빠르게 확인하기 위한 Set입니다.
  // 아래 summary의 누락 항목 목록을 만들 때 사용해 스냅샷 품질을 검증합니다.
  const nationalItemKeys = new Set(nationalPrices.map((row) => row.itemKey));
  // 시도 단위 가격이 존재하는 진료 항목을 표시합니다.
  const sidoItemKeys = new Set(sidoPrices.map((row) => row.itemKey));
  // 시군구 단위 가격이 존재하는 진료 항목을 표시합니다.
  const districtItemKeys = new Set(districtPrices.map((row) => row.itemKey));

  return {
    schemaVersion: 1,
    source: {
      name: "동물병원 진료비용 현황 조사 공개",
      pageUrl: endpoints.page,
      endpoints,
      scrapedAt: new Date().toISOString(),
      note: "animalclinicfee.or.kr does not publish a documented API; this snapshot uses the JSON endpoints called by the official page.",
    },
    items,
    regions,
    districts: districtResult.districts,
    nationalPrices,
    sidoPrices,
    districtPrices,
    summary: {
      itemCount: items.length,
      regionCount: regions.length,
      districtCount: districtResult.districts.length,
      nationalPriceCount: nationalPrices.length,
      sidoPriceCount: sidoPrices.length,
      districtPriceCount: districtPrices.length,
      itemsWithoutNationalPrice: items
        .filter((item) => !nationalItemKeys.has(item.key))
        .map((item) => item.key),
      itemsWithoutSidoPrice: items
        .filter((item) => !sidoItemKeys.has(item.key))
        .map((item) => item.key),
      itemsWithoutDistrictPrice: items
        .filter((item) => !districtItemKeys.has(item.key))
        .map((item) => item.key),
    },
  };
}

// 만들어진 스냅샷을 지정된 경로에 pretty JSON으로 저장합니다.
// 상위 디렉터리가 없으면 먼저 생성해 CI나 새 체크아웃에서도 바로 실행되게 합니다.
async function writeSnapshot(snapshot: Snapshot, outPath: string) {
  const absolutePath = path.resolve(outPath);
  await mkdir(path.dirname(absolutePath), { recursive: true });
  await writeFile(absolutePath, `${JSON.stringify(snapshot, null, 2)}\n`, "utf8");
  return absolutePath;
}

// CLI 진입점입니다.
// dry-run이면 파일을 쓰지 않고 요약만 출력하고, 일반 실행은 스냅샷 파일 저장 후 요약을 보여줍니다.
async function main() {
  const options = parseArgs(process.argv.slice(2));
  const snapshot = await buildSnapshot(options);

  if (options.dryRun) {
    console.log(JSON.stringify(snapshot.summary, null, 2));
    return;
  }

  const outPath = await writeSnapshot(snapshot, options.out);
  console.log(`Wrote ${outPath}`);
  console.log(JSON.stringify(snapshot.summary, null, 2));
}

main().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : error);
  process.exitCode = 1;
});
