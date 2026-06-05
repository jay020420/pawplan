// 이 파일은 병원 방문 기록을 사용자가 이해하기 쉬운 리포트 형태로 정리하는 도메인 로직입니다.
// 증상, 처방, 비용, 후속 조치 같은 입력을 요약하고 다음 확인 항목을 만들어 줍니다.
// 의료 판단을 대신하지 않도록 표현과 추천 강도는 보수적으로 유지해야 합니다.

import type { Prisma, PrismaClient } from "@prisma/client";

type Tx = Prisma.TransactionClient | PrismaClient;

type HealthLogRow = {
  logType: string;
  title: string | null;
  recordedAt: Date;
  valueNumeric: Prisma.Decimal | null;
  valueUnit: string | null;
  memo: string | null;
};

type MedicationRow = {
  medicationName: string;
  dosage: string | null;
  frequencyText: string | null;
  startedOn: Date | null;
  endedOn: Date | null;
  notes: string | null;
};

type ConditionRow = {
  conditionType: string;
  conditionName: string;
  severity: string | null;
  diagnosedOn: Date | null;
  status: string;
  notes: string | null;
};

type MedicalVisitRow = {
  hospitalName: string;
  veterinarianName: string | null;
  visitDate: Date;
  visitReason: string | null;
  symptoms: string | null;
  diagnosis: string | null;
  treatment: string | null;
  prescribedItems: string | null;
  followUpDate: Date | null;
  notes: string | null;
};

type ReportQuestion = {
  priority: "high" | "medium" | "low";
  question: string;
  reason: string;
  source: string;
};

type MissingRecord = {
  severity: "high" | "medium" | "low";
  title: string;
  reason: string;
};

const dayMs = 24 * 60 * 60 * 1000;

export const visitReportNotice =
  "이 리포트는 보호자가 입력한 기록을 병원 방문 전에 정리하기 위한 자료이며, 진단이나 치료 판단을 대체하지 않습니다.";

// 리포트 본문에 들어갈 날짜는 긴 ISO 문자열 대신 yyyy-mm-dd 형태로 통일합니다.
// 값이 없으면 null을 유지해 호출부가 빈 날짜를 자연스럽게 생략할 수 있게 합니다.
function formatDate(date: Date | null | undefined) {
  return date ? date.toISOString().slice(0, 10) : null;
}

// 사용자가 입력한 텍스트 중 공백뿐인 값은 없는 값으로 취급합니다.
// 리포트 문장에 빈 문자열이 섞여 어색한 쉼표나 설명이 생기는 것을 막습니다.
function textOrNull(value: string | null | undefined) {
  const trimmed = value?.trim();
  return trimmed && trimmed.length > 0 ? trimmed : null;
}

// 생일이 있는 경우 현재 나이를 계산합니다.
// 나이는 질문 우선순위와 부족한 기록 판단에 참고용으로만 사용합니다.
function ageYears(birthDate: Date | null) {
  return birthDate
    ? Math.floor((Date.now() - birthDate.getTime()) / (365.25 * dayMs))
    : null;
}

// 건강 로그 한 건을 리포트에 들어갈 짧은 설명으로 바꿉니다.
// 메모, 제목, 기본 증상 라벨 순서로 가장 사용자가 입력한 의미가 큰 값을 우선합니다.
function logLabel(log: HealthLogRow) {
  return textOrNull(log.memo) ?? textOrNull(log.title) ?? "증상 메모";
}

// 복약 정보를 약 이름, 용량, 빈도 순으로 이어 붙여 진료 전 확인하기 쉬운 문장 조각으로 만듭니다.
function medicationLabel(medication: MedicationRow) {
  return [
    medication.medicationName,
    medication.dosage,
    medication.frequencyText,
  ]
    .filter(Boolean)
    .join(" ");
}

// 병원 방문 기록을 날짜, 병원명, 방문 이유 중심의 짧은 라벨로 변환합니다.
// 리포트에서 과거 방문 목록을 빠르게 훑기 위한 표시용 문자열입니다.
function visitLabel(visit: MedicalVisitRow) {
  return [
    formatDate(visit.visitDate),
    visit.hospitalName,
    textOrNull(visit.visitReason) ??
      textOrNull(visit.diagnosis) ??
      textOrNull(visit.symptoms),
  ]
    .filter(Boolean)
    .join(" ");
}

