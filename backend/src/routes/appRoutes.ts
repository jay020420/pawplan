import { Router } from "express";
import { Prisma } from "@prisma/client";
import fs from "node:fs";
import { promises as fsp } from "node:fs";
import path from "node:path";
import { randomUUID } from "node:crypto";
import multer from "multer";
import { AuthedRequest, requireAuth } from "../auth.js";
import {
  decorateCareSchedule,
  generateDefaultCareSchedules,
  generateDefaultCatCareSchedules,
} from "../domain/carePlan.js";
import {
  assignmentMeta,
  buildUserDirectory,
  canViewSensitiveRecord,
  collaborationMeta,
  normalizeSensitiveFlag,
  sensitiveRecordWhere,
  userSummarySelect,
  writeAuditEvent,
  type AccessRole,
  type UserDirectory,
} from "../domain/collaboration.js";
import {
  latestForecasts,
  latestCatForecasts,
  recalculateCostForecasts,
  recalculateCatCostForecasts,
} from "../domain/costForecast.js";
import { buildVisitReport, buildCatVisitReport, visitReportNotice } from "../domain/visitReport.js";
import {
  asyncHandler,
  HttpError,
  ok,
  optionalDate,
  optionalNumber,
  parseId,
  requireString,
} from "../http.js";
import { prisma } from "../prisma.js";

export const appRoutes = Router();

appRoutes.use(requireAuth);

const uploadRoot = path.resolve(
  process.env.UPLOAD_ROOT ?? path.join(process.cwd(), "uploads"),
);
const medicalVisitUploadDir = path.join(uploadRoot, "medical-visits");
const catMedicalVisitUploadDir = path.join(uploadRoot, "cat-medical-visits");
const attachmentFileTypes = new Set([
  "receipt",
  "prescription",
  "test_result",
  "image",
  "other",
]);

const attachmentUpload = multer({
  storage: multer.diskStorage({
    destination: (_req, _file, callback) => {
      fs.mkdirSync(medicalVisitUploadDir, { recursive: true });
      callback(null, medicalVisitUploadDir);
    },
    filename: (_req, file, callback) => {
      const extension = path.extname(file.originalname).slice(0, 20);
      callback(null, `${Date.now()}-${randomUUID()}${extension}`);
    },
  }),
  limits: { fileSize: 8 * 1024 * 1024 },
});

const catAttachmentUpload = multer({
  storage: multer.diskStorage({
    destination: (_req, _file, callback) => {
      fs.mkdirSync(catMedicalVisitUploadDir, { recursive: true });
      callback(null, catMedicalVisitUploadDir);
    },
    filename: (_req, file, callback) => {
      const extension = path.extname(file.originalname).slice(0, 20);
      callback(null, `${Date.now()}-${randomUUID()}${extension}`);
    },
  }),
  limits: { fileSize: 8 * 1024 * 1024 },
});

// 인증 미들웨어가 넣어 둔 사용자 ID를 라우트 내부에서 일관된 이름으로 꺼냅니다.
function userId(req: AuthedRequest) {
  return req.userId;
}

// 반려견을 조회할 수 있는 owner 또는 active 가족 구성원인지 확인합니다.
async function requireDogAccess(ownerId: bigint, dogId: bigint) {
  const dog = await prisma.dog.findFirst({
    where: {
      id: dogId,
      OR: [
        { primaryOwnerId: ownerId },
        { memberships: { some: { userId: ownerId, status: "active" } } },
      ],
    },
  });
  if (!dog) {
    throw new HttpError(404, "NOT_FOUND", "dog not found");
  }
  return dog;
}

// 멤버십 관리처럼 소유자 권한이 필요한 작업에서 owner 권한을 확인합니다.
async function requireDogOwnerAccess(ownerId: bigint, dogId: bigint) {
  const dog = await prisma.dog.findFirst({
    where: {
      id: dogId,
      OR: [
        { primaryOwnerId: ownerId },
        {
          memberships: {
            some: { userId: ownerId, role: "owner", status: "active" },
          },
        },
      ],
    },
  });
  if (!dog) {
    throw new HttpError(404, "NOT_FOUND", "dog not found");
  }
  return dog;
}

// 기록 생성/수정/삭제처럼 쓰기 권한이 필요한 작업에서 owner/editor인지 확인합니다.
async function requireDogWriteAccess(userId: bigint, dogId: bigint) {
  const dog = await prisma.dog.findFirst({
    where: {
      id: dogId,
      OR: [
        { primaryOwnerId: userId },
        {
          memberships: {
            some: {
              userId,
              status: "active",
              role: { in: ["owner", "editor"] },
            },
          },
        },
      ],
    },
  });
  if (!dog) {
    throw new HttpError(404, "NOT_FOUND", "dog not found");
  }
  return dog;
}

// 현재 사용자가 특정 반려견에 대해 어떤 협업 역할을 갖는지 계산합니다.
async function dogAccessRole(userId: bigint, dog: { id: bigint; primaryOwnerId: bigint }) {
  if (dog.primaryOwnerId === userId) return "owner";
  const membership = await prisma.dogMembership.findFirst({
    where: { dogId: dog.id, userId, status: "active" },
    select: { role: true },
  });
  return (membership?.role as AccessRole | undefined) ?? null;
}

// 반려견 접근 가능 여부와 역할을 한 번에 구해 민감 기록 필터링에 사용합니다.
async function dogAccessContext(viewerId: bigint, dogId: bigint) {
  const dog = await requireDogAccess(viewerId, dogId);
  const role = await dogAccessRole(viewerId, dog);
  return { dog, role };
}

// 가족 구성원과 기록 작성자 정보를 userId 기준 디렉터리로 묶습니다.
// 목록 응답에서 작성자/담당자를 반복 조회하지 않도록 한 번에 보강합니다.
async function loadDogUserDirectory(dogId: bigint, extraUserIds: Array<bigint | null | undefined> = []) {
  const memberships = await prisma.dogMembership.findMany({
    where: { dogId, status: "active" },
    include: { user: { select: userSummarySelect } },
  });
  // 활성 가족 구성원을 먼저 넣어 작성자/담당자 이름 표시의 기본 디렉터리를 만듭니다.
  const directory = buildUserDirectory(memberships.map((membership) => membership.user));
  const missingUserIds = extraUserIds
    .filter((id): id is bigint => id !== null && id !== undefined)
    .filter((id) => !directory.has(id.toString()));
  if (missingUserIds.length > 0) {
    const users = await prisma.user.findMany({
      where: { id: { in: missingUserIds } },
      select: userSummarySelect,
    });
    for (const user of users) {
      directory.set(user.id.toString(), user);
    }
  }
  return directory;
}

// 일정 담당자로 지정된 사용자가 해당 반려견 가족 구성원인지 검증합니다.
async function parseAssignableUserId(
  value: unknown,
  dogId: bigint,
  label = "assignedToUserId",
) {
  if (value === undefined) return undefined;
  if (value === null || value === "") return null;
  const assignedTo = parseId(String(value), label);
  const hasAccess = await prisma.dog.findFirst({
    where: {
      id: dogId,
      OR: [
        { primaryOwnerId: assignedTo },
        { memberships: { some: { userId: assignedTo, status: "active" } } },
      ],
    },
    select: { id: true },
  });
  if (!hasAccess) {
    throw new HttpError(
      400,
      "VALIDATION_ERROR",
      "assigned user must be an active family member",
    );
  }
  return assignedTo;
}

