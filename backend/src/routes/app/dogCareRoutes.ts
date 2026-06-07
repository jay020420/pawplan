import { Prisma } from "@prisma/client";
import type { Router } from "express";
import type { AuthedRequest } from "../../auth.js";
import type { AppRouteDeps } from "./shared.js";

// 반려견 질환, 복약, 케어 일정 라우트입니다.
// 원본 appRoutes.ts의 라우트 본문과 주석을 보존하면서 기능 단위 등록 함수로 분리합니다.
export function registerDogCareRoutes(appRoutes: Router, deps: AppRouteDeps) {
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
  "/dogs/:dogId/conditions",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    const { role } = await dogAccessContext(ownerId, dogId);
    const conditions = await prisma.dogCondition.findMany({
      where: {
        dogId,
        ...sensitiveRecordWhere(role, ownerId),
        status:
          typeof req.query.status === "string" ? req.query.status : undefined,
      },
      orderBy: [{ status: "asc" }, { updatedAt: "desc" }],
    });
    const users = await loadDogUserDirectory(
      dogId,
      conditions.map((condition) => condition.createdBy),
    );
    ok(
      res,
      conditions.map((condition) =>
        recordResponse(condition, ownerId, role, users),
      ),
    );
  }),
);

appRoutes.post(
  "/dogs/:dogId/conditions",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogWriteAccess(ownerId, dogId);
    const condition = await prisma.dogCondition.create({
      data: {
        dogId,
        conditionType: requireString(req.body.conditionType, "conditionType"),
        conditionName: requireString(req.body.conditionName, "conditionName"),
        severity:
          typeof req.body.severity === "string" ? req.body.severity : undefined,
        diagnosedOn: optionalDate(req.body.diagnosedOn),
        status:
          typeof req.body.status === "string" ? req.body.status : "active",
        notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
        isSensitive: normalizeSensitiveFlag(req.body),
        createdBy: ownerId,
      },
    });
    await recalculateCostForecasts(prisma, dogId);
    await writeAuditEvent(prisma, {
      dogId,
      actorId: ownerId,
      entityType: "condition",
      entityId: condition.id,
      action: "create",
      summary: condition.conditionName,
      metadata: { isSensitive: condition.isSensitive },
    });
    ok(res, condition, 201);
  }),
);

appRoutes.patch(
  "/conditions/:conditionId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const conditionId = parseId(req.params.conditionId, "conditionId");
    const existing = await requireConditionWriteAccess(ownerId, conditionId);
    const condition = await prisma.dogCondition.update({
      where: { id: conditionId },
      data: {
        conditionType:
          typeof req.body.conditionType === "string"
            ? req.body.conditionType
            : undefined,
        conditionName:
          typeof req.body.conditionName === "string"
            ? req.body.conditionName
            : undefined,
        severity:
          typeof req.body.severity === "string" ? req.body.severity : undefined,
        diagnosedOn: patchOptionalDate(req.body, "diagnosedOn"),
        status:
          typeof req.body.status === "string" ? req.body.status : undefined,
        notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
        isSensitive:
          req.body.isSensitive === undefined
            ? undefined
            : normalizeSensitiveFlag(req.body),
      },
    });
    await recalculateCostForecasts(prisma, existing.dogId);
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "condition",
      entityId: condition.id,
      action: "update",
      summary: condition.conditionName,
      metadata: { isSensitive: condition.isSensitive },
    });
    ok(res, condition);
  }),
);

appRoutes.delete(
  "/conditions/:conditionId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const conditionId = parseId(req.params.conditionId, "conditionId");
    const existing = await requireConditionWriteAccess(ownerId, conditionId);
    await prisma.dogCondition.delete({ where: { id: conditionId } });
    await recalculateCostForecasts(prisma, existing.dogId);
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "condition",
      entityId: conditionId,
      action: "delete",
      summary: existing.conditionName,
      metadata: { isSensitive: existing.isSensitive },
    });
    ok(res, { deleted: true });
  }),
);

