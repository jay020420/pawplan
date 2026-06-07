import { Prisma } from "@prisma/client";
import type { Router } from "express";
import type { AuthedRequest } from "../../auth.js";
import type { AppRouteDeps } from "./shared.js";

// 반려묘 질환, 복약, 케어 일정 라우트입니다.
// 원본 appRoutes.ts의 라우트 본문과 주석을 보존하면서 기능 단위 등록 함수로 분리합니다.
export function registerCatCareRoutes(appRoutes: Router, deps: AppRouteDeps) {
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
  "/cats/:catId/conditions",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    const { role } = await catAccessContext(ownerId, catId);
    const conditions = await prisma.catCondition.findMany({
      where: { catId, ...sensitiveRecordWhere(role, ownerId), status: typeof req.query.status === "string" ? req.query.status : undefined },
      orderBy: [{ status: "asc" }, { updatedAt: "desc" }],
    });
    // 조건 목록의 createdBy를 화면용 사용자 요약으로 보강합니다.
    const users = await loadCatUserDirectory(catId, conditions.map((c) => c.createdBy));
    ok(res, conditions.map((c) => recordResponse(c, ownerId, role, users)));
  }),
);

appRoutes.post(
  "/cats/:catId/conditions",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatWriteAccess(ownerId, catId);
    const condition = await prisma.catCondition.create({
      data: {
        catId,
        conditionType: requireString(req.body.conditionType, "conditionType"),
        conditionName: requireString(req.body.conditionName, "conditionName"),
        severity: typeof req.body.severity === "string" ? req.body.severity : undefined,
        diagnosedOn: optionalDate(req.body.diagnosedOn),
        status: typeof req.body.status === "string" ? req.body.status : "active",
        notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
        isSensitive: normalizeSensitiveFlag(req.body),
        createdBy: ownerId,
      },
    });
    await recalculateCatCostForecasts(prisma, catId);
    ok(res, condition, 201);
  }),
);

appRoutes.patch(
  "/cat-conditions/:conditionId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const conditionId = parseId(req.params.conditionId, "conditionId");
    const existing = await requireCatConditionWriteAccess(ownerId, conditionId);
    const condition = await prisma.catCondition.update({
      where: { id: conditionId },
      data: {
        conditionType: typeof req.body.conditionType === "string" ? req.body.conditionType : undefined,
        conditionName: typeof req.body.conditionName === "string" ? req.body.conditionName : undefined,
        severity: typeof req.body.severity === "string" ? req.body.severity : undefined,
        diagnosedOn: patchOptionalDate(req.body, "diagnosedOn"),
        status: typeof req.body.status === "string" ? req.body.status : undefined,
        notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
        isSensitive: req.body.isSensitive === undefined ? undefined : normalizeSensitiveFlag(req.body),
      },
    });
    await recalculateCatCostForecasts(prisma, existing.catId);
    ok(res, condition);
  }),
);

appRoutes.delete(
  "/cat-conditions/:conditionId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const conditionId = parseId(req.params.conditionId, "conditionId");
    const existing = await requireCatConditionWriteAccess(ownerId, conditionId);
    await prisma.catCondition.delete({ where: { id: conditionId } });
    await recalculateCatCostForecasts(prisma, existing.catId);
    ok(res, { deleted: true });
  }),
);

appRoutes.get(
  "/cats/:catId/medications",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    const { role } = await catAccessContext(ownerId, catId);
    const onlyActive = req.query.active === "true";
    const medications = await prisma.catMedication.findMany({
      where: { catId, ...sensitiveRecordWhere(role, ownerId), isActive: onlyActive ? true : undefined },
      orderBy: [{ isActive: "desc" }, { updatedAt: "desc" }],
    });
    // 복약 목록의 createdBy를 화면용 사용자 요약으로 보강합니다.
    const users = await loadCatUserDirectory(catId, medications.map((m) => m.createdBy));
    ok(res, medications.map((m) => recordResponse(m, ownerId, role, users)));
  }),
);

appRoutes.post(
  "/cats/:catId/medications",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatWriteAccess(ownerId, catId);
    const medication = await prisma.catMedication.create({
      data: {
        catId,
        medicationName: requireString(req.body.medicationName, "medicationName"),
        dosage: typeof req.body.dosage === "string" ? req.body.dosage : undefined,
        frequencyText: typeof req.body.frequencyText === "string" ? req.body.frequencyText : undefined,
        startedOn: patchOptionalDate(req.body, "startedOn"),
        endedOn: patchOptionalDate(req.body, "endedOn"),
        prescribedBy: typeof req.body.prescribedBy === "string" ? req.body.prescribedBy : undefined,
        isActive: req.body.isActive !== false,
        notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
        isSensitive: normalizeSensitiveFlag(req.body),
        createdBy: ownerId,
      },
    });
    await recalculateCatCostForecasts(prisma, catId);
    ok(res, medication, 201);
  }),
);

