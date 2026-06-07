import { Prisma } from "@prisma/client";
import type { Router } from "express";
import type { AuthedRequest } from "../../auth.js";
import type { AppRouteDeps } from "./shared.js";

// 반려견 타임라인, 활동, 건강 기록, 병원 방문, 첨부파일, 지출 라우트입니다.
// 원본 appRoutes.ts의 라우트 본문과 주석을 보존하면서 기능 단위 등록 함수로 분리합니다.
export function registerDogRecordRoutes(appRoutes: Router, deps: AppRouteDeps) {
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
  "/dogs/:dogId/timeline",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    const { role } = await dogAccessContext(ownerId, dogId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const type = timelineType(req.query.type);
    const from = optionalDate(req.query.from);
    const to = optionalDate(req.query.to);
    const take = skip + pageSize;
    const dateFilter = {
      ...(from ? { gte: from } : {}),
      ...(to ? { lte: to } : {}),
    };
    const recordVisibility = sensitiveRecordWhere(role, ownerId);
    const healthWhere = { dogId, ...recordVisibility, recordedAt: dateFilter };
    const visitWhere = { dogId, ...recordVisibility, visitDate: dateFilter };
    const expenseWhere = { dogId, ...recordVisibility, expenseDate: dateFilter };

    const [logs, visits, expenses, healthTotal, visitTotal, expenseTotal] =
      await Promise.all([
        type === "all" || type === "health_log"
          ? prisma.healthLog.findMany({
              where: healthWhere,
              orderBy: { recordedAt: "desc" },
              take,
            })
          : [],
        type === "all" || type === "medical_visit"
          ? prisma.medicalVisit.findMany({
              where: visitWhere,
              orderBy: { visitDate: "desc" },
              include: { _count: { select: { attachments: true } } },
              take,
            })
          : [],
        type === "all" || type === "expense"
          ? prisma.expense.findMany({
              where: expenseWhere,
              orderBy: { expenseDate: "desc" },
              take,
            })
          : [],
        type === "all" || type === "health_log"
          ? prisma.healthLog.count({ where: healthWhere })
          : 0,
        type === "all" || type === "medical_visit"
          ? prisma.medicalVisit.count({ where: visitWhere })
          : 0,
        type === "all" || type === "expense"
          ? prisma.expense.count({ where: expenseWhere })
          : 0,
      ]);
    const users = await loadDogUserDirectory(dogId, [
      ...logs.map((log) => log.createdBy),
      ...visits.map((visit) => visit.createdBy),
      ...expenses.map((expense) => expense.createdBy),
    ]);

    const items = [
      ...logs.map((log) => ({
        itemType: "health_log",
        id: log.id,
        logType: log.logType,
        title: log.title,
        eventAt: log.recordedAt,
        summary:
          log.valueNumeric !== null && log.valueNumeric !== undefined
            ? `${log.valueNumeric}${log.valueUnit ?? ""}`
            : log.memo,
        collaboration: collaborationMeta({
          record: log,
          viewerId: ownerId,
          accessRole: role,
          users,
        }),
      })),
      ...visits.map((visit) => ({
        itemType: "medical_visit",
        id: visit.id,
        eventAt: visit.visitDate,
        title: `${visit.hospitalName} 방문`,
        summary: visit.visitReason ?? visit.diagnosis,
        hospitalName: visit.hospitalName,
        attachmentCount: visit._count.attachments,
        collaboration: collaborationMeta({
          record: visit,
          viewerId: ownerId,
          accessRole: role,
          users,
        }),
      })),
      ...expenses.map((expense) => ({
        itemType: "expense",
        id: expense.id,
        eventAt: expense.expenseDate,
        title: `${expense.expenseCategory} 지출`,
        summary: expense.vendorName ?? expense.memo,
        expenseCategory: expense.expenseCategory,
        amount: expense.amount,
        collaboration: collaborationMeta({
          record: expense,
          viewerId: ownerId,
          accessRole: role,
          users,
        }),
      })),
    ].sort(
      (a, b) => new Date(b.eventAt).getTime() - new Date(a.eventAt).getTime(),
    );
    ok(res, {
      items: items.slice(skip, skip + pageSize),
      page,
      pageSize,
      total: healthTotal + visitTotal + expenseTotal,
      type,
    });
  }),
);