// 최근 체중 기록의 처음과 끝을 비교해 변화 방향과 변화율을 계산합니다.
// 기록이 2개 미만이거나 숫자로 해석할 수 없으면 추세 판단을 하지 않습니다.
function weightTrend(weights: readonly HealthLogRow[]) {
  if (weights.length < 2) return null;
  const current = Number(weights[0]!.valueNumeric);
  const previous = Number(weights[weights.length - 1]!.valueNumeric);
  if (!Number.isFinite(current) || !Number.isFinite(previous)) return null;
  const deltaKg = Number((current - previous).toFixed(2));
  const deltaPct =
    previous > 0 ? Number(((deltaKg / previous) * 100).toFixed(1)) : 0;
  return {
    previousWeightKg: previous,
    currentWeightKg: current,
    deltaKg,
    deltaPct,
    direction: deltaKg > 0 ? "increased" : deltaKg < 0 ? "decreased" : "flat",
  };
}

// 최근 30일 안에 생긴 증상, 체중 변화, 방문, 복약, 질환 변화를 요약합니다.
// 변화가 없을 때도 리포트가 비어 보이지 않도록 기록 보강 안내를 하나 추가합니다.
function buildRecentChanges(args: {
  symptoms30: readonly HealthLogRow[];
  weights30: readonly HealthLogRow[];
  visits30: readonly MedicalVisitRow[];
  medications30: readonly MedicationRow[];
  conditions30: readonly ConditionRow[];
}) {
  const changes: { type: string; title: string; detail: string }[] = [];
  // 증상은 방문 사유와 바로 연결되므로 가장 먼저 요약합니다.
  // 최근 기록이 많아도 리포트가 길어지지 않도록 대표 3건만 detail에 넣습니다.
  if (args.symptoms30.length > 0) {
    changes.push({
      type: "symptom",
      title: `증상 기록 ${args.symptoms30.length}건`,
      detail: args.symptoms30.slice(0, 3).map(logLabel).join(", "),
    });
  }
  // 체중 변화는 방문 중 식단/운동/약 용량 상담으로 이어질 수 있어 별도 change로 분리합니다.
  // 0kg 변화는 의미 있는 이벤트가 아니므로 리포트에 추가하지 않습니다.
  const trend = weightTrend(args.weights30);
  if (trend && Math.abs(trend.deltaKg) > 0) {
    changes.push({
      type: "weight",
      title: `체중 ${trend.deltaKg > 0 ? "증가" : "감소"}`,
      detail: `${trend.previousWeightKg}kg에서 ${trend.currentWeightKg}kg로 ${Math.abs(trend.deltaKg)}kg 변화했습니다.`,
    });
  }
  if (args.visits30.length > 0) {
    changes.push({
      type: "visit",
      title: `병원 방문 ${args.visits30.length}회`,
      detail: args.visits30.slice(0, 3).map(visitLabel).join(", "),
    });
  }
  // 새로 시작된 복약과 질환은 의료진에게 반드시 최신 상태로 전달되어야 합니다.
  // 이름 중심으로 묶어 짧게 보여주고, 자세한 용량/메모는 아래 복약 섹션에서 다시 제공합니다.
  if (args.medications30.length > 0) {
    changes.push({
      type: "medication",
      title: `최근 시작된 복약 ${args.medications30.length}건`,
      detail: args.medications30.map(medicationLabel).join(", "),
    });
  }
  if (args.conditions30.length > 0) {
    changes.push({
      type: "condition",
      title: `최근 등록된 질환 ${args.conditions30.length}건`,
      detail: args.conditions30
        .map((condition) => condition.conditionName)
        .join(", "),
    });
  }
  // 최근 변화가 하나도 없더라도 빈 리포트를 만들지 않고,
  // 보호자에게 다음 방문 전 어떤 기록을 보강하면 좋은지 안내합니다.
  if (changes.length === 0) {
    changes.push({
      type: "none",
      title: "최근 30일 주요 변화 기록 없음",
      detail: "방문 전 증상, 체중, 복약 변화를 추가하면 상담 품질이 좋아집니다.",
    });
  }
  return changes;
}

