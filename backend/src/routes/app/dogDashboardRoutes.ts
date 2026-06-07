import { Prisma } from "@prisma/client";
import type { Router } from "express";
import type { AuthedRequest } from "../../auth.js";
import type { AppRouteDeps } from "./shared.js";

// 반려견 대시보드 라우트입니다.
// 원본 appRoutes.ts의 라우트 본문과 주석을 보존하면서 기능 단위 등록 함수로 분리합니다.
export function registerDogDashboardRoutes(appRoutes: Router, deps: AppRouteDeps) {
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
  "/dogs/:dogId/dashboard",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    const { dog, role } = await dogAccessContext(ownerId, dogId);
    const recordVisibility = sensitiveRecordWhere(role, ownerId);
    const canEditRecords = role === "owner" || role === "editor";
    const today = new Date();
    const monthStart = new Date(today.getFullYear(), today.getMonth(), 1);
    const monthEnd = new Date(today.getFullYear(), today.getMonth() + 1, 0);
    const [
      todaySchedules,
      recentHealthLogs,
      expenses,
      forecasts,
      members,
      rawActivity,
      hiddenConditions,
      hiddenMedications,
      hiddenHealthLogs,
      hiddenMedicalVisits,
      hiddenExpenses,
    ] =
      await Promise.all([
        prisma.careSchedule.findMany({
          where: {
            dogId,
            status: "pending",
            dueDate: {
              gte: addDays(new Date(today.toISOString().slice(0, 10)), -30),
              lte: monthEnd,
            },
          },
          orderBy: { dueDate: "asc" },
          take: 5,
        }),
        prisma.healthLog.findMany({
          where: { dogId, ...recordVisibility },
          orderBy: { recordedAt: "desc" },
          take: 5,
        }),
        prisma.expense.findMany({
          where: {
            dogId,
            ...recordVisibility,
            expenseDate: { gte: monthStart, lte: monthEnd },
          },
        }),
        latestForecasts(prisma, dogId),
        prisma.dogMembership.findMany({
          where: { dogId, status: "active" },
          orderBy: [{ role: "asc" }, { createdAt: "asc" }],
          include: { user: { select: userSummarySelect } },
        }),
        prisma.recordAuditEvent.findMany({
          where: { dogId },
          orderBy: { createdAt: "desc" },
          take: 20,
          include: { actor: { select: userSummarySelect } },
        }),
        canEditRecords
          ? Promise.resolve(0)
          : prisma.dogCondition.count({
              where: {
                dogId,
                isSensitive: true,
                NOT: { createdBy: ownerId },
              },
            }),
        canEditRecords
          ? Promise.resolve(0)
          : prisma.dogMedication.count({
              where: {
                dogId,
                isSensitive: true,
                NOT: { createdBy: ownerId },
              },
            }),
        canEditRecords
          ? Promise.resolve(0)
          : prisma.healthLog.count({
              where: {
                dogId,
                isSensitive: true,
                NOT: { createdBy: ownerId },
              },
            }),
        canEditRecords
          ? Promise.resolve(0)
          : prisma.medicalVisit.count({
              where: {
                dogId,
                isSensitive: true,
                NOT: { createdBy: ownerId },
              },
            }),
        canEditRecords
          ? Promise.resolve(0)
          : prisma.expense.count({
              where: {
                dogId,
                isSensitive: true,
                NOT: { createdBy: ownerId },
              },
            }),
      ]);
    const userDirectory = buildUserDirectory(
      members.map((membership) => membership.user),
    );
    const recentActivity = rawActivity
      .filter((event) => auditEventVisible(event, ownerId, role))
      .slice(0, 8)
      .map((event) => auditEventResponse(event, ownerId));

    const byCategory = Object.values(
      expenses.reduce<Record<string, { category: string; amount: number }>>(
        (acc, expense) => {
          acc[expense.expenseCategory] ??= {
            category: expense.expenseCategory,
            amount: 0,
          };
          acc[expense.expenseCategory].amount += Number(expense.amount);
          return acc;
        },
        {},
      ),
    );
    ok(res, {
      dog: {
        id: dog.id,
        name: dog.name,
        breed: dog.breed,
        birthDate: dog.birthDate,
        sex: dog.sex,
        neutered: dog.neutered,
        currentWeightKg: dog.currentWeightKg,
        targetWeightKg: dog.targetWeightKg,
        activityLevel: dog.activityLevel,
        insuranceStatus: dog.insuranceStatus,
        notes: dog.notes,
      },
      todaySchedules: todaySchedules.map((schedule) =>
        careScheduleResponse(schedule, ownerId, role, userDirectory),
      ),
      recentHealthLogs: recentHealthLogs.map((log) =>
        recordResponse(log, ownerId, role, userDirectory),
      ),
      monthlyExpenseSummary: {
        totalAmount: byCategory.reduce((sum, item) => sum + item.amount, 0),
        byCategory,
      },
      latestForecast: forecasts.basic
        ? {
            monthlyEstimate: forecasts.basic.monthlyEstimate,
            yearlyEstimate: forecasts.basic.yearlyEstimate,
          }
        : null,
      access: {
        userId: ownerId,
        role,
        canManage: role === "owner",
        canEditRecords,
        canViewSensitive: canEditRecords,
      },
      collaboration: {
        members: members.map((membership) => ({
          id: membership.id,
          dogId: membership.dogId,
          userId: membership.userId,
          role: membership.role,
          status: membership.status,
          joinedAt: membership.joinedAt,
          user: membership.user,
        })),
        hiddenSensitiveCounts: {
          conditions: hiddenConditions,
          medications: hiddenMedications,
          healthLogs: hiddenHealthLogs,
          medicalVisits: hiddenMedicalVisits,
          expenses: hiddenExpenses,
          total:
            hiddenConditions +
            hiddenMedications +
            hiddenHealthLogs +
            hiddenMedicalVisits +
            hiddenExpenses,
        },
        recentActivity,
      },
    });
  }),
);

}