// 멤버십 role 입력값을 owner/editor/viewer 중 하나로 제한합니다.
function normalizeMembershipRole(value: unknown) {
  if (value === "owner" || value === "editor" || value === "viewer") {
    return value;
  }
  throw new HttpError(
    400,
    "VALIDATION_ERROR",
    "role must be owner, editor, or viewer",
  );
}

// 특정 멤버십을 수정/삭제할 수 있는 owner 권한을 확인합니다.
async function requireMembershipOwnerAccess(ownerId: bigint, membershipId: bigint) {
  const membership = await prisma.dogMembership.findUnique({
    where: { id: membershipId },
  });
  if (!membership) {
    throw new HttpError(404, "NOT_FOUND", "membership not found");
  }
  await requireDogOwnerAccess(ownerId, membership.dogId);
  return membership;
}

// 특정 돌봄 일정이 현재 사용자에게 보이는 반려견의 일정인지 확인합니다.
async function requireScheduleAccess(ownerId: bigint, scheduleId: bigint) {
  const schedule = await prisma.careSchedule.findUnique({
    where: { id: scheduleId },
  });
  if (!schedule) throw new HttpError(404, "NOT_FOUND", "schedule not found");
  await requireDogAccess(ownerId, schedule.dogId);
  return schedule;
}

// 돌봄 일정 수정/완료/건너뛰기처럼 쓰기 작업 전에 owner/editor 권한을 확인합니다.
async function requireScheduleWriteAccess(ownerId: bigint, scheduleId: bigint) {
  const schedule = await prisma.careSchedule.findUnique({
    where: { id: scheduleId },
  });
  if (!schedule) throw new HttpError(404, "NOT_FOUND", "schedule not found");
  await requireDogWriteAccess(ownerId, schedule.dogId);
  return schedule;
}

// 질환 기록 상세 조회나 삭제 전 해당 반려견 접근 권한을 확인합니다.
async function requireConditionAccess(ownerId: bigint, conditionId: bigint) {
  const condition = await prisma.dogCondition.findUnique({
    where: { id: conditionId },
  });
  if (!condition) throw new HttpError(404, "NOT_FOUND", "condition not found");
  await requireDogAccess(ownerId, condition.dogId);
  return condition;
}

// 질환 기록 생성/수정/삭제 전에 쓰기 권한을 확인합니다.
async function requireConditionWriteAccess(ownerId: bigint, conditionId: bigint) {
  const condition = await prisma.dogCondition.findUnique({
    where: { id: conditionId },
  });
  if (!condition) throw new HttpError(404, "NOT_FOUND", "condition not found");
  await requireDogWriteAccess(ownerId, condition.dogId);
  return condition;
}

// 복약 기록 조회 전 반려견 접근 권한을 확인합니다.
async function requireMedicationAccess(ownerId: bigint, medicationId: bigint) {
  const medication = await prisma.dogMedication.findUnique({
    where: { id: medicationId },
  });
  if (!medication)
    throw new HttpError(404, "NOT_FOUND", "medication not found");
  await requireDogAccess(ownerId, medication.dogId);
  return medication;
}

// 복약 기록 변경 전 owner/editor 권한을 확인합니다.
async function requireMedicationWriteAccess(ownerId: bigint, medicationId: bigint) {
  const medication = await prisma.dogMedication.findUnique({
    where: { id: medicationId },
  });
  if (!medication)
    throw new HttpError(404, "NOT_FOUND", "medication not found");
  await requireDogWriteAccess(ownerId, medication.dogId);
  return medication;
}

// PATCH 요청에서 날짜 필드가 들어왔는지와 null로 지우려는 의도인지 구분합니다.
function patchOptionalDate(body: Record<string, unknown>, key: string) {
  if (!Object.prototype.hasOwnProperty.call(body, key)) return undefined;
  const value = body[key];
  if (value === null || value === "") return null;
  return optionalDate(value);
}

// 반복 일정의 다음 예정일을 계산하기 위한 단순 날짜 더하기 헬퍼입니다.
function addDays(base: Date, days: number) {
  return new Date(base.getTime() + days * 24 * 60 * 60 * 1000);
}

// 첨부파일 타입 입력을 허용된 코드로 제한하고, 알 수 없는 값은 other로 안전하게 낮춥니다.
function normalizeAttachmentType(value: unknown) {
  if (typeof value !== "string" || !attachmentFileTypes.has(value)) {
    return "other";
  }
  return value;
}

// 저장된 상대 파일 URL을 실제 업로드 루트 하위 절대 경로로 변환합니다.
// 경로 탈출 시도를 막기 위해 resolve 결과가 uploadRoot 안에 있는지 확인합니다.
function resolveUploadPath(fileUrl: string) {
  const absolute = path.resolve(uploadRoot, fileUrl);
  if (
    absolute !== uploadRoot &&
    !absolute.startsWith(`${uploadRoot}${path.sep}`)
  ) {
    throw new HttpError(400, "VALIDATION_ERROR", "invalid attachment path");
  }
  return absolute;
}

// 첨부 파일 row를 삭제할 때 실제 파일도 함께 지우되, 이미 없는 파일은 성공으로 처리합니다.
async function deleteAttachmentFile(fileUrl: string) {
  try {
    await fsp.unlink(resolveUploadPath(fileUrl));
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
  }
}

// 반복 일정 완료/건너뛰기 후 다음 회차 일정을 생성합니다.
// 반복 주기가 없는 일정은 다음 row를 만들지 않고 null을 반환합니다.
async function createNextRecurringSchedule(
  schedule: Awaited<ReturnType<typeof requireScheduleAccess>>,
  createdBy: bigint,
) {
  if (!schedule.repeatCycleDays) return null;
  return prisma.careSchedule.create({
    data: {
      dogId: schedule.dogId,
      scheduleType: schedule.scheduleType,
      title: schedule.title,
      description: schedule.description,
      dueDate: addDays(schedule.dueDate, schedule.repeatCycleDays),
      repeatCycleDays: schedule.repeatCycleDays,
      priority: schedule.priority,
      sourceType: schedule.sourceType,
      reminderEnabled: schedule.reminderEnabled,
      createdBy,
      assignedTo: schedule.assignedTo,
    },
  });
}

// 건강 로그 조회 시 민감 기록 권한까지 확인합니다.
// viewer는 본인이 작성한 민감 기록만 볼 수 있도록 collaboration 규칙을 적용합니다.
async function requireHealthLogAccess(ownerId: bigint, logId: bigint) {
  const log = await prisma.healthLog.findUnique({ where: { id: logId } });
  if (!log) throw new HttpError(404, "NOT_FOUND", "health log not found");
  const { role } = await dogAccessContext(ownerId, log.dogId);
  if (
    !canViewSensitiveRecord({
      accessRole: role,
      viewerId: ownerId,
      createdBy: log.createdBy,
      isSensitive: log.isSensitive,
    })
  ) {
    throw new HttpError(404, "NOT_FOUND", "health log not found");
  }
  return log;
}

// 건강 로그 수정/삭제 전 owner/editor 권한을 확인합니다.
async function requireHealthLogWriteAccess(ownerId: bigint, logId: bigint) {
  const log = await prisma.healthLog.findUnique({ where: { id: logId } });
  if (!log) throw new HttpError(404, "NOT_FOUND", "health log not found");
  await requireDogWriteAccess(ownerId, log.dogId);
  return log;
}