// 보호자가 병원에서 물어볼 만한 질문 후보를 만듭니다.
// 증상 반복, 체중 변화, 복약, 질환, 최근 방문 같은 입력을 우선순위별 질문으로 바꿉니다.
function buildQuestions(args: {
  symptoms30: readonly HealthLogRow[];
  trend: ReturnType<typeof weightTrend>;
  medications: readonly MedicationRow[];
  conditions: readonly ConditionRow[];
  visits30: readonly MedicalVisitRow[];
}) {
  const questions: ReportQuestion[] = [];

  // 최근 증상은 진료 의사결정에 가장 직접적이므로 높은 우선순위 질문으로 올립니다.
  // 질문에는 증상 이름뿐 아니라 보호자가 쓴 메모를 붙여 병원에서 맥락을 잃지 않게 합니다.
  if (args.symptoms30.length > 0) {
    questions.push({
      priority: "high",
      question: "최근 반복된 증상이 기존 질환이나 복약과 관련이 있을까요?",
      reason: args.symptoms30.slice(0, 3).map(logLabel).join(", "),
      source: "최근 30일 증상 기록",
    });
  }

  // 5% 이상 체중 변화는 소형견에게도 의미가 커서 식단/활동/검사 질문을 자동으로 제안합니다.
  if (args.trend && Math.abs(args.trend.deltaPct) >= 5) {
    questions.push({
      priority: "high",
      question: "최근 체중 변화에 맞춰 식단, 운동량, 검사가 조정되어야 할까요?",
      reason: `${args.trend.previousWeightKg}kg에서 ${args.trend.currentWeightKg}kg로 ${args.trend.deltaPct}% 변화했습니다.`,
      source: "최근 체중 기록",
    });
  }

  // 복약과 활성 질환은 항상 방문 질문 후보가 됩니다.
  // 리포트는 진단을 대신하지 않으므로 "확인해 달라"는 형태의 보수적인 문장으로 남깁니다.
  if (args.medications.length > 0) {
    questions.push({
      priority: "medium",
      question: "현재 복용약의 용량, 복용 기간, 부작용 체크 포인트를 확인해 주세요.",
      reason: args.medications.slice(0, 4).map(medicationLabel).join(", "),
      source: "활성 복약 기록",
    });
  }

  if (args.conditions.length > 0) {
    questions.push({
      priority: "medium",
      question: "등록된 질환의 추적 검사 주기와 악화 신호는 무엇인가요?",
      reason: args.conditions
        .slice(0, 4)
        .map((condition) => condition.conditionName)
        .join(", "),
      source: "활성 질환 기록",
    });
  }

  // 최근 방문에서 추적 날짜가 잡힌 경우에는 이번 방문 목적과 연결되는지 확인하게 합니다.
  // 같은 기간의 여러 방문을 하나로 묶어 보호자가 일정 누락을 발견하기 쉽도록 합니다.
  const followUps = args.visits30.filter((visit) => visit.followUpDate);
  if (followUps.length > 0) {
    questions.push({
      priority: "medium",
      question: "이전 방문에서 잡힌 추적 일정과 이번 방문 목적이 맞게 이어지고 있나요?",
      reason: followUps
        .map((visit) => `${visit.hospitalName} ${formatDate(visit.followUpDate)}`)
        .join(", "),
      source: "최근 병원 방문",
    });
  }

  if (questions.length === 0) {
    // 데이터 기반 질문이 없을 때도 기본 검진 범위를 묻는 질문을 남겨 리포트가 비어 보이지 않게 합니다.
    questions.push({
      priority: "low",
      question: "현재 기록 기준으로 이번 방문에서 우선 확인해야 할 기본 검진 범위는 무엇인가요?",
      reason: "최근 변화 기록이 적어 기본 건강 상태 확인 질문을 우선 제안합니다.",
      source: "리포트 기본 질문",
    });
  }

  return questions.slice(0, 6);
}

