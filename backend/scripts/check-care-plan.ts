// 이 스크립트는 돌봄 계획 계산 결과가 기대한 핵심 항목을 유지하는지 확인합니다.
// 실제 서버를 띄우기보다 도메인 로직을 직접 실행해 빠르게 회귀를 잡는 용도입니다.
// carePlan 조건을 바꾸면 이 검증 케이스도 같은 의도로 갱신해야 합니다.

import assert from "node:assert/strict";
import {
  buildCarePlanMetadata,
  careReminderPolicy,
} from "../src/domain/carePlan.js";

// 검증 케이스 날짜를 한국 시간대 기준 Date로 고정합니다.
// 돌봄 일정은 날짜 단위 판단이 중요하므로 테스트 실행 시각에 따라 결과가 흔들리지 않게 합니다.
function date(value: string) {
  return new Date(`${value}T00:00:00.000+09:00`);
}

// 반복해서 쓰는 일정 fixture를 만듭니다.
// overrides만 바꿔 due soon, overdue, missed repeated 같은 상태를 빠르게 검증합니다.
function schedule(overrides: Record<string, unknown> = {}) {
  return {
    id: 1n,
    scheduleType: "checkup",
    title: "정기 건강검진",
    dueDate: date("2026-05-20"),
    repeatCycleDays: 180,
    priority: "high",
    status: "pending",
    reminderEnabled: true,
    createdBy: 7n,
    ...overrides,
  };
}

// 돌봄 알림 정책과 실패 상태 계산의 대표 사례를 검증합니다.
// 이 스크립트가 실패하면 모바일 알림과 대시보드 상태 배지가 실제 제품 의도와 어긋났다는 뜻입니다.
function main() {
  const checkupPolicy = careReminderPolicy("checkup", "high");
  assert.deepEqual(
    checkupPolicy.leadDays,
    [7, 1, 0],
    "high checkups should get advance reminders",
  );
  assert.equal(
    checkupPolicy.delivery,
    "push_candidate",
    "high checkups should be push candidates",
  );

  const dueSoon = buildCarePlanMetadata(
    schedule(),
    7n,
    new Date("2026-05-17T09:00:00.000+09:00"),
  );
  assert.equal(dueSoon.failureStatus, "due_soon");
  assert.equal(dueSoon.responsibleLabel, "나");
  assert.equal(dueSoon.delivery, "push_candidate");

  const missedRepeated = buildCarePlanMetadata(
    schedule({
      dueDate: date("2026-05-01"),
      scheduleType: "heartworm",
      repeatCycleDays: 30,
    }),
    8n,
    new Date("2026-05-17T09:00:00.000+09:00"),
  );
  assert.equal(missedRepeated.failureStatus, "missed_repeated");
  assert.equal(missedRepeated.responsibleLabel, "가족 구성원");
  assert.equal(missedRepeated.delivery, "push_candidate");

  console.log("Care plan checks passed");
}

main();