// 병원 방문 기록 조회 시 민감 기록 접근 가능 여부를 함께 검증합니다.
async function requireMedicalVisitAccess(ownerId: bigint, visitId: bigint) {
  const visit = await prisma.medicalVisit.findUnique({
    where: { id: visitId },
  });
  if (!visit) throw new HttpError(404, "NOT_FOUND", "medical visit not found");
  const { role } = await dogAccessContext(ownerId, visit.dogId);
  if (
    !canViewSensitiveRecord({
      accessRole: role,
      viewerId: ownerId,
      createdBy: visit.createdBy,
      isSensitive: visit.isSensitive,
    })
  ) {
    throw new HttpError(404, "NOT_FOUND", "medical visit not found");
  }
  return visit;
}

// 병원 방문 기록 변경 전 owner/editor 권한을 확인합니다.
async function requireMedicalVisitWriteAccess(ownerId: bigint, visitId: bigint) {
  const visit = await prisma.medicalVisit.findUnique({
    where: { id: visitId },
  });
  if (!visit) throw new HttpError(404, "NOT_FOUND", "medical visit not found");
  await requireDogWriteAccess(ownerId, visit.dogId);
  return visit;
}

// 병원 방문 첨부파일이 현재 사용자가 접근 가능한 반려견 기록에 속하는지 확인합니다.
async function requireAttachmentAccess(ownerId: bigint, attachmentId: bigint) {
  const attachment = await prisma.medicalVisitAttachment.findUnique({
    where: { id: attachmentId },
    include: { medicalVisit: { select: { dogId: true } } },
  });
  if (!attachment)
    throw new HttpError(404, "NOT_FOUND", "attachment not found");
  await requireDogAccess(ownerId, attachment.medicalVisit.dogId);
  return attachment;
}

// 첨부파일 추가/삭제 전 연결된 병원 방문의 반려견 쓰기 권한을 확인합니다.
async function requireAttachmentWriteAccess(ownerId: bigint, attachmentId: bigint) {
  const attachment = await prisma.medicalVisitAttachment.findUnique({
    where: { id: attachmentId },
    include: { medicalVisit: { select: { dogId: true } } },
  });
  if (!attachment)
    throw new HttpError(404, "NOT_FOUND", "attachment not found");
  await requireDogWriteAccess(ownerId, attachment.medicalVisit.dogId);
  return attachment;
}

// 지출 기록 조회 시 민감 지출 권한을 함께 확인합니다.
async function requireExpenseAccess(ownerId: bigint, expenseId: bigint) {
  const expense = await prisma.expense.findUnique({ where: { id: expenseId } });
  if (!expense) throw new HttpError(404, "NOT_FOUND", "expense not found");
  const { role } = await dogAccessContext(ownerId, expense.dogId);
  if (
    !canViewSensitiveRecord({
      accessRole: role,
      viewerId: ownerId,
      createdBy: expense.createdBy,
      isSensitive: expense.isSensitive,
    })
  ) {
    throw new HttpError(404, "NOT_FOUND", "expense not found");
  }
  return expense;
}

// 지출 기록 수정/삭제 전 owner/editor 권한을 확인합니다.
async function requireExpenseWriteAccess(ownerId: bigint, expenseId: bigint) {
  const expense = await prisma.expense.findUnique({ where: { id: expenseId } });
  if (!expense) throw new HttpError(404, "NOT_FOUND", "expense not found");
  await requireDogWriteAccess(ownerId, expense.dogId);
  return expense;
}

// 목록 API의 page/pageSize 쿼리를 안전한 범위로 정규화합니다.
function parsePaging(req: AuthedRequest) {
  const page = Math.max(1, Number(req.query.page ?? 1));
  const pageSize = Math.min(100, Math.max(1, Number(req.query.pageSize ?? 20)));
  return { page, pageSize, skip: (page - 1) * pageSize };
}

// 타임라인 필터 입력을 내부에서 쓰는 타입 코드로 변환합니다.
function timelineType(value: unknown) {
  if (value === "health" || value === "health_log") return "health_log";
  if (value === "visit" || value === "medical_visit") return "medical_visit";
  if (value === "expense") return "expense";
  return "all";
}

// Prisma JSON 값을 객체 형태로 안전하게 좁힙니다.
// null, 배열, 원시값은 화면 응답용 객체로 쓸 수 없으므로 null로 처리합니다.
function jsonRecord(value: Prisma.JsonValue | null | undefined) {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    return null;
  }
  return value as Prisma.JsonObject;
}

// visitReport row를 모바일이 바로 쓰는 응답 구조로 변환합니다.
// summaryJson 안의 공유 상태와 DB의 pdfUrl을 합쳐 share 블록을 보강합니다.
function visitReportResponse(
  report: Awaited<ReturnType<typeof prisma.visitReport.findFirst>>,
) {
  if (!report) return null;
  const summary = jsonRecord(report.summaryJson);
  const sharePath = `/visit-reports/${report.id}`;
  const summaryShare = jsonRecord(summary?.share);
  return {
    ...report,
    summary,
    notice: visitReportNotice,
    share: {
      ...(summaryShare ?? {}),
      sharePath,
      pdfUrl: report.pdfUrl ?? summaryShare?.pdfUrl ?? null,
      pdfStatus: report.pdfUrl ? "ready" : (summaryShare?.pdfStatus ?? "not_generated"),
    },
  };
}

// 협업 메타데이터를 일반 기록 응답에 공통으로 붙입니다.
// 작성자 라벨, 민감 기록 여부, 권한별 편집 가능 여부를 한 구조로 제공합니다.
function recordResponse<T extends {
  createdBy?: bigint | null;
  createdAt?: Date | null;
  updatedAt?: Date | null;
  isSensitive?: boolean | null;
}>(
  record: T,
  viewerId: bigint,
  accessRole: AccessRole,
  users?: UserDirectory,
) {
  return {
    ...record,
    collaboration: collaborationMeta({
      record,
      viewerId,
      accessRole,
      users,
    }),
  };
}

// 활동 피드 이벤트가 현재 사용자에게 보여도 되는지 민감 기록 규칙으로 판단합니다.
function auditEventVisible<T extends {
  actorId: bigint | null;
  metadata: Prisma.JsonValue | null;
}>(event: T, viewerId: bigint, accessRole: AccessRole) {
  const metadata = jsonRecord(event.metadata);
  return canViewSensitiveRecord({
    accessRole,
    viewerId,
    createdBy: event.actorId,
    isSensitive: metadata?.isSensitive === true,
  });
}

// 감사 이벤트를 화면 표시용 actorLabel과 JSON metadata로 변환합니다.
function auditEventResponse<T extends {
  actorId: bigint | null;
  action: string;
  metadata: Prisma.JsonValue | null;
  actor?: { id: bigint; email: string; name: string } | null;
}>(event: T, viewerId: bigint) {
  const actorLabel = event.actorId
    ? event.actorId === viewerId
      ? "나"
      : event.actor?.name ?? "가족 구성원"
    : "시스템";
  return {
    ...event,
    actorLabel,
    metadata: jsonRecord(event.metadata),
  };
}