// 리포트 신뢰도를 높이기 위해 더 입력하면 좋은 기록을 계산합니다.
// 부족한 체중, 증상, 복약, 방문 기록을 심각도와 함께 안내합니다.
function buildMissingRecords(args: {
  symptoms30: readonly HealthLogRow[];
  weights30: readonly HealthLogRow[];
  medications: readonly MedicationRow[];
  conditions: readonly ConditionRow[];
  visits: readonly MedicalVisitRow[];
}) {
  const missing: MissingRecord[] = [];
  // 최근 증상/체중 기록이 비어 있으면 이번 방문의 변화 설명 근거가 약해집니다.
  // 보호자에게 무엇을 더 적어야 하는지 바로 보이도록 별도 누락 항목으로 추가합니다.
  if (args.symptoms30.length === 0) {
    missing.push({
      severity: "medium",
      title: "최근 30일 증상 기록 없음",
      reason: "기침, 가려움, 구토, 식욕 변화처럼 방문 사유와 연결되는 기록이 비어 있습니다.",
    });
  }
  if (args.weights30.length === 0) {
    missing.push({
      severity: "medium",
      title: "최근 30일 체중 기록 없음",
      reason: "체중 변화는 복약 용량, 식단, 관절 부담 판단에 자주 쓰입니다.",
    });
  }
  // 복약 기록은 이름만으로는 의료진이 용량 안정성을 판단하기 어렵습니다.
  // 용량 또는 복용 주기가 비어 있는 항목은 높은 우선순위로 보강을 요청합니다.
  for (const medication of args.medications) {
    if (!textOrNull(medication.dosage) || !textOrNull(medication.frequencyText)) {
      missing.push({
        severity: "high",
        title: `${medication.medicationName} 복약 정보 보강 필요`,
        reason: "용량 또는 복용 주기가 비어 있어 진료 전 확인이 필요합니다.",
      });
    }
  }
  // 질환 기록은 중증도와 진단일이 있어야 진행 여부를 추적하기 쉽습니다.
  // 이미 활성/관찰 중인 질환만 들어오므로 누락은 낮은 우선순위 안내로 처리합니다.
  for (const condition of args.conditions) {
    if (!condition.severity || !condition.diagnosedOn) {
      missing.push({
        severity: "low",
        title: `${condition.conditionName} 질환 정보 보강 필요`,
        reason: "진단일 또는 중증도 기록이 비어 있어 추적 상담 근거가 약합니다.",
      });
    }
  }
  // 최근 방문 기록 중 진단이나 처치가 빠진 항목은 다음 병원 상담에서 맥락이 끊길 수 있습니다.
  // 너무 오래된 방문까지 모두 훑지 않고 최신 3건만 확인해 리포트 길이를 제한합니다.
  for (const visit of args.visits.slice(0, 3)) {
    if (!textOrNull(visit.diagnosis) || !textOrNull(visit.treatment)) {
      missing.push({
        severity: "low",
        title: `${formatDate(visit.visitDate)} 방문 결과 보강 필요`,
        reason: "진단 또는 처치 내용이 비어 있어 이전 진료 맥락을 설명하기 어렵습니다.",
      });
    }
  }
  if (missing.length === 0) {
    // 현재 필수 누락이 없더라도 사진이나 증상 시작일처럼 추가로 도움이 되는 자료를 안내합니다.
    missing.push({
      severity: "low",
      title: "큰 누락 기록 없음",
      reason: "방문 전 증상 시작일과 사진 자료가 있으면 추가로 준비해 주세요.",
    });
  }
  return missing.slice(0, 8);
}

// 리포트 본문에 들어갈 섹션을 Markdown 비슷한 텍스트 블록으로 렌더링합니다.
// 저장된 reportBody는 사람이 바로 읽을 수 있어야 하므로 배열 데이터를 문자열로 정리합니다.
function renderSection(title: string, lines: readonly string[]) {
  return [`[${title}]`, ...lines.map((line) => `- ${line}`)].join("\n");
}

