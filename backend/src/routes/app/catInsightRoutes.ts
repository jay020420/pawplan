import { Prisma } from "@prisma/client";
import type { Router } from "express";
import type { AuthedRequest } from "../../auth.js";
import type { AppRouteDeps } from "./shared.js";

// 반려묘 비용 예측과 병원 방문 리포트 라우트입니다.
// 원본 appRoutes.ts의 라우트 본문과 주석을 보존하면서 기능 단위 등록 함수로 분리합니다.
export function registerCatInsightRoutes(appRoutes: Router, deps: AppRouteDeps) {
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
  "/cats/:catId/cost-forecasts/latest",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatAccess(ownerId, catId);
    const forecasts = await latestCatForecasts(prisma, catId);
    ok(res, {
      basic: forecastResponse(forecasts.basic as any), // eslint-disable-line @typescript-eslint/no-explicit-any
      caution: forecastResponse(forecasts.caution as any), // eslint-disable-line @typescript-eslint/no-explicit-any
      highRisk: forecastResponse(forecasts.highRisk as any), // eslint-disable-line @typescript-eslint/no-explicit-any
      generatedAt: forecasts.generatedAt,
    });
  }),
);

appRoutes.post(
  "/cats/:catId/cost-forecasts/recalculate",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatWriteAccess(ownerId, catId);
    const generatedCount = await recalculateCatCostForecasts(prisma, catId);
    ok(res, { generatedCount }, 201);
  }),
);

appRoutes.get(
  "/cats/:catId/cost-forecasts/history",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatAccess(ownerId, catId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const [items, total] = await Promise.all([
      prisma.catCostForecast.findMany({ where: { catId }, orderBy: { generatedAt: "desc" }, skip, take: pageSize }),
      prisma.catCostForecast.count({ where: { catId } }),
    ]);
    ok(res, { items, page, pageSize, total });
  }),
);

appRoutes.post(
  "/cats/:catId/visit-reports",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatWriteAccess(ownerId, catId);
    const report = await buildCatVisitReport(prisma, catId, ownerId);
    ok(res, { id: report.id, title: report.title }, 201);
  }),
);

appRoutes.get(
  "/cats/:catId/visit-reports/latest",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatAccess(ownerId, catId);
    const report = await prisma.catVisitReport.findFirst({ where: { catId }, orderBy: { generatedAt: "desc" } });
    ok(res, catVisitReportResponse(report));
  }),
);

appRoutes.get(
  "/cats/:catId/visit-reports",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatAccess(ownerId, catId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const [items, total] = await Promise.all([
      prisma.catVisitReport.findMany({ where: { catId }, orderBy: { generatedAt: "desc" }, skip, take: pageSize }),
      prisma.catVisitReport.count({ where: { catId } }),
    ]);
    ok(res, { items: items.map(catVisitReportResponse), page, pageSize, total });
  }),
);

appRoutes.get(
  "/cat-visit-reports/:reportId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const reportId = parseId(req.params.reportId, "reportId");
    const report = await prisma.catVisitReport.findUnique({ where: { id: reportId } });
    if (!report) throw new HttpError(404, "NOT_FOUND", "visit report not found");
    await requireCatAccess(ownerId, report.catId);
    ok(res, catVisitReportResponse(report));
  }),
);

}
