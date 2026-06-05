// 이 파일은 반려견의 돌봄 계획을 계산하는 순수 도메인 로직을 담고 있습니다.
// 예방접종, 건강 상태, 기본 프로필 정보를 바탕으로 다음 행동 항목을 만들어 API가 재사용할 수 있게 합니다.
// UI 문구보다 계산 기준이 중요하므로 조건을 바꿀 때는 검증 스크립트와 함께 수정해야 합니다.

import type { Prisma, PrismaClient } from "@prisma/client";

type Tx = Prisma.TransactionClient | PrismaClient;

const dayMs = 24 * 60 * 60 * 1000;

type CareScheduleLike = {
  id: bigint;
  scheduleType: string;
  title: string;
  dueDate: Date;
  repeatCycleDays: number | null;
  priority: string;
  status: string;
  reminderEnabled: boolean;
  createdBy: bigint | null;
  assignedTo?: bigint | null;
};

const scheduleTypeLabels: Record<string, string> = {
  heartworm: "심장사상충",
  medication: "복약",
  deworming: "구충",
  vaccine: "예방접종",
  checkup: "건강검진",
  grooming: "미용·위생",
};

// 돌봄 일정 날짜를 계산할 때 사용하는 단순 날짜 더하기 헬퍼입니다.
// 시간대 계산보다 상대 간격이 중요하므로 밀리초 기준으로 기준일에서 이동합니다.
function addDays(base: Date, days: number) {
  return new Date(base.getTime() + days * dayMs);
}

// 일정 만료 여부는 시각이 아니라 날짜 단위로 판단합니다.
// 같은 날 오전/오후 차이 때문에 오늘 할 일이 지연으로 보이지 않도록 자정 기준으로 맞춥니다.
function startOfDay(date: Date) {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate());
}

// API 코드값을 사용자에게 보여줄 한국어 일정 타입 이름으로 변환합니다.
// 새 일정 타입이 생기면 scheduleTypeLabels에 추가하고 여기서는 안전하게 기본값을 반환합니다.
export function careScheduleTypeLabel(scheduleType: string) {
  return scheduleTypeLabels[scheduleType] ?? "돌봄";
}

// 일정 종류와 우선순위에 따라 알림 후보 시점과 전달 방식을 정합니다.
// 현재는 로컬 알림 중심이지만, 고우선순위 항목은 추후 푸시 알림 후보로 표시합니다.
export function careReminderPolicy(scheduleType: string, priority: string) {
  const highPriority = priority === "high";
  if (scheduleType === "vaccine" || scheduleType === "checkup") {
    return {
      leadDays: highPriority ? [7, 1, 0] : [3, 0],
      hour: 9,
      minute: 0,
      delivery: highPriority ? "push_candidate" : "local",
    };
  }
  if (scheduleType === "heartworm" || scheduleType === "medication") {
    return {
      leadDays: highPriority ? [1, 0] : [0],
      hour: 8,
      minute: 0,
      delivery: highPriority ? "push_candidate" : "local",
    };
  }
  if (scheduleType === "deworming") {
    return {
      leadDays: [3, 0],
      hour: 9,
      minute: 0,
      delivery: highPriority ? "push_candidate" : "local",
    };
  }
  return {
    leadDays: highPriority ? [1, 0] : [0],
    hour: scheduleType === "grooming" ? 10 : 9,
    minute: 0,
    delivery: "local",
  };
}