appRoutes.get(
  "/dogs/:dogId/activity",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    const { role } = await dogAccessContext(ownerId, dogId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const rawEvents = await prisma.recordAuditEvent.findMany({
      where: { dogId },
      orderBy: { createdAt: "desc" },
      skip,
      take: pageSize * 2,
      include: { actor: { select: userSummarySelect } },
    });
    const visibleEvents = rawEvents
      .filter((event) => auditEventVisible(event, ownerId, role))
      .slice(0, pageSize)
      .map((event) => auditEventResponse(event, ownerId));
    ok(res, {
      items: visibleEvents,
      page,
      pageSize,
      total: visibleEvents.length + skip,
    });
  }),
);

appRoutes.get(
  "/dogs/:dogId/health-logs",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    const { role } = await dogAccessContext(ownerId, dogId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const where = {
      dogId,
      ...sensitiveRecordWhere(role, ownerId),
      logType: typeof req.query.type === "string" ? req.query.type : undefined,
    };
    const [items, total] = await Promise.all([
      prisma.healthLog.findMany({
        where,
        orderBy: { recordedAt: "desc" },
        skip,
        take: pageSize,
      }),
      prisma.healthLog.count({ where }),
    ]);
    const users = await loadDogUserDirectory(
      dogId,
      items.map((item) => item.createdBy),
    );
    ok(res, {
      items: items.map((item) => recordResponse(item, ownerId, role, users)),
      page,
      pageSize,
      total,
    });
  }),
);

appRoutes.post(
  "/dogs/:dogId/health-logs",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogWriteAccess(ownerId, dogId);
    const { role } = await dogAccessContext(ownerId, dogId);
    const log = await prisma.healthLog.create({
      data: {
        dogId,
        logType: requireString(req.body.logType, "logType"),
        title: requireString(req.body.title, "title"),
        recordedAt: optionalDate(req.body.recordedAt) ?? new Date(),
        valueNumeric: optionalNumber(req.body.valueNumeric),
        valueUnit:
          typeof req.body.valueUnit === "string"
            ? req.body.valueUnit
            : undefined,
        memo: typeof req.body.memo === "string" ? req.body.memo : undefined,
        metadata:
          req.body.metadata === undefined ? Prisma.JsonNull : req.body.metadata,
        isSensitive: normalizeSensitiveFlag(req.body),
        createdBy: ownerId,
      },
    });
    await writeAuditEvent(prisma, {
      dogId,
      actorId: ownerId,
      entityType: "health_log",
      entityId: log.id,
      action: "create",
      summary: log.title ?? log.logType,
      metadata: { isSensitive: log.isSensitive },
    });
    const users = await loadDogUserDirectory(dogId, [log.createdBy]);
    ok(res, recordResponse(log, ownerId, role, users), 201);
  }),
);

appRoutes.get(
  "/health-logs/:logId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const log = await requireHealthLogAccess(
      ownerId,
      parseId(req.params.logId, "logId"),
    );
    const { role } = await dogAccessContext(ownerId, log.dogId);
    const users = await loadDogUserDirectory(log.dogId, [log.createdBy]);
    ok(res, recordResponse(log, ownerId, role, users));
  }),
);

