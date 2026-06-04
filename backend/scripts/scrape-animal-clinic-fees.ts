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

function requireValue(argv: string[], index: number, flag: string) {
  const value = argv[index + 1];
  if (!value || value.startsWith("--")) {
    throw new Error(`${flag} requires a value`);
  }
  return value;
}

function positiveInt(value: string, flag: string) {
  const parsed = Number(value);
  if (!Number.isInteger(parsed) || parsed < 1) {
    throw new Error(`${flag} must be a positive integer`);
  }
  return parsed;
}

function nonNegativeInt(value: string, flag: string) {
  const parsed = Number(value);
  if (!Number.isInteger(parsed) || parsed < 0) {
    throw new Error(`${flag} must be a non-negative integer`);
  }
  return parsed;
}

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

function parseAttributes(tag: string) {
  const attrs: Record<string, string> = {};
  const attrPattern = /([\w-]+)\s*=\s*"([^"]*)"/g;
  for (const match of tag.matchAll(attrPattern)) {
    attrs[match[1]] = decodeHtml(match[2]);
  }
  return attrs;
}

function decodeHtml(value: string) {
  return value
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'");
}

function cleanText(value: unknown) {
  return String(value ?? "")
    .replace(/<[^>]+>/g, "")
    .replace(/\s+/g, " ")
    .trim();
}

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

function buildItemLabel(title: string, detail: string) {
  return [title, detail].filter(Boolean).join(" ");
}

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

function maybeLimit<T>(values: T[], limit: number | undefined) {
  return typeof limit === "number" ? values.slice(0, limit) : values;
}

async function pause(delayMs: number) {
  if (delayMs <= 0) return;
  await new Promise((resolve) => setTimeout(resolve, delayMs));
}

function priceFields(row: RawPriceRow): PriceFields {
  return {
    midPrice: nullableNumber(row.MID_PRICE),
    avgPrice: nullableNumber(row.AVG_PRICE),
    minPrice: nullableNumber(row.MIN_PRICE),
    maxPrice: nullableNumber(row.MAX_PRICE),
  };
}

function nullableNumber(value: unknown) {
  if (value === null || value === undefined || value === "") return null;
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : null;
}

function stringValue(value: unknown) {
  return cleanText(value);
}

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

  const nationalItemKeys = new Set(nationalPrices.map((row) => row.itemKey));
  const sidoItemKeys = new Set(sidoPrices.map((row) => row.itemKey));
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

async function writeSnapshot(snapshot: Snapshot, outPath: string) {
  const absolutePath = path.resolve(outPath);
  await mkdir(path.dirname(absolutePath), { recursive: true });
  await writeFile(absolutePath, `${JSON.stringify(snapshot, null, 2)}\n`, "utf8");
  return absolutePath;
}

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