appRoutes.patch(
  "/cat-medications/:medicationId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const medicationId = parseId(req.params.medicationId, "medicationId");
    const existing = await requireCatMedicationWriteAccess(ownerId, medicationId);
    const medication = await prisma.catMedication.update({
      where: { id: medicationId },
      data: {
        medicationName: typeof req.body.medicationName === "string" ? req.body.medicationName : undefined,
        dosage: typeof req.body.dosage === "string" ? req.body.dosage : undefined,
        frequencyText: typeof req.body.frequencyText === "string" ? req.body.frequencyText : undefined,
        startedOn: optionalDate(req.body.startedOn),
        endedOn: optionalDate(req.body.endedOn),
        prescribedBy: typeof req.body.prescribedBy === "string" ? req.body.prescribedBy : undefined,
        isActive: typeof req.body.isActive === "boolean" ? req.body.isActive : undefined,
        notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
        isSensitive: req.body.isSensitive === undefined ? undefined : normalizeSensitiveFlag(req.body),
      },
    });
    await recalculateCatCostForecasts(prisma, existing.catId);
    ok(res, medication);
  }),
);

appRoutes.delete(
  "/cat-medications/:medicationId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const medicationId = parseId(req.params.medicationId, "medicationId");
    const existing = await requireCatMedicationWriteAccess(ownerId, medicationId);
    await prisma.catMedication.delete({ where: { id: medicationId } });
    await recalculateCatCostForecasts(prisma, existing.catId);
    ok(res, { deleted: true });
  }),
);

appRoutes.post(
  "/cats/:catId/care-schedules/generate",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatWriteAccess(ownerId, catId);
    const generatedCount = await generateDefaultCatCareSchedules(
      prisma,
      catId,
      optionalDate(req.body.baseDate) ?? new Date(),
      ownerId,
    );
    ok(res, { generatedCount }, 201);
  }),
);

appRoutes.get(
  "/cats/:catId/care-schedules",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    const { role } = await catAccessContext(ownerId, catId);
    const schedules = await prisma.catCareSchedule.findMany({
      where: {
        catId,
        status: typeof req.query.status === "string" ? req.query.status : undefined,
        dueDate: {
          gte: typeof req.query.from === "string" ? new Date(req.query.from) : undefined,
          lte: typeof req.query.to === "string" ? new Date(req.query.to) : undefined,
        },
      },
      orderBy: { dueDate: "asc" },
    });
    // 일정 목록은 작성자와 담당자를 모두 보여야 하므로 두 userId를 함께 디렉터리에 넣습니다.
    const users = await loadCatUserDirectory(catId, schedules.flatMap((s) => [s.createdBy, s.assignedTo]));
    ok(res, schedules.map((s) => careScheduleResponse(s as Parameters<typeof careScheduleResponse>[0], ownerId, role, users)));
  }),
);

appRoutes.post(
  "/cats/:catId/care-schedules",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatWriteAccess(ownerId, catId);
    const { role } = await catAccessContext(ownerId, catId);
    const assignedTo = await parseAssignableUserIdForCat(req.body.assignedToUserId ?? req.body.assignedTo, catId);
    const schedule = await prisma.catCareSchedule.create({
      data: {
        catId,
        scheduleType: requireString(req.body.scheduleType, "scheduleType"),
        title: requireString(req.body.title, "title"),
        description: typeof req.body.description === "string" ? req.body.description : undefined,
        dueDate: optionalDate(req.body.dueDate) ?? new Date(),
        repeatCycleDays: typeof req.body.repeatCycleDays === "number" ? req.body.repeatCycleDays : undefined,
        priority: typeof req.body.priority === "string" ? req.body.priority : "medium",
        sourceType: typeof req.body.sourceType === "string" ? req.body.sourceType : "manual",
        createdBy: ownerId,
        assignedTo: assignedTo === undefined ? ownerId : assignedTo,
      },
    });
    const users = await loadCatUserDirectory(catId, [schedule.createdBy, schedule.assignedTo]);
    ok(res, careScheduleResponse(schedule as Parameters<typeof careScheduleResponse>[0], ownerId, role, users), 201);
  }),
);