// 돌봄 일정 row에 carePlan, 담당자, 협업 메타데이터를 붙여 응답합니다.
function careScheduleResponse<T extends {
  id: bigint;
  scheduleType: string;
  title: string;
  dueDate: Date;
  repeatCycleDays: number | null;
  priority: string;
  status: string;
  reminderEnabled: boolean;
  createdBy: bigint | null;
  assignedTo?: bigint | null;
  createdAt?: Date | null;
  updatedAt?: Date | null;
}>(
  schedule: T,
  viewerId: bigint,
  accessRole: AccessRole = null,
  users?: UserDirectory,
) {
  const decorated = decorateCareSchedule(schedule, viewerId);
  const assignment = assignmentMeta({
    assignedTo: schedule.assignedTo,
    fallbackUserId: schedule.createdBy,
    viewerId,
    users,
  });
  return {
    ...decorated,
    assignedToUserId: assignment.responsibleUserId,
    carePlan: {
      ...decorated.carePlan,
      ...assignment,
    },
    collaboration: collaborationMeta({
      record: schedule,
      viewerId,
      accessRole,
      users,
    }),
  };
}

// DB에 저장된 예측 row를 모바일 카드에서 쓰는 숫자/설명 구조로 바꿉니다.
function forecastResponse(
  row: Awaited<ReturnType<typeof latestForecasts>>["basic"],
) {
  if (!row) return null;
  const breakdown = jsonRecord(row.breakdown);
  const assumptions = jsonRecord(row.assumptions);
  const explanation =
    assumptions && "explanation" in assumptions ? assumptions.explanation : null;
  return {
    monthlyEstimate: row.monthlyEstimate,
    rangeMin: row.rangeMin,
    rangeMax: row.rangeMax,
    yearlyEstimate: row.yearlyEstimate,
    sixMonthEstimate: row.sixMonthEstimate,
    lifetimeEstimate: row.lifetimeEstimate,
    confidenceLevel: row.confidenceLevel,
    breakdown,
    assumptions,
    explanation,
  };
}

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
        title: typeof req.body.title === "string" ? req.body.title : undefined,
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

appRoutes.get(
  "/dogs/:dogId/cost-forecasts/latest",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogAccess(ownerId, dogId);
    const forecasts = await latestForecasts(prisma, dogId);
    ok(res, {
      basic: forecastResponse(forecasts.basic),
      caution: forecastResponse(forecasts.caution),
      highRisk: forecastResponse(forecasts.highRisk),
      generatedAt: forecasts.generatedAt,
    });
  }),
);

appRoutes.post(
  "/dogs/:dogId/cost-forecasts/recalculate",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogWriteAccess(ownerId, dogId);
    const generatedCount = await recalculateCostForecasts(prisma, dogId);
    ok(res, { generatedCount }, 201);
  }),
);

appRoutes.get(
  "/dogs/:dogId/cost-forecasts/history",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogAccess(ownerId, dogId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const [items, total] = await Promise.all([
      prisma.costForecast.findMany({
        where: { dogId },
        orderBy: { generatedAt: "desc" },
        skip,
        take: pageSize,
      }),
      prisma.costForecast.count({ where: { dogId } }),
    ]);
    ok(res, { items, page, pageSize, total });
  }),
);

appRoutes.post(
  "/dogs/:dogId/visit-reports",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogWriteAccess(ownerId, dogId);
    const report = await buildVisitReport(prisma, dogId, ownerId);
    ok(res, { id: report.id, title: report.title }, 201);
  }),
);

appRoutes.get(
  "/dogs/:dogId/visit-reports/latest",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogAccess(ownerId, dogId);
    const report = await prisma.visitReport.findFirst({
      where: { dogId },
      orderBy: { generatedAt: "desc" },
    });
    ok(
      res,
      visitReportResponse(report),
    );
  }),
);

appRoutes.get(
  "/dogs/:dogId/visit-reports",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogAccess(ownerId, dogId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const [items, total] = await Promise.all([
      prisma.visitReport.findMany({
        where: { dogId },
        orderBy: { generatedAt: "desc" },
        skip,
        take: pageSize,
      }),
      prisma.visitReport.count({ where: { dogId } }),
    ]);
    ok(res, { items: items.map(visitReportResponse), page, pageSize, total });
  }),
);

appRoutes.get(
  "/visit-reports/:reportId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const reportId = parseId(req.params.reportId, "reportId");
    const report = await prisma.visitReport.findUnique({
      where: { id: reportId },
    });
    if (!report)
      throw new HttpError(404, "NOT_FOUND", "visit report not found");
    await requireDogAccess(ownerId, report.dogId);
    ok(res, visitReportResponse(report));
  }),
);

// ─── Cat helpers ────────────────────────────────────────────────────────────

// 고양이 프로필을 조회할 수 있는 owner 또는 active 가족 구성원인지 확인합니다.
async function requireCatAccess(ownerId: bigint, catId: bigint) {
  const cat = await prisma.cat.findFirst({
    where: {
      id: catId,
      OR: [
        { primaryOwnerId: ownerId },
        { memberships: { some: { userId: ownerId, status: "active" } } },
      ],
    },
  });
  if (!cat) throw new HttpError(404, "NOT_FOUND", "cat not found");
  return cat;
}

// 고양이 가족 초대/멤버십 변경처럼 owner 권한이 필요한 작업을 확인합니다.
async function requireCatOwnerAccess(ownerId: bigint, catId: bigint) {
  const cat = await prisma.cat.findFirst({
    where: {
      id: catId,
      OR: [
        { primaryOwnerId: ownerId },
        { memberships: { some: { userId: ownerId, role: "owner", status: "active" } } },
      ],
    },
  });
  if (!cat) throw new HttpError(404, "NOT_FOUND", "cat not found");
  return cat;
}

// 고양이 기록을 생성/수정/삭제할 수 있는 owner/editor 권한을 확인합니다.
async function requireCatWriteAccess(uid: bigint, catId: bigint) {
  const cat = await prisma.cat.findFirst({
    where: {
      id: catId,
      OR: [
        { primaryOwnerId: uid },
        { memberships: { some: { userId: uid, status: "active", role: { in: ["owner", "editor"] } } } },
      ],
    },
  });
  if (!cat) throw new HttpError(404, "NOT_FOUND", "cat not found");
  return cat;
}

// 현재 사용자가 특정 고양이에 대해 어떤 협업 역할을 갖는지 계산합니다.
async function catAccessRole(uid: bigint, cat: { id: bigint; primaryOwnerId: bigint }) {
  if (cat.primaryOwnerId === uid) return "owner";
  const membership = await prisma.catMembership.findFirst({
    where: { catId: cat.id, userId: uid, status: "active" },
    select: { role: true },
  });
  return (membership?.role as AccessRole | undefined) ?? null;
}

// 고양이 접근 가능 여부와 역할을 한 번에 구해 민감 기록 필터링에 사용합니다.
async function catAccessContext(viewerId: bigint, catId: bigint) {
  const cat = await requireCatAccess(viewerId, catId);
  const role = await catAccessRole(viewerId, cat);
  return { cat, role };
}

// 고양이 가족 구성원과 기록 작성자 정보를 userId 기준 디렉터리로 묶습니다.
async function loadCatUserDirectory(catId: bigint, extraUserIds: Array<bigint | null | undefined> = []) {
  const memberships = await prisma.catMembership.findMany({
    where: { catId, status: "active" },
    include: { user: { select: userSummarySelect } },
  });
  // 활성 가족 구성원을 먼저 넣어 작성자/담당자 이름 표시의 기본 디렉터리를 만듭니다.
  const directory = buildUserDirectory(memberships.map((m) => m.user));
  const missingUserIds = extraUserIds
    .filter((id): id is bigint => id !== null && id !== undefined)
    .filter((id) => !directory.has(id.toString()));
  if (missingUserIds.length > 0) {
    const users = await prisma.user.findMany({
      where: { id: { in: missingUserIds } },
      select: userSummarySelect,
    });
    for (const user of users) {
      directory.set(user.id.toString(), user);
    }
  }
  return directory;
}