appRoutes.patch(
  "/health-logs/:logId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const logId = parseId(req.params.logId, "logId");
    const existing = await requireHealthLogWriteAccess(ownerId, logId);
    const { role } = await dogAccessContext(ownerId, existing.dogId);
    const log = await prisma.healthLog.update({
      where: { id: logId },
      data: {
        logType:
          typeof req.body.logType === "string" ? req.body.logType : undefined,
        title:
          typeof req.body.title === "string" ? req.body.title : undefined,
        recordedAt: optionalDate(req.body.recordedAt),
        valueNumeric: optionalNumber(req.body.valueNumeric),
        valueUnit:
          typeof req.body.valueUnit === "string"
            ? req.body.valueUnit
            : undefined,
        memo: typeof req.body.memo === "string" ? req.body.memo : undefined,
        metadata:
          req.body.metadata === undefined ? undefined : req.body.metadata,
        isSensitive:
          req.body.isSensitive === undefined
            ? undefined
            : normalizeSensitiveFlag(req.body),
      },
    });
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "health_log",
      entityId: log.id,
      action: "update",
      summary: log.title ?? log.logType,
      metadata: { isSensitive: log.isSensitive },
    });
    const users = await loadDogUserDirectory(existing.dogId, [log.createdBy]);
    ok(res, recordResponse(log, ownerId, role, users));
  }),
);

appRoutes.delete(
  "/health-logs/:logId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const logId = parseId(req.params.logId, "logId");
    await requireHealthLogWriteAccess(ownerId, logId);
    const existing = await prisma.healthLog.delete({ where: { id: logId } });
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "health_log",
      entityId: logId,
      action: "delete",
      summary: existing.title ?? existing.logType,
      metadata: { isSensitive: existing.isSensitive },
    });
    ok(res, { deleted: true });
  }),
);

appRoutes.get(
  "/dogs/:dogId/medical-visits",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    const { role } = await dogAccessContext(ownerId, dogId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const [items, total] = await Promise.all([
      prisma.medicalVisit.findMany({
        where: { dogId, ...sensitiveRecordWhere(role, ownerId) },
        orderBy: { visitDate: "desc" },
        include: { attachments: { orderBy: { createdAt: "desc" } } },
        skip,
        take: pageSize,
      }),
      prisma.medicalVisit.count({
        where: { dogId, ...sensitiveRecordWhere(role, ownerId) },
      }),
    ]);
    const users = await loadDogUserDirectory(
      dogId,
      items.map((item) => item.createdBy),
    );
    ok(res, {
      items: items.map((item) => recordResponse(item, ownerId, role, users)),
      page,
      pageSize,
      total,
    });
  }),
);

appRoutes.post(
  "/dogs/:dogId/medical-visits",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogWriteAccess(ownerId, dogId);
    // 병원 방문과 선택적 연결 지출을 같이 저장해 방문-비용 참조가 중간에 끊기지 않게 합니다.
    const result = await prisma.$transaction(async (tx) => {
      const visit = await tx.medicalVisit.create({
        data: {
          dogId,
          hospitalName: requireString(req.body.hospitalName, "hospitalName"),
          veterinarianName:
            typeof req.body.veterinarianName === "string"
              ? req.body.veterinarianName
              : undefined,
          visitDate: optionalDate(req.body.visitDate) ?? new Date(),
          visitReason:
            typeof req.body.visitReason === "string"
              ? req.body.visitReason
              : undefined,
          symptoms:
            typeof req.body.symptoms === "string"
              ? req.body.symptoms
              : undefined,
          diagnosis:
            typeof req.body.diagnosis === "string"
              ? req.body.diagnosis
              : undefined,
          treatment:
            typeof req.body.treatment === "string"
              ? req.body.treatment
              : undefined,
          prescribedItems:
            typeof req.body.prescribedItems === "string"
              ? req.body.prescribedItems
              : undefined,
          followUpDate: optionalDate(req.body.followUpDate),
          notes:
            typeof req.body.notes === "string" ? req.body.notes : undefined,
          isSensitive: normalizeSensitiveFlag(req.body),
          createdBy: ownerId,
        },
      });
      let expenseId: bigint | null = null;
      if (req.body.expense?.create === true) {
        const expense = await tx.expense.create({
          data: {
            dogId,
            medicalVisitId: visit.id,
            expenseCategory: "hospital",
            amount: Number(req.body.expense.amount ?? 0),
            expenseDate:
              optionalDate(req.body.expense.expenseDate) ?? new Date(),
            vendorName:
              typeof req.body.expense.vendorName === "string"
                ? req.body.expense.vendorName
                : req.body.hospitalName,
            memo:
              typeof req.body.expense.memo === "string"
                ? req.body.expense.memo
                : undefined,
            isSensitive: visit.isSensitive,
            createdBy: ownerId,
          },
        });
        expenseId = expense.id;
        await writeAuditEvent(tx, {
          dogId,
          actorId: ownerId,
          entityType: "expense",
          entityId: expense.id,
          action: "create",
          summary: expense.vendorName ?? "hospital",
          metadata: { isSensitive: expense.isSensitive },
        });
        await recalculateCostForecasts(tx, dogId);
      }
      await writeAuditEvent(tx, {
        dogId,
        actorId: ownerId,
        entityType: "medical_visit",
        entityId: visit.id,
        action: "create",
        summary: visit.hospitalName,
        metadata: { isSensitive: visit.isSensitive },
      });
      return { id: visit.id, expenseId };
    });
    ok(res, result, 201);
  }),
);

