import { Router } from "express";
import { Prisma } from "@prisma/client";
import fs from "node:fs";
import { promises as fsp } from "node:fs";
import path from "node:path";
import { randomUUID } from "node:crypto";
import multer from "multer";
import { AuthedRequest, requireAuth } from "../../auth.js";
import {
  decorateCareSchedule,
  generateDefaultCareSchedules,
  generateDefaultCatCareSchedules,
} from "../../domain/carePlan.js";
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
} from "../../domain/collaboration.js";
import {
  latestForecasts,
  latestCatForecasts,
  recalculateCostForecasts,
  recalculateCatCostForecasts,
} from "../../domain/costForecast.js";
import { buildVisitReport, buildCatVisitReport, visitReportNotice } from "../../domain/visitReport.js";
import {
  asyncHandler,
  HttpError,
  ok,
  optionalDate,
  optionalNumber,
  parseId,
  requireString,
} from "../../http.js";
import { prisma } from "../../prisma.js";

// 기능별 라우터가 공유하는 권한, 변환, 업로드, 반복 일정 헬퍼를 모은 파일입니다.
// REST 경로와 응답 JSON은 각 라우터에 두고, 중복되면 위험한 공통 정책만 이 파일에서 관리합니다.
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

// 기능별 라우터가 기존 appRoutes.ts의 헬퍼를 같은 의미로 재사용할 수 있게 묶은 의존성 객체입니다.
// 라우터 파일은 이 객체를 구조 분해해 원래 라우트 본문과 주석을 최대한 그대로 유지합니다.
export const appRouteDeps = {
  Prisma,
  prisma,
  asyncHandler,
  HttpError,
  ok,
  optionalDate,
  optionalNumber,
  parseId,
  requireString,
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
};

export type AppRouteDeps = typeof appRouteDeps;
