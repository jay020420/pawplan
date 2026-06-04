// 이 스크립트는 비용 예측 엔진의 주요 시나리오가 깨지지 않았는지 확인합니다.
// 품종, 나이, 체중, 건강 이벤트 조합별로 예상 비용 범위와 설명을 검증합니다.
// costForecast의 산식이나 기준 데이터를 수정하면 결과 기대값도 함께 검토해야 합니다.

import assert from "node:assert/strict";
import { recalculateCostForecasts } from "../src/domain/costForecast.js";

type ExpenseSeed = {
  category: string;
  amount: number;
  daysAgo: number;
};

type ScenarioSeed = {
  expenses?: ExpenseSeed[];
  visitDaysAgo?: number[];
  conditions?: unknown[];
  medications?: unknown[];
  priorForecasts?: { generatedAt: Date; monthlyEstimate: number }[];
  dog?: Record<string, unknown>;
};

// 현재 시점 기준 과거 날짜를 만드는 테스트 헬퍼입니다.
// 비용 예측 로직은 최근 90일과 365일을 나누므로 daysAgo 값으로 시나리오를 명확히 구성합니다.
function daysAgo(days: number) {
  return new Date(Date.now() - days * 24 * 60 * 60 * 1000);
}

// 실제 Prisma 대신 필요한 메서드만 가진 가짜 트랜잭션 객체로 예측 엔진을 실행합니다.
// DB 없이도 산식과 응답 구조를 빠르게 검증할 수 있어 도메인 변경 회귀를 잡기 쉽습니다.
async function runForecast(seed: ScenarioSeed = {}) {
  const created: Record<string, any>[] = [];
  const dog = {
    id: 1n,
    breed: "푸들",
    birthDate: daysAgo(365 * 5),
    currentWeightKg: 5.4,
    targetWeightKg: 5.1,
    insuranceStatus: "none",
    ...seed.dog,
  };

  const tx = {
    dog: {
      findUniqueOrThrow: async () => dog,
    },
    dogCondition: {
      findMany: async () => seed.conditions ?? [],
    },
    dogMedication: {
      findMany: async () => seed.medications ?? [],
    },
    expense: {
      findMany: async () =>
        (seed.expenses ?? []).map((expense) => ({
          dogId: 1n,
          expenseCategory: expense.category,
          amount: expense.amount,
          expenseDate: daysAgo(expense.daysAgo),
        })),
    },
    medicalVisit: {
      findMany: async () =>
        (seed.visitDaysAgo ?? []).map((visitDaysAgo) => ({
          visitDate: daysAgo(visitDaysAgo),
        })),
    },
    costForecast: {
      findMany: async () => seed.priorForecasts ?? [],
      // createMany에 들어온 데이터를 배열에 모아 최종 예측 row를 직접 검사합니다.
      // 실제 DB 저장 대신 메모리 캡처를 쓰면 테스트가 빠르고 재현 가능해집니다.
      createMany: async ({ data }: { data: Record<string, any>[] }) => {
        created.push(...data);
        return { count: data.length };
      },
    },
  };

  await recalculateCostForecasts(tx as any, 1n);
  const byScenario = Object.fromEntries(
    created.map((row) => [row.scenario, row]),
  );
  return {
    rows: created,
    basic: byScenario.basic,
    caution: byScenario.caution,
    highRisk: byScenario.high_risk,
  };
}

// 모든 시나리오가 공통으로 만족해야 하는 예측 결과 형태를 검증합니다.
// basic/caution/high_risk 관계, 금액 합계, 설명 메타데이터가 깨지면 여기서 바로 실패합니다.
function assertForecastShape(result: Awaited<ReturnType<typeof runForecast>>) {
  assert.equal(result.rows.length, 3, "forecast should create 3 scenarios");
  assert.ok(result.basic.monthlyEstimate > 0, "basic estimate should be > 0");
  assert.ok(
    result.caution.monthlyEstimate > result.basic.monthlyEstimate,
    "caution estimate should exceed basic",
  );
  assert.ok(
    result.highRisk.monthlyEstimate > result.caution.monthlyEstimate,
    "high-risk estimate should exceed caution",
  );
  assert.ok(
    result.basic.rangeMin < result.basic.monthlyEstimate &&
      result.basic.rangeMax > result.basic.monthlyEstimate,
    "range should wrap monthly estimate",
  );
  assert.equal(
    result.basic.breakdown.fixedCost +
      result.basic.breakdown.plannedCareCost +
      result.basic.breakdown.riskAdjustedCost,
    result.basic.monthlyEstimate,
    "basic breakdown should sum to monthly estimate",
  );
  const insights = result.basic.assumptions.explanation.insights;
  assert.ok(Array.isArray(insights), "insights should be an array");
  assert.ok(insights.length >= 2, "insights should include actionable items");
  assert.equal(
    result.basic.assumptions.engineVersion,
    "breed_profile_clinic_fee_v1",
    "engine version should reflect the public clinic fee model",
  );
  assert.ok(
    Array.isArray(result.basic.assumptions.riskVector.topAxes),
    "risk vector top axes should be present",
  );
  assert.ok(
    result.basic.assumptions.categoryModel,
    "category model metadata should be present",
  );
  assert.ok(
    result.basic.assumptions.personalBaseline,
    "personal baseline should be present",
  );
  assert.ok(
    result.basic.assumptions.insuranceModel,
    "insurance model should be present",
  );
  assert.ok(
    result.basic.assumptions.validation,
    "forecast validation metadata should be present",
  );
  assert.ok(
    result.basic.assumptions.clinicFeeModel?.available,
    "public clinic fee model should be attached",
  );
  assert.ok(
    result.basic.assumptions.clinicFeeModel.plannedCareMonthlyAnchor > 0,
    "public clinic fee planned-care anchor should be positive",
  );
  assert.ok(
    result.basic.assumptions.clinicFeeModel.riskReserveMonthlyAnchor > 0,
    "public clinic fee risk anchor should be positive",
  );
  assert.ok(
    result.basic.assumptions.explanation.sources.some(
      (source: Record<string, unknown>) =>
        String(source.url).includes("animalclinicfee.or.kr"),
    ),
    "public clinic fee source should be exposed",
  );
  assert.ok(
    insights.some(
      (insight: Record<string, unknown>) => insight.kind === "attention",
    ),
    "insights should include the top cost attention item",
  );
}