// 고양이 일정 담당자로 지정된 사용자가 해당 고양이 가족 구성원인지 검증합니다.
async function parseAssignableUserIdForCat(value: unknown, catId: bigint, label = "assignedToUserId") {
  if (value === undefined) return undefined;
  if (value === null || value === "") return null;
  const assignedTo = parseId(String(value), label);
  const hasAccess = await prisma.cat.findFirst({
    where: {
      id: catId,
      OR: [
        { primaryOwnerId: assignedTo },
        { memberships: { some: { userId: assignedTo, status: "active" } } },
      ],
    },
    select: { id: true },
  });
  if (!hasAccess) {
    throw new HttpError(400, "VALIDATION_ERROR", "assigned user must be an active family member");
  }
  return assignedTo;
}

// 특정 고양이 멤버십을 수정/삭제할 수 있는 owner 권한을 확인합니다.
async function requireCatMembershipOwnerAccess(ownerId: bigint, membershipId: bigint) {
  const membership = await prisma.catMembership.findUnique({ where: { id: membershipId } });
  if (!membership) throw new HttpError(404, "NOT_FOUND", "membership not found");
  await requireCatOwnerAccess(ownerId, membership.catId);
  return membership;
}

// 고양이 돌봄 일정 조회 전 접근 권한을 확인합니다.
async function requireCatScheduleAccess(ownerId: bigint, scheduleId: bigint) {
  const schedule = await prisma.catCareSchedule.findUnique({ where: { id: scheduleId } });
  if (!schedule) throw new HttpError(404, "NOT_FOUND", "schedule not found");
  await requireCatAccess(ownerId, schedule.catId);
  return schedule;
}

// 고양이 돌봄 일정 변경 전 owner/editor 권한을 확인합니다.
async function requireCatScheduleWriteAccess(ownerId: bigint, scheduleId: bigint) {
  const schedule = await prisma.catCareSchedule.findUnique({ where: { id: scheduleId } });
  if (!schedule) throw new HttpError(404, "NOT_FOUND", "schedule not found");
  await requireCatWriteAccess(ownerId, schedule.catId);
  return schedule;
}

// 고양이 질환 기록 변경 전 owner/editor 권한을 확인합니다.
async function requireCatConditionWriteAccess(ownerId: bigint, conditionId: bigint) {
  const condition = await prisma.catCondition.findUnique({ where: { id: conditionId } });
  if (!condition) throw new HttpError(404, "NOT_FOUND", "condition not found");
  await requireCatWriteAccess(ownerId, condition.catId);
  return condition;
}

// 고양이 복약 기록 변경 전 owner/editor 권한을 확인합니다.
async function requireCatMedicationWriteAccess(ownerId: bigint, medicationId: bigint) {
  const medication = await prisma.catMedication.findUnique({ where: { id: medicationId } });
  if (!medication) throw new HttpError(404, "NOT_FOUND", "medication not found");
  await requireCatWriteAccess(ownerId, medication.catId);
  return medication;
}

// 고양이 건강 로그 조회 시 민감 기록 권한까지 확인합니다.
async function requireCatHealthLogAccess(ownerId: bigint, logId: bigint) {
  const log = await prisma.catHealthLog.findUnique({ where: { id: logId } });
  if (!log) throw new HttpError(404, "NOT_FOUND", "health log not found");
  const { role } = await catAccessContext(ownerId, log.catId);
  if (!canViewSensitiveRecord({ accessRole: role, viewerId: ownerId, createdBy: log.createdBy, isSensitive: log.isSensitive })) {
    throw new HttpError(404, "NOT_FOUND", "health log not found");
  }
  return log;
}

// 고양이 건강 로그 수정/삭제 전 owner/editor 권한을 확인합니다.
async function requireCatHealthLogWriteAccess(ownerId: bigint, logId: bigint) {
  const log = await prisma.catHealthLog.findUnique({ where: { id: logId } });
  if (!log) throw new HttpError(404, "NOT_FOUND", "health log not found");
  await requireCatWriteAccess(ownerId, log.catId);
  return log;
}

// 고양이 병원 방문 기록 조회 시 민감 기록 접근 가능 여부를 함께 검증합니다.
async function requireCatMedicalVisitAccess(ownerId: bigint, visitId: bigint) {
  const visit = await prisma.catMedicalVisit.findUnique({ where: { id: visitId } });
  if (!visit) throw new HttpError(404, "NOT_FOUND", "medical visit not found");
  const { role } = await catAccessContext(ownerId, visit.catId);
  if (!canViewSensitiveRecord({ accessRole: role, viewerId: ownerId, createdBy: visit.createdBy, isSensitive: visit.isSensitive })) {
    throw new HttpError(404, "NOT_FOUND", "medical visit not found");
  }
  return visit;
}

// 고양이 병원 방문 기록 변경 전 owner/editor 권한을 확인합니다.
async function requireCatMedicalVisitWriteAccess(ownerId: bigint, visitId: bigint) {
  const visit = await prisma.catMedicalVisit.findUnique({ where: { id: visitId } });
  if (!visit) throw new HttpError(404, "NOT_FOUND", "medical visit not found");
  await requireCatWriteAccess(ownerId, visit.catId);
  return visit;
}

// 고양이 병원 방문 첨부파일이 접근 가능한 기록에 속하는지 확인합니다.
async function requireCatAttachmentAccess(ownerId: bigint, attachmentId: bigint) {
  const attachment = await prisma.catMedicalVisitAttachment.findUnique({
    where: { id: attachmentId },
    include: { medicalVisit: { select: { catId: true } } },
  });
  if (!attachment) throw new HttpError(404, "NOT_FOUND", "attachment not found");
  await requireCatAccess(ownerId, attachment.medicalVisit.catId);
  return attachment;
}

// 고양이 첨부파일 추가/삭제 전 연결된 방문 기록의 쓰기 권한을 확인합니다.
async function requireCatAttachmentWriteAccess(ownerId: bigint, attachmentId: bigint) {
  const attachment = await prisma.catMedicalVisitAttachment.findUnique({
    where: { id: attachmentId },
    include: { medicalVisit: { select: { catId: true } } },
  });
  if (!attachment) throw new HttpError(404, "NOT_FOUND", "attachment not found");
  await requireCatWriteAccess(ownerId, attachment.medicalVisit.catId);
  return attachment;
}

// 고양이 지출 기록 조회 시 민감 지출 권한을 함께 확인합니다.
async function requireCatExpenseAccess(ownerId: bigint, expenseId: bigint) {
  const expense = await prisma.catExpense.findUnique({ where: { id: expenseId } });
  if (!expense) throw new HttpError(404, "NOT_FOUND", "expense not found");
  const { role } = await catAccessContext(ownerId, expense.catId);
  if (!canViewSensitiveRecord({ accessRole: role, viewerId: ownerId, createdBy: expense.createdBy, isSensitive: expense.isSensitive })) {
    throw new HttpError(404, "NOT_FOUND", "expense not found");
  }
  return expense;
}

// 고양이 지출 기록 수정/삭제 전 owner/editor 권한을 확인합니다.
async function requireCatExpenseWriteAccess(ownerId: bigint, expenseId: bigint) {
  const expense = await prisma.catExpense.findUnique({ where: { id: expenseId } });
  if (!expense) throw new HttpError(404, "NOT_FOUND", "expense not found");
  await requireCatWriteAccess(ownerId, expense.catId);
  return expense;
}