// 돌봄 일정 한 건에 대해 화면에서 필요한 상태 메타데이터를 계산합니다.
// 남은 날짜, 지연 여부, 반복 일정 실패 상태, 담당자 라벨, 알림 정책을 한 번에 만들어 줍니다.
export function buildCarePlanMetadata(
  schedule: CareScheduleLike,
  viewerId: bigint,
  now = new Date(),
) {
  const today = startOfDay(now);
  const dueDay = startOfDay(schedule.dueDate);
  const dueInDays = Math.round((dueDay.getTime() - today.getTime()) / dayMs);
  const overdueDays = Math.max(0, -dueInDays);
  const repeatFailureThreshold = schedule.repeatCycleDays
    ? Math.max(2, Math.min(7, Math.ceil(schedule.repeatCycleDays * 0.1)))
    : 3;
  const failureStatus =
    schedule.status !== "pending"
      ? "closed"
      : overdueDays >= repeatFailureThreshold
        ? "missed_repeated"
        : overdueDays > 0
          ? "overdue"
          : dueInDays === 0
            ? "due_today"
            : dueInDays <= 7
              ? "due_soon"
              : "ok";
  const policy = careReminderPolicy(schedule.scheduleType, schedule.priority);
  const responsibleUserId = schedule.assignedTo ?? schedule.createdBy;
  const responsibleLabel = responsibleUserId
    ? responsibleUserId === viewerId
      ? "나"
      : "가족 구성원"
    : "담당자 미지정";
  const pushCandidate =
    policy.delivery === "push_candidate" ||
    failureStatus === "missed_repeated" ||
    (schedule.priority === "high" && failureStatus !== "ok");

  return {
    typeLabel: careScheduleTypeLabel(schedule.scheduleType),
    dueInDays,
    overdueDays,
    failureStatus,
    failureMessage:
      failureStatus === "missed_repeated"
        ? "반복 일정이 지연되고 있어 담당자 확인이 필요합니다."
        : failureStatus === "overdue"
          ? "예정일이 지나 완료 또는 건너뛰기 확인이 필요합니다."
          : null,
    reminderPolicy: policy,
    delivery: pushCandidate ? "push_candidate" : "local",
    responsibleUserId,
    responsibleLabel,
    responsibilitySource: schedule.assignedTo
      ? "assignee"
      : schedule.createdBy
        ? "creator"
        : "none",
  };
}

// 원본 일정 데이터에 계산된 carePlan 블록을 붙입니다.
// 라우트 응답에서 이 함수를 통과시키면 모바일은 날짜 계산을 다시 하지 않고 표시만 담당합니다.
export function decorateCareSchedule<T extends CareScheduleLike>(
  schedule: T,
  viewerId: bigint,
  now = new Date(),
) {
  return {
    ...schedule,
    carePlan: buildCarePlanMetadata(schedule, viewerId, now),
  };
}

// 새 반려견을 등록했을 때 기본 돌봄 일정을 생성합니다.
// 나이에 따라 백신과 검진 주기를 다르게 잡고, 이미 같은 타입의 pending 일정이 있으면 중복 생성을 피합니다.
export async function generateDefaultCareSchedules(tx: Tx, dogId: bigint, baseDate: Date, createdBy?: bigint) {
  const dog = await tx.dog.findUniqueOrThrow({ where: { id: dogId } });
  const ageYears = dog.birthDate ? Math.max(0, (baseDate.getTime() - dog.birthDate.getTime()) / (365.25 * dayMs)) : 3;

  const templates = [
    {
      scheduleType: "heartworm",
      title: "심장사상충 예방",
      description: "월 1회 권장되는 예방 일정입니다.",
      dueDate: addDays(baseDate, 7),
      repeatCycleDays: 30,
      priority: "high",
    },
    {
      scheduleType: "deworming",
      title: "정기 구충",
      description: "기본 구충 관리 일정입니다.",
      dueDate: addDays(baseDate, 30),
      repeatCycleDays: 90,
      priority: "medium",
    },
    {
      scheduleType: "vaccine",
      title: ageYears < 1 ? "기초 예방접종 확인" : "광견병 예방접종",
      description: ageYears < 1 ? "어린 강아지의 기초 접종 이력을 확인하세요." : "연 1회 권장되는 예방 일정입니다.",
      dueDate: addDays(baseDate, ageYears < 1 ? 14 : 60),
      repeatCycleDays: ageYears < 1 ? null : 365,
      priority: "high",
    },
    {
      scheduleType: "checkup",
      title: ageYears >= 7 ? "노령견 건강검진" : "정기 건강검진",
      description: ageYears >= 7 ? "노령견은 더 짧은 주기의 검진을 권장합니다." : "반기 또는 연 1회 검진 일정을 관리하세요.",
      dueDate: addDays(baseDate, ageYears >= 7 ? 45 : 90),
      repeatCycleDays: ageYears >= 7 ? 180 : 365,
      priority: ageYears >= 7 ? "high" : "medium",
    },
    {
      scheduleType: "grooming",
      title: "미용 및 위생 관리",
      description: "피부와 위생 상태를 주기적으로 확인하세요.",
      dueDate: addDays(baseDate, 45),
      repeatCycleDays: 60,
      priority: "low",
    },
  ];

  const existing = await tx.careSchedule.count({ where: { dogId, sourceType: "system" } });
  if (existing > 0) return 0;

  await tx.careSchedule.createMany({
    data: templates.map((template) => ({
      ...template,
      dogId,
      createdBy,
      sourceType: "system",
      reminderEnabled: true,
    })),
  });

  return templates.length;
}

