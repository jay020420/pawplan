import { Prisma } from "@prisma/client";
import type { Router } from "express";
import type { AuthedRequest } from "../../auth.js";
import type { AppRouteDeps } from "./shared.js";

// 반려견 온보딩, 프로필, 가족 협업 라우트입니다.
// 원본 appRoutes.ts의 라우트 본문과 주석을 보존하면서 기능 단위 등록 함수로 분리합니다.
export function registerDogProfileRoutes(appRoutes: Router, deps: AppRouteDeps) {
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

appRoutes.post(
  "/onboarding/dogs",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogInput = req.body.dog ?? {};
    const baseDate = optionalDate(req.body.baseDate) ?? new Date();

    // 반려견, owner 멤버십, 초기 질환/복약, 기본 케어 일정, 첫 비용 예측을 하나의 원자적 작업으로 묶습니다.
    const result = await prisma.$transaction(async (tx) => {
      const dog = await tx.dog.create({
        data: {
          primaryOwnerId: ownerId,
          name: requireString(dogInput.name, "name"),
          breed: requireString(dogInput.breed, "breed"),
          birthDate: optionalDate(dogInput.birthDate),
          sex: requireString(dogInput.sex, "sex"),
          neutered: Boolean(dogInput.neutered),
          currentWeightKg: optionalNumber(dogInput.currentWeightKg),
          targetWeightKg: optionalNumber(dogInput.targetWeightKg),
          activityLevel:
            typeof dogInput.activityLevel === "string"
              ? dogInput.activityLevel
              : "medium",
          insuranceStatus:
            typeof dogInput.insuranceStatus === "string"
              ? dogInput.insuranceStatus
              : "none",
          notes:
            typeof dogInput.notes === "string" ? dogInput.notes : undefined,
        },
      });
      await tx.dogMembership.create({
        data: {
          dogId: dog.id,
          userId: ownerId,
          role: "owner",
          status: "active",
          invitedBy: ownerId,
          joinedAt: new Date(),
        },
      });

      for (const condition of Array.isArray(req.body.conditions)
        ? req.body.conditions
        : []) {
        await tx.dogCondition.create({
          data: {
            dogId: dog.id,
            conditionType: requireString(
              condition.conditionType,
              "conditionType",
            ),
            conditionName: requireString(
              condition.conditionName,
              "conditionName",
            ),
            severity:
              typeof condition.severity === "string"
                ? condition.severity
                : undefined,
            diagnosedOn: optionalDate(condition.diagnosedOn),
            status:
              typeof condition.status === "string"
                ? condition.status
                : "active",
            notes:
              typeof condition.notes === "string" ? condition.notes : undefined,
          },
        });
      }

      for (const medication of Array.isArray(req.body.medications)
        ? req.body.medications
        : []) {
        await tx.dogMedication.create({
          data: {
            dogId: dog.id,
            medicationName: requireString(
              medication.medicationName,
              "medicationName",
            ),
            dosage:
              typeof medication.dosage === "string"
                ? medication.dosage
                : undefined,
            frequencyText:
              typeof medication.frequencyText === "string"
                ? medication.frequencyText
                : undefined,
            startedOn: optionalDate(medication.startedOn),
            endedOn: optionalDate(medication.endedOn),
            prescribedBy:
              typeof medication.prescribedBy === "string"
                ? medication.prescribedBy
                : undefined,
            isActive: medication.isActive !== false,
            notes:
              typeof medication.notes === "string"
                ? medication.notes
                : undefined,
          },
        });
      }

      const generatedScheduleCount = await generateDefaultCareSchedules(
        tx,
        dog.id,
        baseDate,
        ownerId,
      );
      await recalculateCostForecasts(tx, dog.id);
      const forecasts = await latestForecasts(tx, dog.id);
      return { dog, generatedScheduleCount, forecasts };
    });

    ok(
      res,
      {
        dogId: result.dog.id,
        generatedScheduleCount: result.generatedScheduleCount,
        forecastSummary: {
          monthlyEstimate: result.forecasts.basic?.monthlyEstimate ?? null,
          yearlyEstimate: result.forecasts.basic?.yearlyEstimate ?? null,
        },
      },
      201,
    );
  }),
);