appRoutes.get(
  "/dogs/:dogId/medications",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    const { role } = await dogAccessContext(ownerId, dogId);
    const onlyActive = req.query.active === "true";
    const medications = await prisma.dogMedication.findMany({
      where: {
        dogId,
        ...sensitiveRecordWhere(role, ownerId),
        isActive: onlyActive ? true : undefined,
      },
      orderBy: [{ isActive: "desc" }, { updatedAt: "desc" }],
    });
    const users = await loadDogUserDirectory(
      dogId,
      medications.map((medication) => medication.createdBy),
    );
    ok(
      res,
      medications.map((medication) =>
        recordResponse(medication, ownerId, role, users),
      ),
    );
  }),
);

appRoutes.post(
  "/dogs/:dogId/medications",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogWriteAccess(ownerId, dogId);
    const medication = await prisma.dogMedication.create({
      data: {
        dogId,
        medicationName: requireString(
          req.body.medicationName,
          "medicationName",
        ),
        dosage:
          typeof req.body.dosage === "string" ? req.body.dosage : undefined,
        frequencyText:
          typeof req.body.frequencyText === "string"
            ? req.body.frequencyText
            : undefined,
        startedOn: patchOptionalDate(req.body, "startedOn"),
        endedOn: patchOptionalDate(req.body, "endedOn"),
        prescribedBy:
          typeof req.body.prescribedBy === "string"
            ? req.body.prescribedBy
            : undefined,
        isActive: req.body.isActive !== false,
        notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
        isSensitive: normalizeSensitiveFlag(req.body),
        createdBy: ownerId,
      },
    });
    await recalculateCostForecasts(prisma, dogId);
    await writeAuditEvent(prisma, {
      dogId,
      actorId: ownerId,
      entityType: "medication",
      entityId: medication.id,
      action: "create",
      summary: medication.medicationName,
      metadata: { isSensitive: medication.isSensitive },
    });
    ok(res, medication, 201);
  }),
);

appRoutes.patch(
  "/medications/:medicationId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const medicationId = parseId(req.params.medicationId, "medicationId");
    const existing = await requireMedicationWriteAccess(ownerId, medicationId);
    const medication = await prisma.dogMedication.update({
      where: { id: medicationId },
      data: {
        medicationName:
          typeof req.body.medicationName === "string"
            ? req.body.medicationName
            : undefined,
        dosage:
          typeof req.body.dosage === "string" ? req.body.dosage : undefined,
        frequencyText:
          typeof req.body.frequencyText === "string"
            ? req.body.frequencyText
            : undefined,
        startedOn: optionalDate(req.body.startedOn),
        endedOn: optionalDate(req.body.endedOn),
        prescribedBy:
          typeof req.body.prescribedBy === "string"
            ? req.body.prescribedBy
            : undefined,
        isActive:
          typeof req.body.isActive === "boolean"
            ? req.body.isActive
            : undefined,
        notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
        isSensitive:
          req.body.isSensitive === undefined
            ? undefined
            : normalizeSensitiveFlag(req.body),
      },
    });
    await recalculateCostForecasts(prisma, existing.dogId);
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "medication",
      entityId: medication.id,
      action: "update",
      summary: medication.medicationName,
      metadata: { isSensitive: medication.isSensitive },
    });
    ok(res, medication);
  }),
);

appRoutes.delete(
  "/medications/:medicationId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const medicationId = parseId(req.params.medicationId, "medicationId");
    const existing = await requireMedicationWriteAccess(ownerId, medicationId);
    await prisma.dogMedication.delete({ where: { id: medicationId } });
    await recalculateCostForecasts(prisma, existing.dogId);
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "medication",
      entityId: medicationId,
      action: "delete",
      summary: existing.medicationName,
      metadata: { isSensitive: existing.isSensitive },
    });
    ok(res, { deleted: true });
  }),
);

appRoutes.post(
  "/dogs/:dogId/care-schedules/generate",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogWriteAccess(ownerId, dogId);
    const generatedCount = await generateDefaultCareSchedules(
      prisma,
      dogId,
      optionalDate(req.body.baseDate) ?? new Date(),
      ownerId,
    );
    ok(res, { generatedCount }, 201);
  }),
);