appRoutes.get(
  "/medical-visits/:visitId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const visitId = parseId(req.params.visitId, "visitId");
    await requireMedicalVisitAccess(ownerId, visitId);
    const visit = await prisma.medicalVisit.findUnique({
      where: { id: visitId },
      include: { attachments: { orderBy: { createdAt: "desc" } } },
    });
    if (!visit) throw new HttpError(404, "NOT_FOUND", "medical visit not found");
    const { role } = await dogAccessContext(ownerId, visit.dogId);
    const users = await loadDogUserDirectory(visit.dogId, [visit.createdBy]);
    ok(res, recordResponse(visit, ownerId, role, users));
  }),
);

appRoutes.get(
  "/medical-visits/:visitId/attachments",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const visitId = parseId(req.params.visitId, "visitId");
    await requireMedicalVisitAccess(ownerId, visitId);
    const attachments = await prisma.medicalVisitAttachment.findMany({
      where: { medicalVisitId: visitId },
      orderBy: { createdAt: "desc" },
    });
    ok(res, attachments);
  }),
);

appRoutes.post(
  "/medical-visits/:visitId/attachments",
  attachmentUpload.single("file"),
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const visitId = parseId(req.params.visitId, "visitId");
    await requireMedicalVisitWriteAccess(ownerId, visitId);

    if (!req.file) {
      throw new HttpError(400, "VALIDATION_ERROR", "file is required");
    }

    const fileUrl = `medical-visits/${req.file.filename}`;
    const attachment = await prisma.medicalVisitAttachment.create({
      data: {
        medicalVisitId: visitId,
        fileType: normalizeAttachmentType(req.body.fileType),
        fileUrl,
        originalFilename: req.file.originalname,
        mimeType: req.file.mimetype,
        fileSizeBytes: req.file.size,
        uploadedBy: ownerId,
      },
    });
    ok(res, attachment, 201);
  }),
);

appRoutes.get(
  "/attachments/:attachmentId/download",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const attachmentId = parseId(req.params.attachmentId, "attachmentId");
    const attachment = await requireAttachmentAccess(ownerId, attachmentId);
    const absolutePath = resolveUploadPath(attachment.fileUrl);
    if (!fs.existsSync(absolutePath)) {
      throw new HttpError(404, "NOT_FOUND", "attachment file not found");
    }
    res.download(
      absolutePath,
      attachment.originalFilename ?? path.basename(attachment.fileUrl),
    );
  }),
);

