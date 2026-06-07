import { Prisma } from "@prisma/client";
import type { Router } from "express";
import type { AuthedRequest } from "../../auth.js";
import type { AppRouteDeps } from "./shared.js";

// 반려묘 온보딩, 프로필, 가족 협업 라우트입니다.
// 원본 appRoutes.ts의 라우트 본문과 주석을 보존하면서 기능 단위 등록 함수로 분리합니다.
export function registerCatProfileRoutes(appRoutes: Router, deps: AppRouteDeps) {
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

// ─── Cat endpoints ───────────────────────────────────────────────────────────

appRoutes.post(
  "/onboarding/cats",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catInput = req.body.cat ?? {};
    const baseDate = optionalDate(req.body.baseDate) ?? new Date();

    // 고양이, owner 멤버십, 초기 질환/복약, 기본 케어 일정, 첫 비용 예측을 하나의 원자적 작업으로 묶습니다.
    const result = await prisma.$transaction(async (tx) => {
      const cat = await tx.cat.create({
        data: {
          primaryOwnerId: ownerId,
          name: requireString(catInput.name, "name"),
          breed: requireString(catInput.breed, "breed"),
          birthDate: optionalDate(catInput.birthDate),
          sex: requireString(catInput.sex, "sex"),
          neutered: Boolean(catInput.neutered),
          currentWeightKg: optionalNumber(catInput.currentWeightKg),
          targetWeightKg: optionalNumber(catInput.targetWeightKg),
          activityLevel: typeof catInput.activityLevel === "string" ? catInput.activityLevel : "medium",
          insuranceStatus: typeof catInput.insuranceStatus === "string" ? catInput.insuranceStatus : "none",
          notes: typeof catInput.notes === "string" ? catInput.notes : undefined,
        },
      });
      await tx.catMembership.create({
        data: {
          catId: cat.id,
          userId: ownerId,
          role: "owner",
          status: "active",
          invitedBy: ownerId,
          joinedAt: new Date(),
        },
      });

      for (const condition of Array.isArray(req.body.conditions) ? req.body.conditions : []) {
        await tx.catCondition.create({
          data: {
            catId: cat.id,
            conditionType: requireString(condition.conditionType, "conditionType"),
            conditionName: requireString(condition.conditionName, "conditionName"),
            severity: typeof condition.severity === "string" ? condition.severity : undefined,
            diagnosedOn: optionalDate(condition.diagnosedOn),
            status: typeof condition.status === "string" ? condition.status : "active",
            notes: typeof condition.notes === "string" ? condition.notes : undefined,
          },
        });
      }

      for (const medication of Array.isArray(req.body.medications) ? req.body.medications : []) {
        await tx.catMedication.create({
          data: {
            catId: cat.id,
            medicationName: requireString(medication.medicationName, "medicationName"),
            dosage: typeof medication.dosage === "string" ? medication.dosage : undefined,
            frequencyText: typeof medication.frequencyText === "string" ? medication.frequencyText : undefined,
            startedOn: optionalDate(medication.startedOn),
            endedOn: optionalDate(medication.endedOn),
            prescribedBy: typeof medication.prescribedBy === "string" ? medication.prescribedBy : undefined,
            isActive: medication.isActive !== false,
            notes: typeof medication.notes === "string" ? medication.notes : undefined,
          },
        });
      }

      const generatedScheduleCount = await generateDefaultCatCareSchedules(tx, cat.id, baseDate, ownerId);
      await recalculateCatCostForecasts(tx, cat.id);
      const forecasts = await latestCatForecasts(tx, cat.id);
      return { cat, generatedScheduleCount, forecasts };
    });

    ok(res, {
      catId: result.cat.id,
      generatedScheduleCount: result.generatedScheduleCount,
      forecastSummary: {
        monthlyEstimate: result.forecasts.basic?.monthlyEstimate ?? null,
        yearlyEstimate: result.forecasts.basic?.yearlyEstimate ?? null,
      },
    }, 201);
  }),
);

