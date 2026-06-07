import { Prisma } from "@prisma/client";
import type { Router } from "express";
import type { AuthedRequest } from "../../auth.js";
import type { AppRouteDeps } from "./shared.js";

// 반려묘 대시보드 라우트입니다.
// 원본 appRoutes.ts의 라우트 본문과 주석을 보존하면서 기능 단위 등록 함수로 분리합니다.
export function registerCatDashboardRoutes(appRoutes: Router, deps: AppRouteDeps) {
  const {
    asyncHandler,
    HttpError,
    ok,
    optionalDate,
    optionalNumber,
    parseId,
    requireString,
    prisma,
    decorateCareSchedule,
    generateDefaultCareSchedules,
    generateDefaultCatCareSchedules,
    assignmentMeta,
    buildUserDirectory,
    canViewSensitiveRecord,
    collaborationMeta,
    normalizeSensitiveFlag,
    sensitiveRecordWhere,
    userSummarySelect,
    writeAuditEvent,
    latestForecasts,
    latestCatForecasts,
    recalculateCostForecasts,
    recalculateCatCostForecasts,
    buildVisitReport,
    buildCatVisitReport,
    visitReportNotice,
    attachmentUpload,
    catAttachmentUpload,
    attachmentFileTypes,
    fs,
    path,
    userId,
    requireDogAccess,
    requireDogOwnerAccess,
    requireDogWriteAccess,
    dogAccessRole,
    dogAccessContext,
    loadDogUserDirectory,
    parseAssignableUserId,
    normalizeMembershipRole,
    requireMembershipOwnerAccess,
    requireScheduleAccess,
    requireScheduleWriteAccess,
    requireConditionAccess,
    requireConditionWriteAccess,
    requireMedicationAccess,
    requireMedicationWriteAccess,
    patchOptionalDate,
    addDays,
    normalizeAttachmentType,
    resolveUploadPath,
    deleteAttachmentFile,
    createNextRecurringSchedule,
    requireHealthLogAccess,
    requireHealthLogWriteAccess,
    requireMedicalVisitAccess,
    requireMedicalVisitWriteAccess,
    requireAttachmentAccess,
    requireAttachmentWriteAccess,
    requireExpenseAccess,
    requireExpenseWriteAccess,
    parsePaging,
    timelineType,
    jsonRecord,
    visitReportResponse,
    recordResponse,
    auditEventVisible,
    auditEventResponse,
    careScheduleResponse,
    forecastResponse,
    requireCatAccess,
    requireCatOwnerAccess,
    requireCatWriteAccess,
    catAccessRole,
    catAccessContext,
    loadCatUserDirectory,
    parseAssignableUserIdForCat,
    requireCatMembershipOwnerAccess,
    requireCatScheduleAccess,
    requireCatScheduleWriteAccess,
    requireCatConditionWriteAccess,
    requireCatMedicationWriteAccess,
    requireCatHealthLogAccess,
    requireCatHealthLogWriteAccess,
    requireCatMedicalVisitAccess,
    requireCatMedicalVisitWriteAccess,
    requireCatAttachmentAccess,
    requireCatAttachmentWriteAccess,
    requireCatExpenseAccess,
    requireCatExpenseWriteAccess,
    createNextRecurringCatSchedule,
    catVisitReportResponse,
  } = deps;

appRoutes.get(
  "/cats/:catId/dashboard",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    const { cat, role } = await catAccessContext(ownerId, catId);
    const recordVisibility = sensitiveRecordWhere(role, ownerId);
    const canEditRecords = role === "owner" || role === "editor";
    const today = new Date();
    const monthStart = new Date(today.getFullYear(), today.getMonth(), 1);
    const monthEnd = new Date(today.getFullYear(), today.getMonth() + 1, 0);

    const [todaySchedules, recentHealthLogs, expenses, forecasts, members, hiddenConditions, hiddenMedications, hiddenHealthLogs, hiddenMedicalVisits, hiddenExpenses] =
      await Promise.all([
        prisma.catCareSchedule.findMany({
          where: { catId, status: "pending", dueDate: { gte: addDays(new Date(today.toISOString().slice(0, 10)), -30), lte: monthEnd } },
          orderBy: { dueDate: "asc" },
          take: 5,
        }),
        prisma.catHealthLog.findMany({ where: { catId, ...recordVisibility }, orderBy: { recordedAt: "desc" }, take: 5 }),
        prisma.catExpense.findMany({ where: { catId, ...recordVisibility, expenseDate: { gte: monthStart, lte: monthEnd } } }),
        latestCatForecasts(prisma, catId),
        prisma.catMembership.findMany({ where: { catId, status: "active" }, orderBy: [{ role: "asc" }, { createdAt: "asc" }], include: { user: { select: userSummarySelect } } }),
        canEditRecords ? Promise.resolve(0) : prisma.catCondition.count({ where: { catId, isSensitive: true, NOT: { createdBy: ownerId } } }),
        canEditRecords ? Promise.resolve(0) : prisma.catMedication.count({ where: { catId, isSensitive: true, NOT: { createdBy: ownerId } } }),
        canEditRecords ? Promise.resolve(0) : prisma.catHealthLog.count({ where: { catId, isSensitive: true, NOT: { createdBy: ownerId } } }),
        canEditRecords ? Promise.resolve(0) : prisma.catMedicalVisit.count({ where: { catId, isSensitive: true, NOT: { createdBy: ownerId } } }),
        canEditRecords ? Promise.resolve(0) : prisma.catExpense.count({ where: { catId, isSensitive: true, NOT: { createdBy: ownerId } } }),
      ]);

    // 대시보드 카드에서 멤버 역할과 작성자 이름을 한 번에 표시하기 위한 사용자 디렉터리입니다.
    const userDirectory = buildUserDirectory(members.map((m) => m.user));
    const byCategory = Object.values(
      expenses.reduce<Record<string, { category: string; amount: number }>>((acc, e) => {
        acc[e.expenseCategory] ??= { category: e.expenseCategory, amount: 0 };
        acc[e.expenseCategory].amount += Number(e.amount);
        return acc;
      }, {}),
    );

    ok(res, {
      cat: { id: cat.id, name: cat.name, breed: cat.breed, birthDate: cat.birthDate, sex: cat.sex, neutered: cat.neutered, currentWeightKg: cat.currentWeightKg, targetWeightKg: cat.targetWeightKg, activityLevel: cat.activityLevel, insuranceStatus: cat.insuranceStatus, notes: cat.notes },
      todaySchedules: todaySchedules.map((s) => careScheduleResponse(s as Parameters<typeof careScheduleResponse>[0], ownerId, role, userDirectory)),
      recentHealthLogs: recentHealthLogs.map((log) => recordResponse(log, ownerId, role, userDirectory)),
      monthlyExpenseSummary: { totalAmount: byCategory.reduce((sum, item) => sum + item.amount, 0), byCategory },
      latestForecast: forecasts.basic ? { monthlyEstimate: forecasts.basic.monthlyEstimate, yearlyEstimate: forecasts.basic.yearlyEstimate } : null,
      access: { userId: ownerId, role, canManage: role === "owner", canEditRecords, canViewSensitive: canEditRecords },
      collaboration: {
        members: members.map((m) => ({ id: m.id, catId: m.catId, userId: m.userId, role: m.role, status: m.status, joinedAt: m.joinedAt, user: m.user })),
        hiddenSensitiveCounts: { conditions: hiddenConditions, medications: hiddenMedications, healthLogs: hiddenHealthLogs, medicalVisits: hiddenMedicalVisits, expenses: hiddenExpenses, total: hiddenConditions + hiddenMedications + hiddenHealthLogs + hiddenMedicalVisits + hiddenExpenses },
      },
    });
  }),
);

}
