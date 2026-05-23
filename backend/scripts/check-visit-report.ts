// 이 스크립트는 병원 방문 리포트 생성 로직의 대표 사례를 검증합니다.
// 입력 기록에서 요약, 위험 신호, 후속 조치가 의도대로 추출되는지 확인합니다.
// visitReport 표현이나 조건을 바꾼 뒤 사용자에게 보이는 문구 회귀를 잡는 용도입니다.

import assert from "node:assert/strict";
import { buildVisitReport } from "../src/domain/visitReport.js";

// 방문 리포트는 최근 30일 기록을 많이 참고하므로 상대 날짜 fixture가 필요합니다.
// days에 음수를 넣으면 미래 후속 방문일도 만들 수 있습니다.
function daysAgo(days: number) {
  return new Date(Date.now() - days * 24 * 60 * 60 * 1000);
}

// 가짜 Prisma 트랜잭션으로 방문 리포트 생성 로직을 실행합니다.
// 실제 DB 없이 건강 로그, 복약, 질환, 방문 기록을 조합해 리포트 결과만 검증합니다.
async function main() {
  let created: Record<string, any> | null = null;
  const tx = {
    dog: {
      findUniqueOrThrow: async () => ({
        id: 1n,
        name: "콩이",
        breed: "푸들",
        birthDate: daysAgo(365 * 6),
        currentWeightKg: 6.1,
      }),
    },
    healthLog: {
      findMany: async ({ where }: { where: Record<string, any> }) => {
        if (where.logType === "weight") {
          return [
            {
              logType: "weight",
              title: "체중",
              recordedAt: daysAgo(4),
              valueNumeric: 6.1,
              valueUnit: "kg",
              memo: null,
            },
            {
              logType: "weight",
              title: "체중",
              recordedAt: daysAgo(26),
              valueNumeric: 5.6,
              valueUnit: "kg",
              memo: null,
            },
          ];
        }
        return [
          {
            logType: "symptom",
            title: "귀 가려움",
            recordedAt: daysAgo(3),
            valueNumeric: null,
            valueUnit: null,
            memo: "귀를 자주 긁고 냄새가 남",
          },
          {
            logType: "symptom",
            title: "식욕 변화",
            recordedAt: daysAgo(12),
            valueNumeric: null,
            valueUnit: null,
            memo: "사료를 남김",
          },
        ];
      },
    },
    dogMedication: {
      findMany: async () => [
        {
          medicationName: "항생제",
          dosage: null,
          frequencyText: "하루 2회",
          startedOn: daysAgo(5),
          endedOn: null,
          notes: null,
        },
      ],
    },
    dogCondition: {
      findMany: async () => [
        {
          conditionType: "allergy",
          conditionName: "피부 알레르기",
          severity: null,
          diagnosedOn: null,
          status: "monitoring",
          notes: null,
        },
      ],
    },
    medicalVisit: {
      findMany: async () => [
        {
          hospitalName: "튼튼동물병원",
          veterinarianName: null,
          visitDate: daysAgo(8),
          visitReason: "귀 가려움",
          symptoms: "귀 가려움",
          diagnosis: null,
          treatment: null,
          prescribedItems: "항생제",
          followUpDate: daysAgo(-7),
          notes: null,
        },
      ],
    },
    visitReport: {
      // buildVisitReport가 저장하려는 리포트 payload를 메모리에 잡아 검증합니다.
      // 이렇게 하면 리포트 생성 여부와 저장 데이터 구조를 동시에 확인할 수 있습니다.
      create: async ({ data }: { data: Record<string, any> }) => {
        created = { id: 99n, ...data };
        return created;
      },
    },
  };

  const report = await buildVisitReport(tx as any, 1n, 7n);
  const summary = report.summaryJson as Record<string, any>;

  assert.equal(summary.reportVersion, "vet_visit_summary_v2");
  assert.equal(summary.recent30Days.symptomCount, 2);
  assert.equal(summary.recent30Days.visitCount, 1);
  assert.ok(
    summary.recent30Days.weightTrend.deltaPct >= 5,
    "weight trend should capture recent change",
  );
  assert.ok(
    summary.questionList.some((item: Record<string, unknown>) =>
      String(item.question).includes("증상"),
    ),
    "symptom-based vet question should be generated",
  );
  assert.ok(
    summary.missingRecords.some((item: Record<string, unknown>) =>
      String(item.title).includes("복약"),
    ),
    "missing medication dosage should be flagged",
  );
  assert.ok(
    String(report.renderedText).includes("수의사에게 물어볼 질문"),
    "rendered text should include vet questions",
  );
  assert.ok(created, "report should be created");

  console.log("Visit report checks passed");
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