// 고양이 반복 일정 완료/건너뛰기 후 다음 회차 일정을 생성합니다.
async function createNextRecurringCatSchedule(
  schedule: Awaited<ReturnType<typeof requireCatScheduleAccess>>,
  createdBy: bigint,
) {
  if (!schedule.repeatCycleDays) return null;
  return prisma.catCareSchedule.create({
    data: {
      catId: schedule.catId,
      scheduleType: schedule.scheduleType,
      title: schedule.title,
      description: schedule.description,
      dueDate: addDays(schedule.dueDate, schedule.repeatCycleDays),
      repeatCycleDays: schedule.repeatCycleDays,
      priority: schedule.priority,
      sourceType: schedule.sourceType,
      reminderEnabled: schedule.reminderEnabled,
      createdBy,
      assignedTo: schedule.assignedTo,
    },
  });
}

// 고양이 visitReport row를 모바일이 바로 쓰는 응답 구조로 변환합니다.
function catVisitReportResponse(
  report: Awaited<ReturnType<typeof prisma.catVisitReport.findFirst>>,
) {
  if (!report) return null;
  const summary = jsonRecord(report.summaryJson);
  const sharePath = `/cat-visit-reports/${report.id}`;
  const summaryShare = jsonRecord(summary?.share);
  return {
    ...report,
    summary,
    notice: visitReportNotice,
    share: {
      ...(summaryShare ?? {}),
      sharePath,
      pdfUrl: report.pdfUrl ?? summaryShare?.pdfUrl ?? null,
      pdfStatus: report.pdfUrl ? "ready" : (summaryShare?.pdfStatus ?? "not_generated"),
    },
  };
}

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

appRoutes.get(
  "/cats/:catId/timeline",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    const { role } = await catAccessContext(ownerId, catId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const type = timelineType(req.query.type);
    const from = optionalDate(req.query.from);
    const to = optionalDate(req.query.to);
    const take = skip + pageSize;
    const dateFilter = { ...(from ? { gte: from } : {}), ...(to ? { lte: to } : {}) };
    const recordVisibility = sensitiveRecordWhere(role, ownerId);
    const healthWhere = { catId, ...recordVisibility, recordedAt: dateFilter };
    const visitWhere = { catId, ...recordVisibility, visitDate: dateFilter };
    const expenseWhere = { catId, ...recordVisibility, expenseDate: dateFilter };

    const [logs, visits, expenses, healthTotal, visitTotal, expenseTotal] = await Promise.all([
      type === "all" || type === "health_log" ? prisma.catHealthLog.findMany({ where: healthWhere, orderBy: { recordedAt: "desc" }, take }) : [],
      type === "all" || type === "medical_visit" ? prisma.catMedicalVisit.findMany({ where: visitWhere, orderBy: { visitDate: "desc" }, include: { _count: { select: { attachments: true } } }, take }) : [],
      type === "all" || type === "expense" ? prisma.catExpense.findMany({ where: expenseWhere, orderBy: { expenseDate: "desc" }, take }) : [],
      type === "all" || type === "health_log" ? prisma.catHealthLog.count({ where: healthWhere }) : 0,
      type === "all" || type === "medical_visit" ? prisma.catMedicalVisit.count({ where: visitWhere }) : 0,
      type === "all" || type === "expense" ? prisma.catExpense.count({ where: expenseWhere }) : 0,
    ]);

    const items = [
      ...logs.map((log) => ({ itemType: "health_log", id: log.id, logType: log.logType, title: log.title, eventAt: log.recordedAt, summary: log.valueNumeric !== null && log.valueNumeric !== undefined ? `${log.valueNumeric}${log.valueUnit ?? ""}` : log.memo, collaboration: collaborationMeta({ record: log, viewerId: ownerId, accessRole: role }) })),
      ...visits.map((visit) => ({ itemType: "medical_visit", id: visit.id, eventAt: visit.visitDate, title: `${visit.hospitalName} 방문`, summary: visit.visitReason ?? visit.diagnosis, hospitalName: visit.hospitalName, attachmentCount: visit._count.attachments, collaboration: collaborationMeta({ record: visit, viewerId: ownerId, accessRole: role }) })),
      ...expenses.map((expense) => ({ itemType: "expense", id: expense.id, eventAt: expense.expenseDate, title: `${expense.expenseCategory} 지출`, summary: expense.vendorName ?? expense.memo, expenseCategory: expense.expenseCategory, amount: expense.amount, collaboration: collaborationMeta({ record: expense, viewerId: ownerId, accessRole: role }) })),
    ].sort((a, b) => new Date(b.eventAt).getTime() - new Date(a.eventAt).getTime());

    ok(res, { items: items.slice(skip, skip + pageSize), page, pageSize, total: healthTotal + visitTotal + expenseTotal, type });
  }),
);

appRoutes.get(
  "/cats/:catId/health-logs",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    const { role } = await catAccessContext(ownerId, catId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const where = { catId, ...sensitiveRecordWhere(role, ownerId), logType: typeof req.query.type === "string" ? req.query.type : undefined };
    const [items, total] = await Promise.all([
      prisma.catHealthLog.findMany({ where, orderBy: { recordedAt: "desc" }, skip, take: pageSize }),
      prisma.catHealthLog.count({ where }),
    ]);
    // 건강 로그 목록의 작성자 정보를 recordResponse에 함께 넘깁니다.
    const users = await loadCatUserDirectory(catId, items.map((item) => item.createdBy));
    ok(res, { items: items.map((item) => recordResponse(item, ownerId, role, users)), page, pageSize, total });
  }),
);

appRoutes.post(
  "/cats/:catId/health-logs",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatWriteAccess(ownerId, catId);
    const { role } = await catAccessContext(ownerId, catId);
    const log = await prisma.catHealthLog.create({
      data: {
        catId,
        logType: requireString(req.body.logType, "logType"),
        title: typeof req.body.title === "string" ? req.body.title : undefined,
        recordedAt: optionalDate(req.body.recordedAt) ?? new Date(),
        valueNumeric: optionalNumber(req.body.valueNumeric),
        valueUnit: typeof req.body.valueUnit === "string" ? req.body.valueUnit : undefined,
        memo: typeof req.body.memo === "string" ? req.body.memo : undefined,
        metadata: req.body.metadata === undefined ? Prisma.JsonNull : req.body.metadata,
        isSensitive: normalizeSensitiveFlag(req.body),
        createdBy: ownerId,
      },
    });
    const users = await loadCatUserDirectory(catId, [log.createdBy]);
    ok(res, recordResponse(log, ownerId, role, users), 201);
  }),
);

appRoutes.get(
  "/cat-health-logs/:logId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const log = await requireCatHealthLogAccess(ownerId, parseId(req.params.logId, "logId"));
    const { role } = await catAccessContext(ownerId, log.catId);
    const users = await loadCatUserDirectory(log.catId, [log.createdBy]);
    ok(res, recordResponse(log, ownerId, role, users));
  }),
);