appRoutes.get(
  "/cat-care-schedules/:scheduleId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const scheduleId = parseId(req.params.scheduleId, "scheduleId");
    const schedule = await requireCatScheduleAccess(ownerId, scheduleId);
    const { role } = await catAccessContext(ownerId, schedule.catId);
    const users = await loadCatUserDirectory(schedule.catId, [schedule.createdBy, schedule.assignedTo]);
    ok(res, careScheduleResponse(schedule as Parameters<typeof careScheduleResponse>[0], ownerId, role, users));
  }),
);

appRoutes.patch(
  "/cat-care-schedules/:scheduleId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const scheduleId = parseId(req.params.scheduleId, "scheduleId");
    const existing = await requireCatScheduleWriteAccess(ownerId, scheduleId);
    const { role } = await catAccessContext(ownerId, existing.catId);
    const assignedTo = await parseAssignableUserIdForCat(req.body.assignedToUserId ?? req.body.assignedTo, existing.catId);
    const schedule = await prisma.catCareSchedule.update({
      where: { id: scheduleId },
      data: {
        title: typeof req.body.title === "string" ? req.body.title : undefined,
        description: typeof req.body.description === "string" ? req.body.description : undefined,
        dueDate: optionalDate(req.body.dueDate),
        scheduleType: typeof req.body.scheduleType === "string" ? req.body.scheduleType : undefined,
        repeatCycleDays: req.body.repeatCycleDays === null ? null : typeof req.body.repeatCycleDays === "number" ? req.body.repeatCycleDays : undefined,
        priority: typeof req.body.priority === "string" ? req.body.priority : undefined,
        reminderEnabled: typeof req.body.reminderEnabled === "boolean" ? req.body.reminderEnabled : undefined,
        assignedTo,
      },
    });
    const users = await loadCatUserDirectory(existing.catId, [schedule.createdBy, schedule.assignedTo]);
    ok(res, careScheduleResponse(schedule as Parameters<typeof careScheduleResponse>[0], ownerId, role, users));
  }),
);

appRoutes.delete(
  "/cat-care-schedules/:scheduleId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const scheduleId = parseId(req.params.scheduleId, "scheduleId");
    // 반려묘 일정은 아직 dog 전용 감사 로그 모델과 분리되어 있어, 현재는 권한 확인 후 삭제 결과만 반환합니다.
    await requireCatScheduleWriteAccess(ownerId, scheduleId);
    await prisma.catCareSchedule.delete({ where: { id: scheduleId } });
    ok(res, { deleted: true });
  }),
);

appRoutes.post(
  "/cat-care-schedules/:scheduleId/complete",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const scheduleId = parseId(req.params.scheduleId, "scheduleId");
    const existing = await requireCatScheduleWriteAccess(ownerId, scheduleId);
    const { role } = await catAccessContext(ownerId, existing.catId);
    if (existing.status !== "pending") {
      const users = await loadCatUserDirectory(existing.catId, [existing.createdBy, existing.assignedTo]);
      ok(res, careScheduleResponse(existing as Parameters<typeof careScheduleResponse>[0], ownerId, role, users));
      return;
    }
    const completedAt = optionalDate(req.body.completedAt) ?? new Date();
    const schedule = await prisma.catCareSchedule.update({ where: { id: scheduleId }, data: { status: "completed", completedAt } });
    await createNextRecurringCatSchedule(existing, ownerId);
    const users = await loadCatUserDirectory(existing.catId, [schedule.createdBy, schedule.assignedTo]);
    ok(res, careScheduleResponse(schedule as Parameters<typeof careScheduleResponse>[0], ownerId, role, users));
  }),
);

appRoutes.post(
  "/cat-care-schedules/:scheduleId/skip",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const scheduleId = parseId(req.params.scheduleId, "scheduleId");
    const existing = await requireCatScheduleWriteAccess(ownerId, scheduleId);
    const { role } = await catAccessContext(ownerId, existing.catId);
    if (existing.status !== "pending") {
      const users = await loadCatUserDirectory(existing.catId, [existing.createdBy, existing.assignedTo]);
      ok(res, careScheduleResponse(existing as Parameters<typeof careScheduleResponse>[0], ownerId, role, users));
      return;
    }
    const schedule = await prisma.catCareSchedule.update({ where: { id: scheduleId }, data: { status: "skipped" } });
    await createNextRecurringCatSchedule(existing, ownerId);
    const users = await loadCatUserDirectory(existing.catId, [schedule.createdBy, schedule.assignedTo]);
    ok(res, careScheduleResponse(schedule as Parameters<typeof careScheduleResponse>[0], ownerId, role, users));
  }),
);

}