// 대표 비용 예측 시나리오를 순서대로 실행합니다.
// 기본값, 의료 압력, 이상치, 보험, 과거 예측 보정까지 모델의 주요 분기를 한 번에 확인합니다.
async function main() {
  const baseline = await runForecast();
  assertForecastShape(baseline);
  assert.equal(
    baseline.basic.confidenceLevel,
    "low",
    "baseline without user history should stay low confidence",
  );

  const medicalPressure = await runForecast({
    expenses: [
      { category: "hospital", amount: 180000, daysAgo: 20 },
      { category: "hospital", amount: 120000, daysAgo: 45 },
      { category: "food", amount: 52000, daysAgo: 12 },
      { category: "grooming", amount: 60000, daysAgo: 50 },
    ],
    visitDaysAgo: [20, 45],
    conditions: [{ conditionType: "chronic" }],
    medications: [{ medicationName: "daily med" }],
  });
  assertForecastShape(medicalPressure);
  assert.ok(
    medicalPressure.basic.monthlyEstimate > baseline.basic.monthlyEstimate,
    "medical pressure should increase the monthly estimate",
  );
  assert.ok(
    medicalPressure.basic.breakdown.riskAdjustedCost >
      baseline.basic.breakdown.riskAdjustedCost,
    "medical pressure should increase risk reserve",
  );
  assert.ok(
    medicalPressure.basic.assumptions.riskVector.topAxes.length > 0,
    "medical pressure should produce risk vector axes",
  );
  assert.ok(
    medicalPressure.basic.assumptions.categoryModel.eventMedicalCount >= 2,
    "hospital expenses should be treated as event medical costs",
  );
  assert.ok(
    medicalPressure.basic.assumptions.explanation.insights.some(
      (insight: Record<string, unknown>) =>
        String(insight.title).includes("질환") ||
        String(insight.title).includes("병원비"),
    ),
    "medical pressure should produce a medical action insight",
  );

  const outlierHandled = await runForecast({
    expenses: [
      { category: "surgery", amount: 1500000, daysAgo: 18 },
      { category: "checkup", amount: 70000, daysAgo: 55 },
      { category: "food", amount: 52000, daysAgo: 10 },
    ],
    visitDaysAgo: [18],
  });
  assertForecastShape(outlierHandled);
  assert.equal(
    outlierHandled.basic.assumptions.outlierModel.outlierCount,
    1,
    "large surgery cost should be isolated as an outlier",
  );
  assert.ok(
    outlierHandled.basic.breakdown.outlierReserveMonthly > 0,
    "outlier reserve should be amortized into reserve metadata",
  );
  assert.ok(
    outlierHandled.basic.assumptions.explanation.insights.some(
      (insight: Record<string, unknown>) =>
        String(insight.title).includes("일회성"),
    ),
    "outlier handling should be visible in insights",
  );

  const insured = await runForecast({
    dog: { insuranceStatus: "enrolled" },
    expenses: [{ category: "insurance", amount: 480000, daysAgo: 30 }],
  });
  assertForecastShape(insured);
  assert.equal(
    insured.basic.assumptions.insuranceModel.monthlyPremium,
    40000,
    "annual insurance expense should be converted to a monthly premium",
  );
  assert.equal(
    insured.basic.assumptions.insuranceModel.premiumSource,
    "observed_expense",
    "observed insurance expense should override the default premium",
  );
  assert.ok(
    insured.basic.assumptions.insuranceModel.reserveOffset < 0,
    "insurance coverage should modestly reduce risk reserve",
  );

  const calibrated = await runForecast({
    expenses: [
      { category: "hospital", amount: 180000, daysAgo: 25 },
      { category: "food", amount: 50000, daysAgo: 18 },
    ],
    priorForecasts: [
      {
        generatedAt: daysAgo(45),
        monthlyEstimate: 100000,
      },
    ],
  });
  assertForecastShape(calibrated);
  assert.equal(
    calibrated.basic.assumptions.historyModel.forecastBiasEvaluations,
    1,
    "prior forecasts should be evaluated against actual expenses",
  );
  assert.ok(
    calibrated.basic.assumptions.validation.averageAbsoluteErrorPct > 0,
    "validation loop should expose average absolute error",
  );

  console.log("Forecast engine checks passed");
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