appRoutes.post(
  "/cats",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    // 직접 등록 API도 고양이 생성과 owner 멤버십 생성을 같은 트랜잭션으로 처리합니다.
    const cat = await prisma.$transaction(async (tx) => {
      const created = await tx.cat.create({
        data: {
          primaryOwnerId: ownerId,
          name: requireString(req.body.name, "name"),
          breed: requireString(req.body.breed, "breed"),
          birthDate: optionalDate(req.body.birthDate),
          sex: requireString(req.body.sex, "sex"),
          neutered: Boolean(req.body.neutered),
          currentWeightKg: optionalNumber(req.body.currentWeightKg),
          targetWeightKg: optionalNumber(req.body.targetWeightKg),
          activityLevel: typeof req.body.activityLevel === "string" ? req.body.activityLevel : "medium",
          insuranceStatus: typeof req.body.insuranceStatus === "string" ? req.body.insuranceStatus : "none",
          notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
        },
        select: { id: true, name: true },
      });
      await tx.catMembership.create({
        data: {
          catId: created.id,
          userId: ownerId,
          role: "owner",
          status: "active",
          invitedBy: ownerId,
          joinedAt: new Date(),
        },
      });
      return created;
    });
    ok(res, cat, 201);
  }),
);

appRoutes.get(
  "/cats",
  asyncHandler(async (req, res) => {
    const requesterId = userId(req as AuthedRequest);
    const cats = await prisma.cat.findMany({
      where: {
        OR: [
          { primaryOwnerId: requesterId },
          { memberships: { some: { userId: requesterId, status: "active" } } },
        ],
      },
      orderBy: { createdAt: "desc" },
    });
    ok(res, cats);
  }),
);

appRoutes.get(
  "/cats/:catId",
  asyncHandler(async (req, res) => {
    ok(res, await requireCatAccess(userId(req as AuthedRequest), parseId(req.params.catId, "catId")));
  }),
);

appRoutes.patch(
  "/cats/:catId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatOwnerAccess(ownerId, catId);
    const cat = await prisma.cat.update({
      where: { id: catId },
      data: {
        name: typeof req.body.name === "string" ? req.body.name : undefined,
        breed: typeof req.body.breed === "string" ? req.body.breed : undefined,
        birthDate: optionalDate(req.body.birthDate),
        sex: typeof req.body.sex === "string" ? req.body.sex : undefined,
        neutered: typeof req.body.neutered === "boolean" ? req.body.neutered : undefined,
        currentWeightKg: optionalNumber(req.body.currentWeightKg),
        targetWeightKg: optionalNumber(req.body.targetWeightKg),
        activityLevel: typeof req.body.activityLevel === "string" ? req.body.activityLevel : undefined,
        insuranceStatus: typeof req.body.insuranceStatus === "string" ? req.body.insuranceStatus : undefined,
        notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
      },
    });
    await recalculateCatCostForecasts(prisma, catId);
    ok(res, cat);
  }),
);

appRoutes.get(
  "/cats/:catId/delete-preview",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    const cat = await requireCatOwnerAccess(ownerId, catId);

    const [schedules, conditions, medications, healthLogs, medicalVisits, expenses, forecasts, visitReports, attachments] =
      await Promise.all([
        prisma.catCareSchedule.count({ where: { catId } }),
        prisma.catCondition.count({ where: { catId } }),
        prisma.catMedication.count({ where: { catId } }),
        prisma.catHealthLog.count({ where: { catId } }),
        prisma.catMedicalVisit.count({ where: { catId } }),
        prisma.catExpense.count({ where: { catId } }),
        prisma.catCostForecast.count({ where: { catId } }),
        prisma.catVisitReport.count({ where: { catId } }),
        prisma.catMedicalVisitAttachment.aggregate({
          where: { medicalVisit: { catId } },
          _count: { _all: true },
          _sum: { fileSizeBytes: true },
        }),
      ]);

    ok(res, {
      cat: { id: cat.id, name: cat.name },
      scope: "pet",
      accessPolicy: "primary_owner_only",
      counts: { schedules, conditions, medications, healthLogs, medicalVisits, expenses, forecasts, visitReports, attachments: attachments._count._all },
      attachmentBytes: attachments._sum.fileSizeBytes ?? 0,
    });
  }),
);