appRoutes.post(
  "/dogs",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    // 직접 등록 API도 반려견 생성과 owner 멤버십 생성을 같은 트랜잭션으로 처리합니다.
    const dog = await prisma.$transaction(async (tx) => {
      const created = await tx.dog.create({
        data: {
          primaryOwnerId: ownerId,
          name: requireString(req.body.name, "name"),
          breed: requireString(req.body.breed, "breed"),
          birthDate: optionalDate(req.body.birthDate),
          sex: requireString(req.body.sex, "sex"),
          neutered: Boolean(req.body.neutered),
          currentWeightKg: optionalNumber(req.body.currentWeightKg),
          targetWeightKg: optionalNumber(req.body.targetWeightKg),
          activityLevel:
            typeof req.body.activityLevel === "string"
              ? req.body.activityLevel
              : "medium",
          insuranceStatus:
            typeof req.body.insuranceStatus === "string"
              ? req.body.insuranceStatus
              : "none",
          notes:
            typeof req.body.notes === "string" ? req.body.notes : undefined,
        },
        select: { id: true, name: true },
      });
      await tx.dogMembership.create({
        data: {
          dogId: created.id,
          userId: ownerId,
          role: "owner",
          status: "active",
          invitedBy: ownerId,
          joinedAt: new Date(),
        },
      });
      return created;
    });
    ok(res, dog, 201);
  }),
);

appRoutes.get(
  "/dogs",
  asyncHandler(async (req, res) => {
    const requesterId = userId(req as AuthedRequest);
    const dogs = await prisma.dog.findMany({
      where: {
        OR: [
          { primaryOwnerId: requesterId },
          {
            memberships: {
              some: { userId: requesterId, status: "active" },
            },
          },
        ],
      },
      orderBy: { createdAt: "desc" },
    });
    ok(res, dogs);
  }),
);

appRoutes.get(
  "/dogs/:dogId",
  asyncHandler(async (req, res) => {
    ok(
      res,
      await requireDogAccess(
        userId(req as AuthedRequest),
        parseId(req.params.dogId, "dogId"),
      ),
    );
  }),
);

appRoutes.patch(
  "/dogs/:dogId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogOwnerAccess(ownerId, dogId);
    const dog = await prisma.dog.update({
      where: { id: dogId },
      data: {
        name: typeof req.body.name === "string" ? req.body.name : undefined,
        breed: typeof req.body.breed === "string" ? req.body.breed : undefined,
        birthDate: optionalDate(req.body.birthDate),
        sex: typeof req.body.sex === "string" ? req.body.sex : undefined,
        neutered:
          typeof req.body.neutered === "boolean"
            ? req.body.neutered
            : undefined,
        currentWeightKg: optionalNumber(req.body.currentWeightKg),
        targetWeightKg: optionalNumber(req.body.targetWeightKg),
        activityLevel:
          typeof req.body.activityLevel === "string"
            ? req.body.activityLevel
            : undefined,
        insuranceStatus:
          typeof req.body.insuranceStatus === "string"
            ? req.body.insuranceStatus
            : undefined,
        notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
      },
    });
    await recalculateCostForecasts(prisma, dogId);
    ok(res, dog);
  }),
);

appRoutes.get(
  "/dogs/:dogId/delete-preview",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    const dog = await requireDogOwnerAccess(ownerId, dogId);

    const [
      schedules,
      conditions,
      medications,
      healthLogs,
      medicalVisits,
      expenses,
      forecasts,
      visitReports,
      attachments,
    ] = await Promise.all([
      prisma.careSchedule.count({ where: { dogId } }),
      prisma.dogCondition.count({ where: { dogId } }),
      prisma.dogMedication.count({ where: { dogId } }),
      prisma.healthLog.count({ where: { dogId } }),
      prisma.medicalVisit.count({ where: { dogId } }),
      prisma.expense.count({ where: { dogId } }),
      prisma.costForecast.count({ where: { dogId } }),
      prisma.visitReport.count({ where: { dogId } }),
      prisma.medicalVisitAttachment.aggregate({
        where: { medicalVisit: { dogId } },
        _count: { _all: true },
        _sum: { fileSizeBytes: true },
      }),
    ]);

    ok(res, {
      dog: { id: dog.id, name: dog.name },
      scope: "pet",
      accessPolicy: "primary_owner_only",
      counts: {
        schedules,
        conditions,
        medications,
        healthLogs,
        medicalVisits,
        expenses,
        forecasts,
        visitReports,
        attachments: attachments._count._all,
      },
      attachmentBytes: attachments._sum.fileSizeBytes ?? 0,
    });
  }),
);

appRoutes.delete(
  "/dogs/:dogId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogOwnerAccess(ownerId, dogId);

    const attachments = await prisma.medicalVisitAttachment.findMany({
      where: { medicalVisit: { dogId } },
      select: { fileUrl: true },
    });

    await prisma.dog.delete({ where: { id: dogId } });
    await Promise.all(
      attachments.map((attachment) => deleteAttachmentFile(attachment.fileUrl)),
    );

    ok(res, {
      deleted: true,
      scope: "pet",
      accessPolicy: "primary_owner_only",
    });
  }),
);