appRoutes.delete(
  "/attachments/:attachmentId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const attachmentId = parseId(req.params.attachmentId, "attachmentId");
    const attachment = await requireAttachmentWriteAccess(ownerId, attachmentId);
    await prisma.medicalVisitAttachment.delete({
      where: { id: attachmentId },
    });
    await deleteAttachmentFile(attachment.fileUrl);
    ok(res, { deleted: true });
  }),
);

appRoutes.patch(
  "/medical-visits/:visitId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const visitId = parseId(req.params.visitId, "visitId");
    const existing = await requireMedicalVisitWriteAccess(ownerId, visitId);
    const { role } = await dogAccessContext(ownerId, existing.dogId);
    const visit = await prisma.medicalVisit.update({
      where: { id: visitId },
      data: {
        hospitalName:
          typeof req.body.hospitalName === "string"
            ? req.body.hospitalName
            : undefined,
        veterinarianName:
          typeof req.body.veterinarianName === "string"
            ? req.body.veterinarianName
            : undefined,
        visitDate: optionalDate(req.body.visitDate),
        visitReason:
          typeof req.body.visitReason === "string"
            ? req.body.visitReason
            : undefined,
        symptoms:
          typeof req.body.symptoms === "string" ? req.body.symptoms : undefined,
        diagnosis:
          typeof req.body.diagnosis === "string"
            ? req.body.diagnosis
            : undefined,
        treatment:
          typeof req.body.treatment === "string"
            ? req.body.treatment
            : undefined,
        prescribedItems:
          typeof req.body.prescribedItems === "string"
            ? req.body.prescribedItems
            : undefined,
        followUpDate: optionalDate(req.body.followUpDate),
        notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
        isSensitive:
          req.body.isSensitive === undefined
            ? undefined
            : normalizeSensitiveFlag(req.body),
      },
    });
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "medical_visit",
      entityId: visit.id,
      action: "update",
      summary: visit.hospitalName,
      metadata: { isSensitive: visit.isSensitive },
    });
    const users = await loadDogUserDirectory(existing.dogId, [visit.createdBy]);
    ok(res, recordResponse(visit, ownerId, role, users));
  }),
);

appRoutes.delete(
  "/medical-visits/:visitId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const visitId = parseId(req.params.visitId, "visitId");
    const existing = await requireMedicalVisitWriteAccess(ownerId, visitId);
    const attachments = await prisma.medicalVisitAttachment.findMany({
      where: { medicalVisitId: visitId },
    });
    await prisma.$transaction(async (tx) => {
      await tx.expense.updateMany({
        where: { medicalVisitId: visitId },
        data: { medicalVisitId: null },
      });
      await tx.medicalVisit.delete({ where: { id: visitId } });
      await recalculateCostForecasts(tx, existing.dogId);
      await writeAuditEvent(tx, {
        dogId: existing.dogId,
        actorId: ownerId,
        entityType: "medical_visit",
        entityId: visitId,
        action: "delete",
        summary: existing.hospitalName,
        metadata: { isSensitive: existing.isSensitive },
      });
    });
    await Promise.all(
      attachments.map((attachment) => deleteAttachmentFile(attachment.fileUrl)),
    );
    ok(res, { deleted: true });
  }),
);

appRoutes.get(
  "/dogs/:dogId/expenses",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    const { role } = await dogAccessContext(ownerId, dogId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const where = {
      dogId,
      ...sensitiveRecordWhere(role, ownerId),
      expenseCategory:
        typeof req.query.category === "string" ? req.query.category : undefined,
      expenseDate: {
        gte:
          typeof req.query.from === "string"
            ? new Date(req.query.from)
            : undefined,
        lte:
          typeof req.query.to === "string" ? new Date(req.query.to) : undefined,
      },
    };
    const [items, total] = await Promise.all([
      prisma.expense.findMany({
        where,
        orderBy: { expenseDate: "desc" },
        skip,
        take: pageSize,
      }),
      prisma.expense.count({ where }),
    ]);
    const users = await loadDogUserDirectory(
      dogId,
      items.map((item) => item.createdBy),
    );
    ok(res, {
      items: items.map((item) => recordResponse(item, ownerId, role, users)),
      page,
      pageSize,
      total,
    });
  }),
);

