// 이 스크립트는 개발과 시연에 필요한 데모 데이터를 데이터베이스에 채워 넣습니다.
// 사용자, 반려견, 기록, 협업 정보가 앱 화면에서 바로 보이도록 관계형 데이터 순서를 맞춥니다.
// 스키마가 바뀌면 이 시드 데이터도 함께 바꿔야 첫 실행 경험이 깨지지 않습니다.

import { PrismaClient } from "@prisma/client";
import { hashPassword } from "../src/auth.js";
import { generateDefaultCareSchedules } from "../src/domain/carePlan.js";
import { recalculateCostForecasts } from "../src/domain/costForecast.js";
import { buildVisitReport } from "../src/domain/visitReport.js";

const prisma = new PrismaClient();

const demoAccount = {
  email: "demo@pawplan.kr",
  password: "password123",
  name: "보호자",
};

// 데모 계정과 반려견 데이터를 재생성합니다.
// 기존 데모 계정이 있으면 반려견 데이터를 먼저 지워 화면 시연 상태가 매번 같은 출발점이 되게 합니다.
async function main() {
  const passwordHash = await hashPassword(demoAccount.password);
  const existing = await prisma.user.findUnique({ where: { email: demoAccount.email }, select: { id: true } });

  if (existing) {
    await prisma.dog.deleteMany({ where: { primaryOwnerId: existing.id } });
  }

  const user = await prisma.user.upsert({
    where: { email: demoAccount.email },
    create: {
      email: demoAccount.email,
      passwordHash,
      name: demoAccount.name,
    },
    update: {
      passwordHash,
      name: demoAccount.name,
      status: "active",
    },
  });

  // 시연용 반려견 프로필입니다.
  // 품종, 체중, 보험 상태는 비용 예측 카드가 의미 있는 설명을 만들도록 현실적인 값으로 둡니다.
  const dog = await prisma.dog.create({
    data: {
      primaryOwnerId: user.id,
      name: "초코",
      breed: "푸들",
      birthDate: new Date("2021-04-18"),
      sex: "female",
      neutered: true,
      currentWeightKg: 5.4,
      targetWeightKg: 5.1,
      activityLevel: "medium",
      insuranceStatus: "none",
      notes: "피부와 귀 상태를 주기적으로 확인합니다.",
    },
  });
  // 데모 사용자를 해당 반려견의 owner로 연결합니다.
  // 앱의 가족 협업 패널과 owner 권한 버튼이 정상적으로 보이기 위한 필수 관계입니다.
  await prisma.dogMembership.create({
    data: {
      dogId: dog.id,
      userId: user.id,
      role: "owner",
      status: "active",
      invitedBy: user.id,
      joinedAt: new Date(),
    },
  });

  // 건강 탭에서 바로 보일 장기 질환 예시입니다.
  // 비용 예측 엔진이 피부/알레르기 리스크를 설명할 수 있도록 두 가지 상태를 넣습니다.
  await prisma.dogCondition.createMany({
    data: [
      {
        dogId: dog.id,
        conditionType: "chronic",
        conditionName: "피부 민감",
        severity: "low",
        status: "monitoring",
        notes: "계절이 바뀔 때 가려움이 심해질 수 있습니다.",
      },
      {
        dogId: dog.id,
        conditionType: "allergy",
        conditionName: "닭고기 알레르기 의심",
        severity: "medium",
        status: "active",
      },
    ],
  });

  // 현재 복용 중인 약 예시입니다.
  // 방문 리포트와 건강 요약에서 복약 맥락이 보이도록 활성 복약으로 저장합니다.
  await prisma.dogMedication.create({
    data: {
      dogId: dog.id,
      medicationName: "귀 세정제",
      dosage: "적당량",
      frequencyText: "주 2회",
      startedOn: new Date("2026-04-01"),
      prescribedBy: "동네동물병원",
      isActive: true,
    },
  });

  const now = new Date();
  // 기본 예방/검진 일정을 생성해 오늘 탭이 비어 있지 않게 합니다.
  await generateDefaultCareSchedules(prisma, dog.id, now, user.id);

  // 최근 건강 로그 예시입니다.
  // 체중, 증상, 식욕 기록을 넣어 리포트의 최근 변화 요약이 채워지게 합니다.
  await prisma.healthLog.createMany({
    data: [
      {
        dogId: dog.id,
        logType: "weight",
        title: "아침 체중",
        recordedAt: new Date(now.getTime() - 3 * 24 * 60 * 60 * 1000),
        valueNumeric: 5.4,
        valueUnit: "kg",
        memo: "목표 체중보다 조금 높음",
        createdBy: user.id,
      },
      {
        dogId: dog.id,
        logType: "symptom",
        title: "귀 긁음",
        recordedAt: new Date(now.getTime() - 2 * 24 * 60 * 60 * 1000),
        valueNumeric: 3,
        valueUnit: "회",
        memo: "저녁에 오른쪽 귀를 자주 긁음",
        createdBy: user.id,
      },
      {
        dogId: dog.id,
        logType: "appetite",
        title: "식욕 정상",
        recordedAt: new Date(now.getTime() - 1 * 24 * 60 * 60 * 1000),
        memo: "사료를 평소와 비슷하게 먹음",
        createdBy: user.id,
      },
    ],
  });

  // 최근 병원 방문 기록입니다.
  // 진단, 처방, 후속 방문일이 있어 방문 리포트 질문과 요약 생성에 사용됩니다.
  const visit = await prisma.medicalVisit.create({
    data: {
      dogId: dog.id,
      hospitalName: "동네동물병원",
      veterinarianName: "김수의사",
      visitDate: new Date(now.getTime() - 4 * 24 * 60 * 60 * 1000),
      visitReason: "귀 가려움",
      symptoms: "오른쪽 귀를 자주 긁음",
      diagnosis: "외이염 경미",
      treatment: "귀 세정 및 경과 관찰",
      prescribedItems: "귀 세정제",
      followUpDate: new Date(now.getTime() + 7 * 24 * 60 * 60 * 1000),
      notes: "증상이 심해지면 재방문",
      createdBy: user.id,
    },
  });

  // 비용 예측의 개인화 기준이 될 최근 지출 기록입니다.
  // 병원비, 사료비, 미용비를 나눠 고정비와 의료비 분해 화면을 채웁니다.
  await prisma.expense.createMany({
    data: [
      {
        dogId: dog.id,
        medicalVisitId: visit.id,
        expenseCategory: "hospital",
        amount: 52000,
        expenseDate: new Date(now.getTime() - 4 * 24 * 60 * 60 * 1000),
        vendorName: "동네동물병원",
        memo: "진료 및 세정",
        createdBy: user.id,
      },
      {
        dogId: dog.id,
        expenseCategory: "food",
        amount: 38000,
        expenseDate: new Date(now.getTime() - 10 * 24 * 60 * 60 * 1000),
        vendorName: "펫푸드몰",
        memo: "저알러지 사료",
        createdBy: user.id,
      },
      {
        dogId: dog.id,
        expenseCategory: "grooming",
        amount: 45000,
        expenseDate: new Date(now.getTime() - 18 * 24 * 60 * 60 * 1000),
        vendorName: "동네미용실",
        memo: "위생 미용",
        createdBy: user.id,
      },
    ],
  });

  // 데모 화면에서 리포트와 비용 예측 카드가 즉시 보이도록 파생 데이터를 미리 생성합니다.
  await recalculateCostForecasts(prisma, dog.id);
  const report = await buildVisitReport(prisma, dog.id, user.id);

  console.log(
    JSON.stringify(
      {
        ok: true,
        account: {
          email: demoAccount.email,
          password: demoAccount.password,
        },
        dogId: Number(dog.id),
        dogName: dog.name,
        reportId: Number(report.id),
      },
      null,
      2,
    ),
  );
}

main()
  .catch((error) => {
    console.error(error);
    process.exitCode = 1;
  })
  .finally(async () => {
    await prisma.$disconnect();
  });