appRoutes.get(
  "/dogs/:dogId/care-schedules",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    const { role } = await dogAccessContext(ownerId, dogId);
    const schedules = await prisma.careSchedule.findMany({
      where: {
        dogId,
        status:
          typeof req.query.status === "string" ? req.query.status : undefined,
        dueDate: {
          gte:
            typeof req.query.from === "string"
              ? new Date(req.query.from)
              : undefined,
          lte:
            typeof req.query.to === "string"
              ? new Date(req.query.to)
              : undefined,
        },
      },
      orderBy: { dueDate: "asc" },
    });
    const users = await loadDogUserDirectory(
      dogId,
      schedules.flatMap((schedule) => [schedule.createdBy, schedule.assignedTo]),
    );
    ok(
      res,
      schedules.map((schedule) =>
        careScheduleResponse(schedule, ownerId, role, users),
      ),
    );
  }),
);

appRoutes.post(
  "/dogs/:dogId/care-schedules",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogWriteAccess(ownerId, dogId);
    const { role } = await dogAccessContext(ownerId, dogId);
    const assignedTo = await parseAssignableUserId(
      req.body.assignedToUserId ?? req.body.assignedTo,
      dogId,
    );
    const schedule = await prisma.careSchedule.create({
      data: {
        dogId,
        scheduleType: requireString(req.body.scheduleType, "scheduleType"),
        title: requireString(req.body.title, "title"),
        description:
          typeof req.body.description === "string"
            ? req.body.description
            : undefined,
        dueDate: optionalDate(req.body.dueDate) ?? new Date(),
        repeatCycleDays:
          typeof req.body.repeatCycleDays === "number"
            ? req.body.repeatCycleDays
            : undefined,
        priority:
          typeof req.body.priority === "string" ? req.body.priority : "medium",
        sourceType:
          typeof req.body.sourceType === "string"
            ? req.body.sourceType
            : "manual",
        createdBy: ownerId,
        assignedTo: assignedTo === undefined ? ownerId : assignedTo,
      },
    });
    await writeAuditEvent(prisma, {
      dogId,
      actorId: ownerId,
      entityType: "care_schedule",
      entityId: schedule.id,
      action: "create",
      summary: schedule.title,
      metadata: {
        scheduleType: schedule.scheduleType,
        assignedTo: schedule.assignedTo?.toString() ?? null,
      },
    });
    const users = await loadDogUserDirectory(dogId, [
      schedule.createdBy,
      schedule.assignedTo,
    ]);
    ok(res, careScheduleResponse(schedule, ownerId, role, users), 201);
  }),
);

appRoutes.get(
  "/care-schedules/:scheduleId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const scheduleId = parseId(req.params.scheduleId, "scheduleId");
    const schedule = await requireScheduleAccess(ownerId, scheduleId);
    const { role } = await dogAccessContext(ownerId, schedule.dogId);
    const users = await loadDogUserDirectory(schedule.dogId, [
      schedule.createdBy,
      schedule.assignedTo,
    ]);
    ok(
      res,
      careScheduleResponse(schedule, ownerId, role, users),
    );
  }),
);