appRoutes.post(
  "/dogs/:dogId/expenses",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogWriteAccess(ownerId, dogId);
    const { role } = await dogAccessContext(ownerId, dogId);
    const expense = await prisma.expense.create({
      data: {
        dogId,
        medicalVisitId: req.body.medicalVisitId
          ? BigInt(req.body.medicalVisitId)
          : undefined,
        expenseCategory: requireString(
          req.body.expenseCategory,
          "expenseCategory",
        ),
        amount: Number(req.body.amount),
        expenseDate: optionalDate(req.body.expenseDate) ?? new Date(),
        vendorName:
          typeof req.body.vendorName === "string"
            ? req.body.vendorName
            : undefined,
        memo: typeof req.body.memo === "string" ? req.body.memo : undefined,
        isSensitive: normalizeSensitiveFlag(req.body),
        createdBy: ownerId,
      },
    });
    await recalculateCostForecasts(prisma, dogId);
    await writeAuditEvent(prisma, {
      dogId,
      actorId: ownerId,
      entityType: "expense",
      entityId: expense.id,
      action: "create",
      summary: expense.vendorName ?? expense.expenseCategory,
      metadata: { isSensitive: expense.isSensitive },
    });
    const users = await loadDogUserDirectory(dogId, [expense.createdBy]);
    ok(res, recordResponse(expense, ownerId, role, users), 201);
  }),
);

appRoutes.get(
  "/dogs/:dogId/expenses/summary",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogAccess(ownerId, dogId);
    const { role } = await dogAccessContext(ownerId, dogId);
    const year = Number(req.query.year ?? new Date().getFullYear());
    const month = Number(req.query.month ?? new Date().getMonth() + 1);
    const start = new Date(year, month - 1, 1);
    const end = new Date(year, month, 0);
    const expenses = await prisma.expense.findMany({
      where: {
        dogId,
        ...sensitiveRecordWhere(role, ownerId),
        expenseDate: { gte: start, lte: end },
      },
    });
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
      totalAmount: byCategory.reduce((sum, item) => sum + item.amount, 0),
      byCategory,
    });
  }),
);