// 새 고양이를 등록했을 때 기본 돌봄 일정을 생성합니다.
// 고양이 예방접종과 검진 기준은 반려견과 다르므로 별도 템플릿을 사용하고, 이미 시스템 일정이 있으면 중복 생성을 피합니다.
export async function generateDefaultCatCareSchedules(tx: Tx, catId: bigint, baseDate: Date, createdBy?: bigint) {
  const cat = await tx.cat.findUniqueOrThrow({ where: { id: catId } });
  const ageYears = cat.birthDate ? Math.max(0, (baseDate.getTime() - cat.birthDate.getTime()) / (365.25 * dayMs)) : 3;

  // 기본 템플릿은 심장사상충, 구충, FVRCP, 광견병, 검진, 위생 관리를 포함합니다.
  // 나이에 따라 기초 접종/노령묘 검진 문구와 반복 주기를 달리 잡습니다.
  const templates = [
    {
      scheduleType: "heartworm",
      title: "심장사상충 예방",
      description: "고양이도 월 1회 심장사상충 예방이 권장됩니다.",
      dueDate: addDays(baseDate, 7),
      repeatCycleDays: 30,
      priority: "high",
    },
    {
      scheduleType: "deworming",
      title: "정기 구충",
      description: "분기별 구충 관리 일정입니다.",
      dueDate: addDays(baseDate, 30),
      repeatCycleDays: 90,
      priority: "medium",
    },
    {
      scheduleType: "vaccine",
      title: ageYears < 1 ? "기초 3종 접종 확인 (FVRCP)" : "고양이 3종 부스터 접종",
      description: ageYears < 1
        ? "범백혈구감소증·헤르페스바이러스·칼리시바이러스 기초 접종 이력을 확인하세요."
        : "FVRCP 연 1회 부스터 접종 일정입니다.",
      dueDate: addDays(baseDate, ageYears < 1 ? 14 : 60),
      repeatCycleDays: ageYears < 1 ? null : 365,
      priority: "high",
    },
    {
      scheduleType: "vaccine",
      title: "광견병 예방접종",
      description: "연 1회 권장되는 광견병 예방 일정입니다.",
      dueDate: addDays(baseDate, 75),
      repeatCycleDays: 365,
      priority: "high",
    },
    {
      scheduleType: "checkup",
      title: ageYears >= 8 ? "노령묘 건강검진" : "정기 건강검진",
      description: ageYears >= 8 ? "노령묘는 더 짧은 주기의 검진을 권장합니다." : "반기 또는 연 1회 검진 일정을 관리하세요.",
      dueDate: addDays(baseDate, ageYears >= 8 ? 45 : 90),
      repeatCycleDays: ageYears >= 8 ? 180 : 365,
      priority: ageYears >= 8 ? "high" : "medium",
    },
    {
      scheduleType: "grooming",
      title: "피부·위생 관리",
      description: "고양이 피부 상태와 발톱, 귀를 주기적으로 확인하세요.",
      dueDate: addDays(baseDate, 60),
      repeatCycleDays: 90,
      priority: "low",
    },
  ];

  // sourceType=system 일정이 이미 있으면 온보딩 재시도나 재계산 과정에서 같은 일정이 중복되지 않게 합니다.
  const existing = await tx.catCareSchedule.count({ where: { catId, sourceType: "system" } });
  if (existing > 0) return 0;

  await tx.catCareSchedule.createMany({
    data: templates.map((template) => ({
      ...template,
      catId,
      createdBy,
      sourceType: "system",
      reminderEnabled: true,
    })),
  });

  return templates.length;
}