// 반려견의 최근 건강 데이터를 모아 방문 준비용 리포트를 생성합니다.
// 데이터 조회, 변화 요약, 질문 생성, 부족한 기록 안내를 한 번에 수행하고 DB에 저장합니다.
export async function buildVisitReport(tx: Tx, dogId: bigint, userId: bigint) {
  const now = new Date();
  const since30 = new Date(now.getTime() - 30 * dayMs);
  const since90 = new Date(now.getTime() - 90 * dayMs);

  // 리포트에 필요한 최신 기록을 한 번에 모읍니다.
  // 증상은 90일치를 보되, 질문 생성과 변화 요약은 아래에서 30일 창으로 다시 좁힙니다.
  const [dog, healthLogs, weights, medications, conditions, visits] =
    await Promise.all([
      tx.dog.findUniqueOrThrow({ where: { id: dogId } }),
      tx.healthLog.findMany({
        where: { dogId, recordedAt: { gte: since90 } },
        orderBy: { recordedAt: "desc" },
        take: 40,
      }),
      tx.healthLog.findMany({
        where: { dogId, logType: "weight", valueNumeric: { not: null } },
        orderBy: { recordedAt: "desc" },
        take: 12,
      }),
      tx.dogMedication.findMany({
        where: { dogId, isActive: true },
        orderBy: { startedOn: "desc" },
        take: 10,
      }),
      tx.dogCondition.findMany({
        where: { dogId, status: { in: ["active", "monitoring"] } },
        orderBy: { updatedAt: "desc" },
        take: 10,
      }),
      tx.medicalVisit.findMany({
        where: { dogId },
        orderBy: { visitDate: "desc" },
        take: 8,
      }),
    ]);

  // 같은 원본 목록에서 리포트 목적별 부분집합을 만듭니다.
  // 30일 창은 "이번 방문에서 꼭 말할 변화", 전체 목록은 복약/질환 맥락과 과거 방문 요약에 사용합니다.
  const symptoms = healthLogs.filter((log) => log.logType === "symptom");
  // 최근 30일 증상은 최근 변화와 질문 우선순위를 결정하는 핵심 표본입니다.
  const symptoms30 = symptoms.filter((log) => log.recordedAt >= since30);
  // 최근 30일 체중은 급격한 증감 질문과 누락 기록 판단에 사용합니다.
  const weights30 = weights.filter((log) => log.recordedAt >= since30);
  // 최근 30일 방문은 후속 일정 질문과 최근 진료 맥락 요약에 사용합니다.
  const visits30 = visits.filter((visit) => visit.visitDate >= since30);
  const medications30 = medications.filter(
    (medication) => medication.startedOn && medication.startedOn >= since30,
  );
  const conditions30 = conditions.filter(
    (condition) => condition.diagnosedOn && condition.diagnosedOn >= since30,
  );
  const trend = weightTrend(weights30.length >= 2 ? weights30 : weights);

  // 변화 요약, 질문, 누락 기록은 같은 입력을 서로 다른 관점으로 해석합니다.
  // 화면과 저장 텍스트가 동일한 판단 근거를 공유하도록 먼저 구조화된 배열로 계산합니다.
  const recentChanges = buildRecentChanges({
    symptoms30,
    weights30,
    visits30,
    medications30,
    conditions30,
  });
  const questionList = buildQuestions({
    symptoms30,
    trend,
    medications,
    conditions,
    visits30,
  });
  const missingRecords = buildMissingRecords({
    symptoms30,
    weights30,
    medications,
    conditions,
    visits,
  });

  // API 응답용 summaryJson은 모바일 화면에서 카드와 목록으로 바로 펼칠 수 있는 구조를 유지합니다.
  // 사용자 입력 문자열은 공백을 정리하고, 날짜는 yyyy-mm-dd로 줄여 공유 텍스트와 JSON의 표현을 맞춥니다.
  const age = ageYears(dog.birthDate);
  // 최신 증상은 리포트 카드에서 빠르게 확인할 수 있도록 최대 5건만 표시합니다.
  const latestSymptoms = symptoms.slice(0, 5).map((log) => ({
    recordedAt: formatDate(log.recordedAt),
    title: textOrNull(log.title),
    memo: logLabel(log),
  }));
  // 활성 복약은 약 이름과 용량/빈도 누락 여부를 화면에서 바로 확인할 수 있게 정규화합니다.
  const activeMedications = medications.map((medication) => ({
    name: medication.medicationName,
    dosage: textOrNull(medication.dosage),
    frequencyText: textOrNull(medication.frequencyText),
    startedOn: formatDate(medication.startedOn),
    notes: textOrNull(medication.notes),
    label: medicationLabel(medication),
  }));
  // 활성 질환은 추적 상담에 필요한 진단일, 심각도, 상태를 함께 담습니다.
  const activeConditions = conditions.map((condition) => ({
    type: condition.conditionType,
    name: condition.conditionName,
    severity: textOrNull(condition.severity),
    diagnosedOn: formatDate(condition.diagnosedOn),
    status: condition.status,
    notes: textOrNull(condition.notes),
  }));
  // 최근 방문은 병원명과 진단/처치/후속일을 한 구조로 묶어 이전 진료 맥락을 보존합니다.
  const recentVisits = visits.map((visit) => ({
    hospitalName: visit.hospitalName,
    veterinarianName: textOrNull(visit.veterinarianName),
    visitDate: formatDate(visit.visitDate),
    visitReason: textOrNull(visit.visitReason),
    symptoms: textOrNull(visit.symptoms),
    diagnosis: textOrNull(visit.diagnosis),
    treatment: textOrNull(visit.treatment),
    prescribedItems: textOrNull(visit.prescribedItems),
    followUpDate: formatDate(visit.followUpDate),
    notes: textOrNull(visit.notes),
    label: visitLabel(visit),
  }));

  const summary = {
    reportVersion: "vet_visit_summary_v2",
    generatedAt: now.toISOString(),
    dog: {
      name: dog.name,
      breed: dog.breed,
      ageYears: age,
      currentWeightKg: dog.currentWeightKg ? Number(dog.currentWeightKg) : null,
    },
    recent30Days: {
      windowStart: formatDate(since30),
      windowEnd: formatDate(now),
      symptomCount: symptoms30.length,
      visitCount: visits30.length,
      medicationStartCount: medications30.length,
      conditionStartCount: conditions30.length,
      weightTrend: trend,
      changes: recentChanges,
    },
    recentSymptoms: latestSymptoms,
    weightTrend: trend,
    activeMedications,
    conditions: activeConditions,
    recentVisits,
    questionList,
    missingRecords,
    share: {
      pdfStatus: "not_generated",
      pdfUrl: null,
      sharePath: null,
      suggestedFilename: `${dog.name}-visit-report-${formatDate(now)}.txt`,
      shareTextAvailable: true,
    },
  };

  // renderedText는 PDF가 아직 없어도 보호자가 병원에 바로 보여줄 수 있는 평문 백업입니다.
  // summaryJson과 같은 계산 결과를 사용해 화면 카드와 공유 문서가 서로 다른 이야기를 하지 않게 합니다.
  const title = `${formatDate(now)} 병원 방문 리포트`;
  const renderedText = [
    `${dog.name} / ${dog.breed}${age !== null ? ` / ${age}세` : ""}`,
    renderSection(
      "진료 전 핵심 요약",
      [
        symptoms30.length
          ? `최근 30일 증상 ${symptoms30.length}건: ${symptoms30
              .slice(0, 3)
              .map(logLabel)
              .join(", ")}`
          : "최근 30일 증상 기록 없음",
        trend
          ? `체중 변화: ${trend.previousWeightKg}kg -> ${trend.currentWeightKg}kg (${trend.deltaPct}%)`
          : "체중 변화 판단에 충분한 기록 없음",
        visits30.length
          ? `최근 30일 병원 방문 ${visits30.length}회`
          : "최근 30일 병원 방문 기록 없음",
      ],
    ),
    renderSection(
      "수의사에게 물어볼 질문",
      questionList.map((item) => `${item.question} (${item.reason})`),
    ),
    renderSection(
      "복약/질환",
      [
        medications.length
          ? `복용약: ${activeMedications.map((item) => item.label).join(", ")}`
          : "현재 복용약 기록 없음",
        conditions.length
          ? `주의 정보: ${activeConditions.map((item) => item.name).join(", ")}`
          : "등록된 알레르기/기저질환 없음",
      ],
    ),
    renderSection(
      "최근 방문",
      recentVisits.length
        ? recentVisits.slice(0, 5).map((visit) => visit.label)
        : ["최근 병원 방문 기록 없음"],
    ),
    renderSection(
      "누락/확인 필요 기록",
      missingRecords.map((item) => `${item.title}: ${item.reason}`),
    ),
    visitReportNotice,
  ].join("\n\n");

  // 생성한 구조화 요약과 평문을 같은 visitReport row에 저장합니다.
  // 이후 공유 파일/PDF 기능이 붙어도 이 row를 기준으로 재생성할 수 있게 generatedBy를 남깁니다.
  return tx.visitReport.create({
    data: {
      dogId,
      title,
      summaryJson: summary,
      renderedText,
      generatedBy: userId,
    },
  });
}