appRoutes.patch(
  "/care-schedules/:scheduleId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const scheduleId = parseId(req.params.scheduleId, "scheduleId");
    const existing = await requireScheduleWriteAccess(ownerId, scheduleId);
    const { role } = await dogAccessContext(ownerId, existing.dogId);
    const assignedTo = await parseAssignableUserId(
      req.body.assignedToUserId ?? req.body.assignedTo,
      existing.dogId,
    );
    const schedule = await prisma.careSchedule.update({
      where: { id: scheduleId },
      data: {
        title: typeof req.body.title === "string" ? req.body.title : undefined,
        description:
          typeof req.body.description === "string"
            ? req.body.description
            : undefined,
        dueDate: optionalDate(req.body.dueDate),
        scheduleType:
          typeof req.body.scheduleType === "string"
            ? req.body.scheduleType
            : undefined,
        repeatCycleDays:
          req.body.repeatCycleDays === null
            ? null
            : typeof req.body.repeatCycleDays === "number"
              ? req.body.repeatCycleDays
              : undefined,
        priority:
          typeof req.body.priority === "string" ? req.body.priority : undefined,
        reminderEnabled:
          typeof req.body.reminderEnabled === "boolean"
            ? req.body.reminderEnabled
            : undefined,
        assignedTo,
      },
    });
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "care_schedule",
      entityId: schedule.id,
      action: "update",
      summary: schedule.title,
      metadata: {
        scheduleType: schedule.scheduleType,
        assignedTo: schedule.assignedTo?.toString() ?? null,
      },
    });
    const users = await loadDogUserDirectory(existing.dogId, [
      schedule.createdBy,
      schedule.assignedTo,
    ]);
    ok(res, careScheduleResponse(schedule, ownerId, role, users));
  }),
);

appRoutes.delete(
  "/care-schedules/:scheduleId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const scheduleId = parseId(req.params.scheduleId, "scheduleId");
    // 삭제 후에는 row를 다시 읽을 수 없으므로 권한 확인 단계에서 기존 값을 확보해 감사 로그에 남깁니다.
    const existing = await requireScheduleWriteAccess(ownerId, scheduleId);
    await prisma.careSchedule.delete({ where: { id: scheduleId } });
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "care_schedule",
      entityId: scheduleId,
      action: "delete",
      summary: existing.title,
      metadata: {
        scheduleType: existing.scheduleType,
        status: existing.status,
      },
    });
    ok(res, { deleted: true });
  }),
);

appRoutes.post(
  "/care-schedules/:scheduleId/complete",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const scheduleId = parseId(req.params.scheduleId, "scheduleId");
    const existing = await requireScheduleWriteAccess(ownerId, scheduleId);
    const { role } = await dogAccessContext(ownerId, existing.dogId);
    if (existing.status !== "pending") {
      const users = await loadDogUserDirectory(existing.dogId, [
        existing.createdBy,
        existing.assignedTo,
      ]);
      ok(res, careScheduleResponse(existing, ownerId, role, users));
      return;
    }
    const completedAt = optionalDate(req.body.completedAt) ?? new Date();
    const schedule = await prisma.careSchedule.update({
      where: { id: scheduleId },
      data: { status: "completed", completedAt },
    });

    await createNextRecurringSchedule(existing, ownerId);
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "care_schedule",
      entityId: schedule.id,
      action: "complete",
      summary: schedule.title,
      metadata: { scheduleType: schedule.scheduleType },
    });

    const users = await loadDogUserDirectory(existing.dogId, [
      schedule.createdBy,
      schedule.assignedTo,
    ]);
    ok(res, careScheduleResponse(schedule, ownerId, role, users));
  }),
);

appRoutes.post(
  "/care-schedules/:scheduleId/skip",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const scheduleId = parseId(req.params.scheduleId, "scheduleId");
    const existing = await requireScheduleWriteAccess(ownerId, scheduleId);
    const { role } = await dogAccessContext(ownerId, existing.dogId);
    if (existing.status !== "pending") {
      const users = await loadDogUserDirectory(existing.dogId, [
        existing.createdBy,
        existing.assignedTo,
      ]);
      ok(res, careScheduleResponse(existing, ownerId, role, users));
      return;
    }
    const schedule = await prisma.careSchedule.update({
      where: { id: scheduleId },
      data: { status: "skipped" },
    });
    await createNextRecurringSchedule(existing, ownerId);
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "care_schedule",
      entityId: schedule.id,
      action: "skip",
      summary: schedule.title,
      metadata: { scheduleType: schedule.scheduleType },
    });
    const users = await loadDogUserDirectory(existing.dogId, [
      schedule.createdBy,
      schedule.assignedTo,
    ]);
    ok(res, careScheduleResponse(schedule, ownerId, role, users));
  }),
);

}