appRoutes.patch(
  "/cat-health-logs/:logId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const logId = parseId(req.params.logId, "logId");
    const existing = await requireCatHealthLogWriteAccess(ownerId, logId);
    const { role } = await catAccessContext(ownerId, existing.catId);
    const log = await prisma.catHealthLog.update({
      where: { id: logId },
      data: {
        logType: typeof req.body.logType === "string" ? req.body.logType : undefined,
        title: typeof req.body.title === "string" ? req.body.title : undefined,
        recordedAt: optionalDate(req.body.recordedAt),
        valueNumeric: optionalNumber(req.body.valueNumeric),
        valueUnit: typeof req.body.valueUnit === "string" ? req.body.valueUnit : undefined,
        memo: typeof req.body.memo === "string" ? req.body.memo : undefined,
        metadata: req.body.metadata === undefined ? undefined : req.body.metadata,
        isSensitive: req.body.isSensitive === undefined ? undefined : normalizeSensitiveFlag(req.body),
      },
    });
    const users = await loadCatUserDirectory(existing.catId, [log.createdBy]);
    ok(res, recordResponse(log, ownerId, role, users));
  }),
);

appRoutes.delete(
  "/cat-health-logs/:logId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const logId = parseId(req.params.logId, "logId");
    await requireCatHealthLogWriteAccess(ownerId, logId);
    await prisma.catHealthLog.delete({ where: { id: logId } });
    ok(res, { deleted: true });
  }),
);

appRoutes.get(
  "/cats/:catId/medical-visits",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    const { role } = await catAccessContext(ownerId, catId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const [items, total] = await Promise.all([
      prisma.catMedicalVisit.findMany({ where: { catId, ...sensitiveRecordWhere(role, ownerId) }, orderBy: { visitDate: "desc" }, include: { attachments: { orderBy: { createdAt: "desc" } } }, skip, take: pageSize }),
      prisma.catMedicalVisit.count({ where: { catId, ...sensitiveRecordWhere(role, ownerId) } }),
    ]);
    // 병원 방문 목록의 작성자 정보를 recordResponse에 함께 넘깁니다.
    const users = await loadCatUserDirectory(catId, items.map((item) => item.createdBy));
    ok(res, { items: items.map((item) => recordResponse(item, ownerId, role, users)), page, pageSize, total });
  }),
);

appRoutes.post(
  "/cats/:catId/medical-visits",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatWriteAccess(ownerId, catId);
    // 고양이 병원 방문과 선택적 연결 지출을 같이 저장해 방문-비용 참조가 중간에 끊기지 않게 합니다.
    const result = await prisma.$transaction(async (tx) => {
      const visit = await tx.catMedicalVisit.create({
        data: {
          catId,
          hospitalName: requireString(req.body.hospitalName, "hospitalName"),
          veterinarianName: typeof req.body.veterinarianName === "string" ? req.body.veterinarianName : undefined,
          visitDate: optionalDate(req.body.visitDate) ?? new Date(),
          visitReason: typeof req.body.visitReason === "string" ? req.body.visitReason : undefined,
          symptoms: typeof req.body.symptoms === "string" ? req.body.symptoms : undefined,
          diagnosis: typeof req.body.diagnosis === "string" ? req.body.diagnosis : undefined,
          treatment: typeof req.body.treatment === "string" ? req.body.treatment : undefined,
          prescribedItems: typeof req.body.prescribedItems === "string" ? req.body.prescribedItems : undefined,
          followUpDate: optionalDate(req.body.followUpDate),
          notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
          isSensitive: normalizeSensitiveFlag(req.body),
          createdBy: ownerId,
        },
      });
      let expenseId: bigint | null = null;
      if (req.body.expense?.create === true) {
        const expense = await tx.catExpense.create({
          data: {
            catId,
            medicalVisitId: visit.id,
            expenseCategory: "hospital",
            amount: Number(req.body.expense.amount ?? 0),
            expenseDate: optionalDate(req.body.expense.expenseDate) ?? new Date(),
            vendorName: typeof req.body.expense.vendorName === "string" ? req.body.expense.vendorName : req.body.hospitalName,
            memo: typeof req.body.expense.memo === "string" ? req.body.expense.memo : undefined,
            isSensitive: visit.isSensitive,
            createdBy: ownerId,
          },
        });
        expenseId = expense.id;
        await recalculateCatCostForecasts(tx, catId);
      }
      return { id: visit.id, expenseId };
    });
    ok(res, result, 201);
  }),
);

appRoutes.get(
  "/cat-medical-visits/:visitId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const visitId = parseId(req.params.visitId, "visitId");
    await requireCatMedicalVisitAccess(ownerId, visitId);
    const visit = await prisma.catMedicalVisit.findUnique({ where: { id: visitId }, include: { attachments: { orderBy: { createdAt: "desc" } } } });
    if (!visit) throw new HttpError(404, "NOT_FOUND", "medical visit not found");
    const { role } = await catAccessContext(ownerId, visit.catId);
    const users = await loadCatUserDirectory(visit.catId, [visit.createdBy]);
    ok(res, recordResponse(visit, ownerId, role, users));
  }),
);

appRoutes.get(
  "/cat-medical-visits/:visitId/attachments",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const visitId = parseId(req.params.visitId, "visitId");
    await requireCatMedicalVisitAccess(ownerId, visitId);
    const attachments = await prisma.catMedicalVisitAttachment.findMany({ where: { medicalVisitId: visitId }, orderBy: { createdAt: "desc" } });
    ok(res, attachments);
  }),
);

appRoutes.post(
  "/cat-medical-visits/:visitId/attachments",
  catAttachmentUpload.single("file"),
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const visitId = parseId(req.params.visitId, "visitId");
    await requireCatMedicalVisitWriteAccess(ownerId, visitId);
    if (!req.file) throw new HttpError(400, "VALIDATION_ERROR", "file is required");
    const fileUrl = `cat-medical-visits/${req.file.filename}`;
    const attachment = await prisma.catMedicalVisitAttachment.create({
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
  "/cat-attachments/:attachmentId/download",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const attachmentId = parseId(req.params.attachmentId, "attachmentId");
    const attachment = await requireCatAttachmentAccess(ownerId, attachmentId);
    const absolutePath = resolveUploadPath(attachment.fileUrl);
    if (!fs.existsSync(absolutePath)) throw new HttpError(404, "NOT_FOUND", "attachment file not found");
    res.download(absolutePath, attachment.originalFilename ?? path.basename(attachment.fileUrl));
  }),
);

appRoutes.delete(
  "/cat-attachments/:attachmentId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const attachmentId = parseId(req.params.attachmentId, "attachmentId");
    const attachment = await requireCatAttachmentWriteAccess(ownerId, attachmentId);
    await prisma.catMedicalVisitAttachment.delete({ where: { id: attachmentId } });
    await deleteAttachmentFile(attachment.fileUrl);
    ok(res, { deleted: true });
  }),
);

appRoutes.patch(
  "/cat-medical-visits/:visitId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const visitId = parseId(req.params.visitId, "visitId");
    const existing = await requireCatMedicalVisitWriteAccess(ownerId, visitId);
    const { role } = await catAccessContext(ownerId, existing.catId);
    const visit = await prisma.catMedicalVisit.update({
      where: { id: visitId },
      data: {
        hospitalName: typeof req.body.hospitalName === "string" ? req.body.hospitalName : undefined,
        veterinarianName: typeof req.body.veterinarianName === "string" ? req.body.veterinarianName : undefined,
        visitDate: optionalDate(req.body.visitDate),
        visitReason: typeof req.body.visitReason === "string" ? req.body.visitReason : undefined,
        symptoms: typeof req.body.symptoms === "string" ? req.body.symptoms : undefined,
        diagnosis: typeof req.body.diagnosis === "string" ? req.body.diagnosis : undefined,
        treatment: typeof req.body.treatment === "string" ? req.body.treatment : undefined,
        prescribedItems: typeof req.body.prescribedItems === "string" ? req.body.prescribedItems : undefined,
        followUpDate: optionalDate(req.body.followUpDate),
        notes: typeof req.body.notes === "string" ? req.body.notes : undefined,
        isSensitive: req.body.isSensitive === undefined ? undefined : normalizeSensitiveFlag(req.body),
      },
    });
    const users = await loadCatUserDirectory(existing.catId, [visit.createdBy]);
    ok(res, recordResponse(visit, ownerId, role, users));
  }),
);