// 고양이의 최근 건강 데이터를 모아 병원 방문 준비용 리포트를 생성합니다.
// 반려견 리포트와 같은 질문/누락 기록 로직을 재사용하되 저장 대상과 summary 루트 키는 cat 전용 테이블에 맞춥니다.
export async function buildCatVisitReport(tx: Tx, catId: bigint, userId: bigint) {
  const now = new Date();
  const since30 = new Date(now.getTime() - 30 * dayMs);
  const since90 = new Date(now.getTime() - 90 * dayMs);

  // 리포트 작성에 필요한 고양이 프로필, 건강 로그, 복약, 질환, 방문 기록을 병렬로 조회합니다.
  // 최근 변화 판단은 30일 창을 쓰지만, 증상 목록은 충분한 맥락을 위해 90일치까지 가져옵니다.
  const [cat, healthLogs, weights, medications, conditions, visits] =
    await Promise.all([
      tx.cat.findUniqueOrThrow({ where: { id: catId } }),
      tx.catHealthLog.findMany({
        where: { catId, recordedAt: { gte: since90 } },
        orderBy: { recordedAt: "desc" },
        take: 40,
      }),
      tx.catHealthLog.findMany({
        where: { catId, logType: "weight", valueNumeric: { not: null } },
        orderBy: { recordedAt: "desc" },
        take: 12,
      }),
      tx.catMedication.findMany({
        where: { catId, isActive: true },
        orderBy: { startedOn: "desc" },
        take: 10,
      }),
      tx.catCondition.findMany({
        where: { catId, status: { in: ["active", "monitoring"] } },
        orderBy: { updatedAt: "desc" },
        take: 10,
      }),
      tx.catMedicalVisit.findMany({
        where: { catId },
        orderBy: { visitDate: "desc" },
        take: 8,
      }),
    ]);

  // 조회한 원본 목록을 리포트 목적별로 나눕니다.
  // 최근 시작된 복약/질환과 최근 방문은 수의사 질문 생성의 우선순위를 높이는 입력입니다.
  const symptoms = healthLogs.filter((log) => log.logType === "symptom");
  // 최근 30일 증상은 최근 변화와 질문 우선순위를 결정하는 핵심 표본입니다.
  const symptoms30 = symptoms.filter((log) => log.recordedAt >= since30);
  // 최근 30일 체중은 급격한 증감 질문과 누락 기록 판단에 사용합니다.
  const weights30 = weights.filter((log) => log.recordedAt >= since30);
  // 최근 30일 방문은 후속 일정 질문과 최근 진료 맥락 요약에 사용합니다.
  const visits30 = visits.filter((visit) => visit.visitDate >= since30);
  const medications30 = medications.filter(
    (m) => m.startedOn && m.startedOn >= since30,
  );
  const conditions30 = conditions.filter(
    (c) => c.diagnosedOn && c.diagnosedOn >= since30,
  );
  const trend = weightTrend(weights30.length >= 2 ? weights30 : weights);

  // 반려견/고양이 공통 리포트 빌더를 사용해 최근 변화, 질문, 누락 기록을 같은 기준으로 계산합니다.
  const recentChanges = buildRecentChanges({ symptoms30, weights30, visits30, medications30, conditions30 });
  const questionList = buildQuestions({ symptoms30, trend, medications, conditions, visits30 });
  const missingRecords = buildMissingRecords({ symptoms30, weights30, medications, conditions, visits });

  // 모바일 화면에서 바로 펼칠 수 있도록 summaryJson은 구조화된 배열과 날짜 문자열을 함께 보관합니다.
  const age = ageYears(cat.birthDate);
  // 최신 증상은 리포트 카드에서 빠르게 확인할 수 있도록 최대 5건만 표시합니다.
  const latestSymptoms = symptoms.slice(0, 5).map((log) => ({
    recordedAt: formatDate(log.recordedAt),
    title: textOrNull(log.title),
    memo: logLabel(log),
  }));
  // 활성 복약은 약 이름과 용량/빈도 누락 여부를 화면에서 바로 확인할 수 있게 정규화합니다.
  const activeMedications = medications.map((m) => ({
    name: m.medicationName,
    dosage: textOrNull(m.dosage),
    frequencyText: textOrNull(m.frequencyText),
    startedOn: formatDate(m.startedOn),
    notes: textOrNull(m.notes),
    label: medicationLabel(m),
  }));
  // 활성 질환은 추적 상담에 필요한 진단일, 심각도, 상태를 함께 담습니다.
  const activeConditions = conditions.map((c) => ({
    type: c.conditionType,
    name: c.conditionName,
    severity: textOrNull(c.severity),
    diagnosedOn: formatDate(c.diagnosedOn),
    status: c.status,
    notes: textOrNull(c.notes),
  }));
  // 최근 방문은 병원명과 진단/처치/후속일을 한 구조로 묶어 이전 진료 맥락을 보존합니다.
  const recentVisits = visits.map((visit) => ({
    hospitalName: visit.hospitalName,
    veterinarianName: textOrNull(visit.veterinarianName),
    visitDate: formatDate(visit.visitDate),
    visitReason: textOrNull(visit.visitReason),
    symptoms: textOrNull(visit.symptoms),
    diagnosis: textOrNull(visit.diagnosis),
    treatment: textOrNull(visit.treatment),
    prescribedItems: textOrNull(visit.prescribedItems),
    followUpDate: formatDate(visit.followUpDate),
    notes: textOrNull(visit.notes),
    label: visitLabel(visit),
  }));

  const summary = {
    reportVersion: "cat_vet_visit_summary_v1",
    generatedAt: now.toISOString(),
    cat: {
      name: cat.name,
      breed: cat.breed,
      ageYears: age,
      currentWeightKg: cat.currentWeightKg ? Number(cat.currentWeightKg) : null,
    },
    recent30Days: {
      windowStart: formatDate(since30),
      windowEnd: formatDate(now),
      symptomCount: symptoms30.length,
      visitCount: visits30.length,
      medicationStartCount: medications30.length,
      conditionStartCount: conditions30.length,
      weightTrend: trend,
      changes: recentChanges,
    },
    recentSymptoms: latestSymptoms,
    weightTrend: trend,
    activeMedications,
    conditions: activeConditions,
    recentVisits,
    questionList,
    missingRecords,
    share: {
      pdfStatus: "not_generated",
      pdfUrl: null,
      sharePath: null,
      suggestedFilename: `${cat.name}-visit-report-${formatDate(now)}.txt`,
      shareTextAvailable: true,
    },
  };

  // 공유 텍스트는 PDF 생성 기능이 없어도 병원에서 바로 보여줄 수 있는 백업 본문입니다.
  // summaryJson과 같은 계산 결과를 사용해 카드 화면과 공유 문서의 내용이 어긋나지 않게 합니다.
  const title = `${formatDate(now)} 병원 방문 리포트`;
  const renderedText = [
    `${cat.name} / ${cat.breed}${age !== null ? ` / ${age}세` : ""}`,
    renderSection(
      "진료 전 핵심 요약",
      [
        symptoms30.length
          ? `최근 30일 증상 ${symptoms30.length}건: ${symptoms30.slice(0, 3).map(logLabel).join(", ")}`
          : "최근 30일 증상 기록 없음",
        trend
          ? `체중 변화: ${trend.previousWeightKg}kg -> ${trend.currentWeightKg}kg (${trend.deltaPct}%)`
          : "체중 변화 판단에 충분한 기록 없음",
        visits30.length
          ? `최근 30일 병원 방문 ${visits30.length}회`
          : "최근 30일 병원 방문 기록 없음",
      ],
    ),
    renderSection(
      "수의사에게 물어볼 질문",
      questionList.map((item) => `${item.question} (${item.reason})`),
    ),
    renderSection(
      "복약/질환",
      [
        medications.length
          ? `복용약: ${activeMedications.map((item) => item.label).join(", ")}`
          : "현재 복용약 기록 없음",
        conditions.length
          ? `주의 정보: ${activeConditions.map((item) => item.name).join(", ")}`
          : "등록된 알레르기/기저질환 없음",
      ],
    ),
    renderSection(
      "최근 방문",
      recentVisits.length
        ? recentVisits.slice(0, 5).map((visit) => visit.label)
        : ["최근 병원 방문 기록 없음"],
    ),
    renderSection(
      "누락/확인 필요 기록",
      missingRecords.map((item) => `${item.title}: ${item.reason}`),
    ),
    visitReportNotice,
  ].join("\n\n");

  // 고양이 전용 visit report 테이블에 구조화 JSON과 렌더링된 본문을 함께 저장합니다.
  // generatedBy는 이후 가족 협업 감사 기록이나 공유 기능에서 작성자를 확인하는 기준입니다.
  return tx.catVisitReport.create({
    data: {
      catId,
      title,
      summaryJson: summary,
      renderedText,
      generatedBy: userId,
    },
  });
}