appRoutes.get(
  "/dogs/:dogId/members",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogAccess(ownerId, dogId);

    const memberships = await prisma.dogMembership.findMany({
      where: { dogId, status: "active" },
      orderBy: [{ role: "asc" }, { createdAt: "asc" }],
      include: {
        user: { select: { id: true, email: true, name: true } },
      },
    });

    ok(
      res,
      memberships.map((membership) => ({
        id: membership.id,
        dogId: membership.dogId,
        userId: membership.userId,
        role: membership.role,
        status: membership.status,
        joinedAt: membership.joinedAt,
        createdAt: membership.createdAt,
        user: membership.user,
      })),
    );
  }),
);

appRoutes.post(
  "/dogs/:dogId/members",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogOwnerAccess(ownerId, dogId);

    const email = requireString(req.body.email, "email").toLowerCase();
    const role = normalizeMembershipRole(req.body.role ?? "viewer");
    const member = await prisma.user.findUnique({
      where: { email },
      select: { id: true, email: true, name: true },
    });
    if (!member) {
      throw new HttpError(404, "NOT_FOUND", "user not found");
    }

    const membership = await prisma.dogMembership.upsert({
      where: { dogId_userId: { dogId, userId: member.id } },
      create: {
        dogId,
        userId: member.id,
        role,
        status: "active",
        invitedBy: ownerId,
        joinedAt: new Date(),
      },
      update: {
        role,
        status: "active",
        invitedBy: ownerId,
        joinedAt: new Date(),
      },
      include: {
        user: { select: { id: true, email: true, name: true } },
      },
    });
    await writeAuditEvent(prisma, {
      dogId,
      actorId: ownerId,
      entityType: "membership",
      entityId: membership.id,
      action: "upsert",
      summary: `${membership.user.name} ${membership.role}`,
      metadata: { role: membership.role },
    });

    ok(
      res,
      {
        id: membership.id,
        dogId: membership.dogId,
        userId: membership.userId,
        role: membership.role,
        status: membership.status,
        joinedAt: membership.joinedAt,
        user: membership.user,
      },
      201,
    );
  }),
);

appRoutes.patch(
  "/dog-memberships/:membershipId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const membershipId = parseId(req.params.membershipId, "membershipId");
    const existing = await requireMembershipOwnerAccess(ownerId, membershipId);
    const role =
      req.body.role === undefined ? existing.role : normalizeMembershipRole(req.body.role);
    const status =
      typeof req.body.status === "string" ? req.body.status : existing.status;

    if (status !== "active" && status !== "removed") {
      throw new HttpError(
        400,
        "VALIDATION_ERROR",
        "status must be active or removed",
      );
    }

    if (existing.userId === ownerId && (role !== "owner" || status !== "active")) {
      throw new HttpError(
        400,
        "VALIDATION_ERROR",
        "cannot demote or remove your own owner membership",
      );
    }

    const membership = await prisma.dogMembership.update({
      where: { id: membershipId },
      data: { role, status },
      include: {
        user: { select: { id: true, email: true, name: true } },
      },
    });
    await writeAuditEvent(prisma, {
      dogId: membership.dogId,
      actorId: ownerId,
      entityType: "membership",
      entityId: membership.id,
      action: "update",
      summary: `${membership.user.name} ${membership.role}`,
      metadata: { role: membership.role, status: membership.status },
    });

    ok(res, {
      id: membership.id,
      dogId: membership.dogId,
      userId: membership.userId,
      role: membership.role,
      status: membership.status,
      joinedAt: membership.joinedAt,
      user: membership.user,
    });
  }),
);

appRoutes.delete(
  "/dog-memberships/:membershipId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const membershipId = parseId(req.params.membershipId, "membershipId");
    const existing = await requireMembershipOwnerAccess(ownerId, membershipId);

    if (existing.userId === ownerId) {
      throw new HttpError(
        400,
        "VALIDATION_ERROR",
        "cannot remove your own owner membership",
      );
    }

    await prisma.dogMembership.update({
      where: { id: membershipId },
      data: { status: "removed" },
    });
    await writeAuditEvent(prisma, {
      dogId: existing.dogId,
      actorId: ownerId,
      entityType: "membership",
      entityId: membershipId,
      action: "remove",
      summary: existing.userId.toString(),
      metadata: { status: "removed" },
    });

    ok(res, { removed: true });
  }),
);

}