appRoutes.delete(
  "/cat-medical-visits/:visitId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const visitId = parseId(req.params.visitId, "visitId");
    const existing = await requireCatMedicalVisitWriteAccess(ownerId, visitId);
    const attachments = await prisma.catMedicalVisitAttachment.findMany({ where: { medicalVisitId: visitId } });
    await prisma.$transaction(async (tx) => {
      await tx.catExpense.updateMany({ where: { medicalVisitId: visitId }, data: { medicalVisitId: null } });
      await tx.catMedicalVisit.delete({ where: { id: visitId } });
      await recalculateCatCostForecasts(tx, existing.catId);
    });
    await Promise.all(attachments.map((a) => deleteAttachmentFile(a.fileUrl)));
    ok(res, { deleted: true });
  }),
);

appRoutes.get(
  "/cats/:catId/expenses",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    const { role } = await catAccessContext(ownerId, catId);
    const { page, pageSize, skip } = parsePaging(req as AuthedRequest);
    const where = {
      catId,
      ...sensitiveRecordWhere(role, ownerId),
      expenseCategory: typeof req.query.category === "string" ? req.query.category : undefined,
      expenseDate: { gte: typeof req.query.from === "string" ? new Date(req.query.from) : undefined, lte: typeof req.query.to === "string" ? new Date(req.query.to) : undefined },
    };
    const [items, total] = await Promise.all([
      prisma.catExpense.findMany({ where, orderBy: { expenseDate: "desc" }, skip, take: pageSize }),
      prisma.catExpense.count({ where }),
    ]);
    // 지출 목록의 작성자 정보를 recordResponse에 함께 넘깁니다.
    const users = await loadCatUserDirectory(catId, items.map((item) => item.createdBy));
    ok(res, { items: items.map((item) => recordResponse(item, ownerId, role, users)), page, pageSize, total });
  }),
);

appRoutes.post(
  "/cats/:catId/expenses",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatWriteAccess(ownerId, catId);
    const { role } = await catAccessContext(ownerId, catId);
    const expense = await prisma.catExpense.create({
      data: {
        catId,
        medicalVisitId: req.body.medicalVisitId ? BigInt(req.body.medicalVisitId) : undefined,
        expenseCategory: requireString(req.body.expenseCategory, "expenseCategory"),
        amount: Number(req.body.amount),
        expenseDate: optionalDate(req.body.expenseDate) ?? new Date(),
        vendorName: typeof req.body.vendorName === "string" ? req.body.vendorName : undefined,
        memo: typeof req.body.memo === "string" ? req.body.memo : undefined,
        isSensitive: normalizeSensitiveFlag(req.body),
        createdBy: ownerId,
      },
    });
    await recalculateCatCostForecasts(prisma, catId);
    const users = await loadCatUserDirectory(catId, [expense.createdBy]);
    ok(res, recordResponse(expense, ownerId, role, users), 201);
  }),
);

appRoutes.get(
  "/cats/:catId/expenses/summary",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatAccess(ownerId, catId);
    const { role } = await catAccessContext(ownerId, catId);
    const year = Number(req.query.year ?? new Date().getFullYear());
    const month = Number(req.query.month ?? new Date().getMonth() + 1);
    const start = new Date(year, month - 1, 1);
    const end = new Date(year, month, 0);
    const expenses = await prisma.catExpense.findMany({ where: { catId, ...sensitiveRecordWhere(role, ownerId), expenseDate: { gte: start, lte: end } } });
    const byCategory = Object.values(
      expenses.reduce<Record<string, { category: string; amount: number }>>((acc, e) => {
        acc[e.expenseCategory] ??= { category: e.expenseCategory, amount: 0 };
        acc[e.expenseCategory].amount += Number(e.amount);
        return acc;
      }, {}),
    );
    ok(res, { totalAmount: byCategory.reduce((sum, item) => sum + item.amount, 0), byCategory });
  }),
);

appRoutes.get(
  "/cats/:catId/expenses/stats",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const catId = parseId(req.params.catId, "catId");
    await requireCatAccess(ownerId, catId);
    const { role } = await catAccessContext(ownerId, catId);
    const now = new Date();
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const weekStart = new Date(todayStart);
    weekStart.setDate(weekStart.getDate() - now.getDay());
    const monthStart = new Date(now.getFullYear(), now.getMonth(), 1);
    const threeMonthsAgo = new Date(now.getFullYear(), now.getMonth() - 2, 1);
    const expenses = await prisma.catExpense.findMany({
      where: { catId, ...sensitiveRecordWhere(role, ownerId), expenseDate: { gte: threeMonthsAgo } },
    });
    // 통계 카드 여러 곳에서 같은 합계 계산을 사용하므로 금액 합산을 작은 헬퍼로 고정합니다.
    const sumAmount = (exps: typeof expenses) => exps.reduce((s, e) => s + Number(e.amount), 0);
    // 오늘, 이번 주, 이번 달 합계는 고양이 지출 요약 카드에 그대로 대응됩니다.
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
  "/cat-expenses/:expenseId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const expense = await requireCatExpenseAccess(ownerId, parseId(req.params.expenseId, "expenseId"));
    const { role } = await catAccessContext(ownerId, expense.catId);
    const users = await loadCatUserDirectory(expense.catId, [expense.createdBy]);
    ok(res, recordResponse(expense, ownerId, role, users));
  }),
);

appRoutes.patch(
  "/cat-expenses/:expenseId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const expenseId = parseId(req.params.expenseId, "expenseId");
    const existing = await requireCatExpenseWriteAccess(ownerId, expenseId);
    const { role } = await catAccessContext(ownerId, existing.catId);
    const expense = await prisma.catExpense.update({
      where: { id: expenseId },
      data: {
        expenseCategory: typeof req.body.expenseCategory === "string" ? req.body.expenseCategory : undefined,
        amount: req.body.amount !== undefined ? Number(req.body.amount) : undefined,
        expenseDate: optionalDate(req.body.expenseDate),
        vendorName: typeof req.body.vendorName === "string" ? req.body.vendorName : undefined,
        memo: typeof req.body.memo === "string" ? req.body.memo : undefined,
        isSensitive: req.body.isSensitive === undefined ? undefined : normalizeSensitiveFlag(req.body),
      },
    });
    await recalculateCatCostForecasts(prisma, existing.catId);
    const users = await loadCatUserDirectory(existing.catId, [expense.createdBy]);
    ok(res, recordResponse(expense, ownerId, role, users));
  }),
);

appRoutes.delete(
  "/cat-expenses/:expenseId",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const expenseId = parseId(req.params.expenseId, "expenseId");
    const existing = await requireCatExpenseWriteAccess(ownerId, expenseId);
    await prisma.catExpense.delete({ where: { id: expenseId } });
    await recalculateCatCostForecasts(prisma, existing.catId);
    ok(res, { deleted: true });
  }),
);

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