appRoutes.get(
  "/dogs/:dogId/expenses/stats",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogAccess(ownerId, dogId);
    const { role } = await dogAccessContext(ownerId, dogId);
    const now = new Date();
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const weekStart = new Date(todayStart);
    weekStart.setDate(weekStart.getDate() - now.getDay());
    const monthStart = new Date(now.getFullYear(), now.getMonth(), 1);
    const threeMonthsAgo = new Date(now.getFullYear(), now.getMonth() - 2, 1);
    const expenses = await prisma.expense.findMany({
      where: { dogId, ...sensitiveRecordWhere(role, ownerId), expenseDate: { gte: threeMonthsAgo } },
    });
    // 통계 카드 여러 곳에서 같은 합계 계산을 사용하므로 금액 합산을 작은 헬퍼로 고정합니다.
    const sumAmount = (exps: typeof expenses) => exps.reduce((s, e) => s + Number(e.amount), 0);
    // 오늘, 이번 주, 이번 달 합계는 프런트 상단 지출 요약 카드에 그대로 대응됩니다.
    const todayTotal = sumAmount(expenses.filter((e) => new Date(e.expenseDate) >= todayStart));
    // 이번 주 합계는 현재 로컬 주 시작일 이후의 지출만 포함합니다.
    const weekTotal = sumAmount(expenses.filter((e) => new Date(e.expenseDate) >= weekStart));
    // 이번 달 카테고리 breakdown은 월 시작일 이후 지출만 대상으로 계산합니다.
    const monthExpenses = expenses.filter((e) => new Date(e.expenseDate) >= monthStart);
    const monthTotal = sumAmount(monthExpenses);
    // 이번 달 카테고리별 지출 비율을 만들어 도넛/목록형 breakdown에 재사용합니다.
    const catMap: Record<string, number> = {};
    for (const e of monthExpenses) {
      catMap[e.expenseCategory] = (catMap[e.expenseCategory] ?? 0) + Number(e.amount);
    }
    const byCategory = Object.entries(catMap)
      .map(([category, amount]) => ({ category, amount, ratio: monthTotal > 0 ? amount / monthTotal : 0 }))
      .sort((a, b) => b.amount - a.amount);
    const monthlyTotals = [];
    for (let i = 2; i >= 0; i--) {
      // 최근 3개월 막대 차트는 월 시작/월 종료 경계 안에 들어온 지출만 합산합니다.
      const ms = new Date(now.getFullYear(), now.getMonth() - i, 1);
      const me = new Date(now.getFullYear(), now.getMonth() - i + 1, 0);
      // 현재 반복 중인 월 하나에 해당하는 지출만 추려 막대 하나의 높이를 계산합니다.
      const mExps = expenses.filter((e) => new Date(e.expenseDate) >= ms && new Date(e.expenseDate) <= me);
      monthlyTotals.push({ year: ms.getFullYear(), month: ms.getMonth() + 1, amount: sumAmount(mExps) });
    }
    ok(res, { today: todayTotal, thisWeek: weekTotal, thisMonth: monthTotal, byCategory, monthlyTotals });
  }),
);

appRoutes.get(
  "/expenses/:expenseId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const expense = await requireExpenseAccess(
      ownerId,
      parseId(req.params.expenseId, "expenseId"),
    );
    const { role } = await dogAccessContext(ownerId, expense.dogId);
    const users = await loadDogUserDirectory(expense.dogId, [
      expense.createdBy,
    ]);
    ok(res, recordResponse(expense, ownerId, role, users));
  }),
);

appRoutes.patch(
  "/expenses/:expenseId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const expenseId = parseId(req.params.expenseId, "expenseId");
    const existing = await requireExpenseWriteAccess(ownerId, expenseId);
    const { role } = await dogAccessContext(ownerId, existing.dogId);
    const expense = await prisma.expense.update({
      where: { id: expenseId },
      data: {
        expenseCategory:
          typeof req.body.expenseCategory === "string"
            ? req.body.expenseCategory
            : undefined,
        amount:
          req.body.amount !== undefined ? Number(req.body.amount) : undefined,
        expenseDate: optionalDate(req.body.expenseDate),
        vendorName:
          typeof req.body.vendorName === "string"
            ? req.body.vendorName
            : undefined,
        memo: typeof req.body.memo === "string" ? req.body.memo : undefined,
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
      entityType: "expense",
      entityId: expense.id,
      action: "update",
      summary: expense.vendorName ?? expense.expenseCategory,
      metadata: { isSensitive: expense.isSensitive },
    });
    const users = await loadDogUserDirectory(existing.dogId, [
      expense.createdBy,
    ]);
    ok(res, recordResponse(expense, ownerId, role, users));
  }),
);

appRoutes.delete(
  "/expenses/:expenseId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const expenseId = parseId(req.params.expenseId, "expenseId");
    const existing = await requireExpenseWriteAccess(ownerId, expenseId);
    await prisma.expense.delete({ where: { id: expenseId } });
    await recalculateCostForecasts(prisma, existing.dogId);
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "expense",
      entityId: expenseId,
      action: "delete",
      summary: existing.vendorName ?? existing.expenseCategory,
      metadata: { isSensitive: existing.isSensitive },
    });
    ok(res, { deleted: true });
  }),
);

}