appRoutes.delete(
  "/cats/:catId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatOwnerAccess(ownerId, catId);

    const attachments = await prisma.catMedicalVisitAttachment.findMany({
      where: { medicalVisit: { catId } },
      select: { fileUrl: true },
    });

    await prisma.cat.delete({ where: { id: catId } });
    await Promise.all(attachments.map((a) => deleteAttachmentFile(a.fileUrl)));

    ok(res, { deleted: true, scope: "pet", accessPolicy: "primary_owner_only" });
  }),
);

appRoutes.get(
  "/cats/:catId/members",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatAccess(ownerId, catId);

    const memberships = await prisma.catMembership.findMany({
      where: { catId, status: "active" },
      orderBy: [{ role: "asc" }, { createdAt: "asc" }],
      include: { user: { select: { id: true, email: true, name: true } } },
    });

    ok(res, memberships.map((m) => ({ id: m.id, catId: m.catId, userId: m.userId, role: m.role, status: m.status, joinedAt: m.joinedAt, createdAt: m.createdAt, user: m.user })));
  }),
);

appRoutes.post(
  "/cats/:catId/members",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatOwnerAccess(ownerId, catId);

    const email = requireString(req.body.email, "email").toLowerCase();
    const role = normalizeMembershipRole(req.body.role ?? "viewer");
    const member = await prisma.user.findUnique({ where: { email }, select: { id: true, email: true, name: true } });
    if (!member) throw new HttpError(404, "NOT_FOUND", "user not found");

    const membership = await prisma.catMembership.upsert({
      where: { catId_userId: { catId, userId: member.id } },
      create: { catId, userId: member.id, role, status: "active", invitedBy: ownerId, joinedAt: new Date() },
      update: { role, status: "active", invitedBy: ownerId, joinedAt: new Date() },
      include: { user: { select: { id: true, email: true, name: true } } },
    });

    ok(res, { id: membership.id, catId: membership.catId, userId: membership.userId, role: membership.role, status: membership.status, joinedAt: membership.joinedAt, user: membership.user }, 201);
  }),
);

appRoutes.patch(
  "/cat-memberships/:membershipId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const membershipId = parseId(req.params.membershipId, "membershipId");
    const existing = await requireCatMembershipOwnerAccess(ownerId, membershipId);
    const role = req.body.role === undefined ? existing.role : normalizeMembershipRole(req.body.role);
    const status = typeof req.body.status === "string" ? req.body.status : existing.status;

    if (status !== "active" && status !== "removed") {
      throw new HttpError(400, "VALIDATION_ERROR", "status must be active or removed");
    }
    if (existing.userId === ownerId && (role !== "owner" || status !== "active")) {
      throw new HttpError(400, "VALIDATION_ERROR", "cannot demote or remove your own owner membership");
    }

    const membership = await prisma.catMembership.update({
      where: { id: membershipId },
      data: { role, status },
      include: { user: { select: { id: true, email: true, name: true } } },
    });

    ok(res, { id: membership.id, catId: membership.catId, userId: membership.userId, role: membership.role, status: membership.status, joinedAt: membership.joinedAt, user: membership.user });
  }),
);

appRoutes.delete(
  "/cat-memberships/:membershipId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const membershipId = parseId(req.params.membershipId, "membershipId");
    const existing = await requireCatMembershipOwnerAccess(ownerId, membershipId);

    if (existing.userId === ownerId) {
      throw new HttpError(400, "VALIDATION_ERROR", "cannot remove your own owner membership");
    }

    await prisma.catMembership.update({ where: { id: membershipId }, data: { status: "removed" } });
    ok(res, { removed: true });
  }),
);

}
