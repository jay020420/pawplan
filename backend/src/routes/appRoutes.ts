// 이 파일은 PawPlan 앱의 주요 데이터 API를 한곳에 모아둔 라우트 계층입니다.
// 반려견, 보호자, 기록, 일정, 리포트, 가족 협업 데이터를 HTTP 요청 단위로 읽고 씁니다.
// 권한과 민감 기록 노출 규칙이 함께 얽혀 있으므로 새 엔드포인트를 추가할 때는 협업 도메인 규칙도 같이 확인해야 합니다.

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
  recalculateCostForecasts,
} from "../domain/costForecast.js";
import { buildVisitReport, visitReportNotice } from "../domain/visitReport.js";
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

// 인증 미들웨어가 넣어 둔 사용자 ID를 라우트 내부에서 짧게 꺼내 쓰는 헬퍼입니다.
// 모든 앱 API는 requireAuth 이후에 실행되므로 여기서는 요청자가 존재한다고 가정합니다.
function userId(req: AuthedRequest) {
  return req.userId;
}

// 반려견 데이터를 읽을 수 있는지 확인합니다.
// 주 보호자이거나 활성 가족 멤버이면 조회를 허용하고, 아니면 존재하지 않는 것처럼 404를 돌려줍니다.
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

// 가족 멤버 관리처럼 소유자 권한이 필요한 작업에서 사용합니다.
// primaryOwner 또는 owner 역할 멤버만 통과시켜 역할 변경 권한이 넓어지지 않게 합니다.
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

// 기록 생성과 수정처럼 쓰기 권한이 필요한 작업에서 사용합니다.
// viewer는 읽기만 가능하고, owner와 editor만 실제 데이터 변경을 수행할 수 있습니다.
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

// 현재 사용자가 특정 반려견에 대해 어떤 역할인지 계산합니다.
// 이 값은 민감 기록 필터링과 UI에 내려줄 collaboration 메타데이터의 기준이 됩니다.
async function dogAccessRole(userId: bigint, dog: { id: bigint; primaryOwnerId: bigint }) {
  if (dog.primaryOwnerId === userId) return "owner";
  const membership = await prisma.dogMembership.findFirst({
    where: { dogId: dog.id, userId, status: "active" },
    select: { role: true },
  });
  return (membership?.role as AccessRole | undefined) ?? null;
}

// 읽기 권한 검증과 역할 계산을 한 번에 수행하는 공통 진입점입니다.
// 라우트마다 같은 접근 검사를 반복하지 않도록 반려견과 역할을 함께 반환합니다.
async function dogAccessContext(viewerId: bigint, dogId: bigint) {
  const dog = await requireDogAccess(viewerId, dogId);
  const role = await dogAccessRole(viewerId, dog);
  return { dog, role };
}

// 기록 작성자나 담당자 정보를 화면에 표시하기 위해 가족 구성원 사전을 만듭니다.
// 기록에 남아 있지만 현재 멤버 목록에 없는 사용자도 extraUserIds로 보강해 이름이 비지 않게 합니다.
async function loadDogUserDirectory(dogId: bigint, extraUserIds: Array<bigint | null | undefined> = []) {
  const memberships = await prisma.dogMembership.findMany({
    where: { dogId, status: "active" },
    include: { user: { select: userSummarySelect } },
  });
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

// 일정 담당자로 지정할 수 있는 사용자인지 확인합니다.
// 빈 값은 담당자 해제로 처리하고, 값이 있으면 해당 반려견의 활성 가족 구성원이어야 합니다.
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

// 가족 멤버 역할 입력값을 서버가 허용하는 세 가지 값으로 제한합니다.
// 잘못된 문자열이 데이터베이스에 들어가면 권한 판단 전체가 흔들리므로 라우트 입구에서 막습니다.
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

// 멤버십 자체를 수정하거나 제거할 때 해당 멤버십이 속한 반려견의 owner인지 확인합니다.
// membershipId만으로 접근하면 다른 반려견의 가족 관계를 건드릴 수 있으므로 dogId 기준 권한 검사를 한 번 더 수행합니다.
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

// 돌봄 일정 단건을 읽을 수 있는지 확인합니다.
// 일정은 반려견에 종속된 데이터이므로 scheduleId를 dogId로 환원한 뒤 반려견 읽기 권한을 적용합니다.
async function requireScheduleAccess(ownerId: bigint, scheduleId: bigint) {
  const schedule = await prisma.careSchedule.findUnique({
    where: { id: scheduleId },
  });
  if (!schedule) throw new HttpError(404, "NOT_FOUND", "schedule not found");
  await requireDogAccess(ownerId, schedule.dogId);
  return schedule;
}

// 돌봄 일정 수정, 완료, 건너뛰기처럼 상태를 바꾸는 작업에서 사용하는 권한 검사입니다.
// viewer가 일정 상태를 바꾸지 못하도록 반려견 쓰기 권한까지 확인합니다.
async function requireScheduleWriteAccess(ownerId: bigint, scheduleId: bigint) {
  const schedule = await prisma.careSchedule.findUnique({
    where: { id: scheduleId },
  });
  if (!schedule) throw new HttpError(404, "NOT_FOUND", "schedule not found");
  await requireDogWriteAccess(ownerId, schedule.dogId);
  return schedule;
}

// 질환 단건 접근 권한을 확인합니다.
// 현재 질환 목록 API는 민감 필터를 목록 조회에서 적용하지만, 단건 접근도 같은 반려견 권한을 먼저 통과해야 합니다.
async function requireConditionAccess(ownerId: bigint, conditionId: bigint) {
  const condition = await prisma.dogCondition.findUnique({
    where: { id: conditionId },
  });
  if (!condition) throw new HttpError(404, "NOT_FOUND", "condition not found");
  await requireDogAccess(ownerId, condition.dogId);
  return condition;
}

// 질환 생성 이후 수정/삭제 작업에서 쓰는 권한 검사입니다.
// 질환 정보는 비용 예측과 건강 리포트에 영향을 주므로 쓰기 권한 없는 가족 구성원은 변경할 수 없습니다.
async function requireConditionWriteAccess(ownerId: bigint, conditionId: bigint) {
  const condition = await prisma.dogCondition.findUnique({
    where: { id: conditionId },
  });
  if (!condition) throw new HttpError(404, "NOT_FOUND", "condition not found");
  await requireDogWriteAccess(ownerId, condition.dogId);
  return condition;
}

// 복약 단건 접근 권한을 확인합니다.
// 약 정보는 민감할 수 있으므로 라우트가 필요할 때 이 함수를 통해 반려견 접근권한을 먼저 검증합니다.
async function requireMedicationAccess(ownerId: bigint, medicationId: bigint) {
  const medication = await prisma.dogMedication.findUnique({
    where: { id: medicationId },
  });
  if (!medication)
    throw new HttpError(404, "NOT_FOUND", "medication not found");
  await requireDogAccess(ownerId, medication.dogId);
  return medication;
}

// 복약 수정과 삭제를 위한 권한 검사입니다.
// medicationId에서 dogId를 찾고, 해당 반려견에 대한 owner/editor 권한을 요구합니다.
async function requireMedicationWriteAccess(ownerId: bigint, medicationId: bigint) {
  const medication = await prisma.dogMedication.findUnique({
    where: { id: medicationId },
  });
  if (!medication)
    throw new HttpError(404, "NOT_FOUND", "medication not found");
  await requireDogWriteAccess(ownerId, medication.dogId);
  return medication;
}

// PATCH 요청에서 날짜 필드를 구분해서 처리합니다.
// 필드가 없으면 변경하지 않고, null 또는 빈 문자열이면 날짜를 비우며, 값이 있으면 Date로 검증합니다.
function patchOptionalDate(body: Record<string, unknown>, key: string) {
  if (!Object.prototype.hasOwnProperty.call(body, key)) return undefined;
  const value = body[key];
  if (value === null || value === "") return null;
  return optionalDate(value);
}

// 반복 일정의 다음 날짜를 만들 때 사용하는 날짜 더하기 헬퍼입니다.
// 라우트 파일 내부에서는 시간대 보정이 아니라 기존 dueDate에서 반복 주기만 이동하는 용도입니다.
function addDays(base: Date, days: number) {
  return new Date(base.getTime() + days * 24 * 60 * 60 * 1000);
}

// 첨부 파일 타입 입력값을 허용 목록으로 제한합니다.
// 알 수 없는 타입은 거부하지 않고 other로 낮춰 저장해 업로드 흐름을 막지 않습니다.
function normalizeAttachmentType(value: unknown) {
  if (typeof value !== "string" || !attachmentFileTypes.has(value)) {
    return "other";
  }
  return value;
}

// DB에 저장된 상대 파일 경로를 실제 업로드 루트 아래의 절대 경로로 변환합니다.
// 경로 조작 문자열이 들어와도 uploadRoot 밖으로 빠져나가지 못하게 방어합니다.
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

// 첨부 파일 삭제 시 실제 파일 시스템에서도 파일을 제거합니다.
// 이미 파일이 없어진 ENOENT 상황은 삭제 완료와 같은 상태로 보고 무시합니다.
async function deleteAttachmentFile(fileUrl: string) {
  try {
    await fsp.unlink(resolveUploadPath(fileUrl));
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
  }
}

// 완료 또는 건너뛰기 처리된 반복 일정의 다음 회차를 생성합니다.
// 기존 일정의 타입, 제목, 담당자, 알림 설정을 그대로 이어받아 반복 관리 흐름이 끊기지 않게 합니다.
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

// 건강 로그 단건 조회 권한을 확인합니다.
// 민감 건강 로그는 owner/editor 또는 작성자만 볼 수 있도록 단건 경로에서도 같은 규칙을 적용합니다.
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

// 건강 로그 수정/삭제 권한을 확인합니다.
// 민감 여부와 관계없이 데이터 변경은 반려견 쓰기 권한이 있는 사용자만 수행할 수 있습니다.
async function requireHealthLogWriteAccess(ownerId: bigint, logId: bigint) {
  const log = await prisma.healthLog.findUnique({ where: { id: logId } });
  if (!log) throw new HttpError(404, "NOT_FOUND", "health log not found");
  await requireDogWriteAccess(ownerId, log.dogId);
  return log;
}

// 병원 방문 기록 단건 조회 권한을 확인합니다.
// 민감 방문 기록이 URL 직접 접근으로 노출되지 않도록 작성자/역할 규칙을 재검사합니다.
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

// 병원 방문 기록 수정/삭제 권한을 확인합니다.
// 방문 기록은 첨부와 비용 연결까지 영향을 주므로 owner/editor 권한이 필요합니다.
async function requireMedicalVisitWriteAccess(ownerId: bigint, visitId: bigint) {
  const visit = await prisma.medicalVisit.findUnique({
    where: { id: visitId },
  });
  if (!visit) throw new HttpError(404, "NOT_FOUND", "medical visit not found");
  await requireDogWriteAccess(ownerId, visit.dogId);
  return visit;
}

// 첨부 파일 조회 권한을 확인합니다.
// 파일 자체에는 dogId가 없으므로 연결된 병원 방문 기록을 통해 반려견 접근 권한을 확인합니다.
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

// 첨부 파일 업로드/삭제 권한을 확인합니다.
// 파일 변경은 병원 방문 기록 변경과 같은 수준의 쓰기 권한으로 다룹니다.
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

// 비용 기록 단건 조회 권한을 확인합니다.
// 민감 비용은 목록뿐 아니라 상세 URL에서도 동일하게 숨겨야 하므로 canViewSensitiveRecord를 적용합니다.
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

// 비용 기록 수정/삭제 권한을 확인합니다.
// 비용 변경은 예측 결과를 바꾸므로 반려견 쓰기 권한이 있는 사용자만 허용합니다.
async function requireExpenseWriteAccess(ownerId: bigint, expenseId: bigint) {
  const expense = await prisma.expense.findUnique({ where: { id: expenseId } });
  if (!expense) throw new HttpError(404, "NOT_FOUND", "expense not found");
  await requireDogWriteAccess(ownerId, expense.dogId);
  return expense;
}

// 목록 API의 page와 pageSize를 정규화합니다.
// pageSize는 최대 100으로 제한해 한 번의 요청이 너무 큰 DB 조회가 되지 않게 합니다.
function parsePaging(req: AuthedRequest) {
  const page = Math.max(1, Number(req.query.page ?? 1));
  const pageSize = Math.min(100, Math.max(1, Number(req.query.pageSize ?? 20)));
  return { page, pageSize, skip: (page - 1) * pageSize };
}

// 타임라인 API에서 허용하는 기록 타입 필터를 정규화합니다.
// 알 수 없는 값은 필터 없음으로 처리해 클라이언트 입력 오류가 서버 오류로 번지지 않게 합니다.
function timelineType(value: unknown) {
  if (value === "health" || value === "health_log") return "health_log";
  if (value === "visit" || value === "medical_visit") return "medical_visit";
  if (value === "expense") return "expense";
  return "all";
}

// Prisma JsonValue를 응답에 안전하게 실을 수 있는 일반 객체로 좁힙니다.
// null, 배열, 원시값은 메타데이터 객체가 아니므로 화면에서 바로 펼치지 않게 합니다.
function jsonRecord(value: Prisma.JsonValue | null | undefined) {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    return null;
  }
  return value as Prisma.JsonObject;
}

// 방문 리포트 모델을 모바일 앱이 바로 렌더링하기 쉬운 응답 형태로 바꿉니다.
// JSON 필드에 저장된 섹션 데이터를 펼치고, 리포트 본문과 고지 문구를 함께 내려줍니다.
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

// 건강 로그, 비용, 병원 방문처럼 공통 필드가 있는 기록을 표준 응답으로 변환합니다.
// 작성자, 민감 기록, 담당자 정보를 collaboration 블록에 묶어 클라이언트가 같은 방식으로 표시하게 합니다.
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

// 감사 로그가 현재 사용자에게 보여도 되는지 판단합니다.
// 민감 기록과 관련된 이벤트는 작성자나 owner/editor만 보게 해 viewer에게 간접 노출되지 않도록 합니다.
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

// 감사 로그 모델을 활동 피드 응답으로 변환합니다.
// actorLabel과 viewerIsActor를 함께 내려 UI가 내 활동과 가족 활동을 구분할 수 있게 합니다.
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

// 돌봄 일정 응답에 담당자와 작성자 메타데이터를 붙입니다.
// 일정 자체의 날짜/상태와 협업 정보를 분리해 모바일 화면이 역할별 표시를 안정적으로 처리하게 합니다.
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

// 비용 예측 row를 API 응답용 요약 객체로 바꿉니다.
// breakdown과 assumptions는 JSON 구조라서 화면이 설명, 신뢰도, 범위를 바로 읽을 수 있게 펼칩니다.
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

// 온보딩 전용 반려견 생성 API입니다.
// 첫 반려견을 만들면서 owner 멤버십, 초기 건강 정보, 기본 돌봄 일정, 비용 예측까지 한 트랜잭션 흐름으로 준비합니다.
appRoutes.post(
  "/onboarding/dogs",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogInput = req.body.dog ?? {};
    const baseDate = optionalDate(req.body.baseDate) ?? new Date();

    // 첫 반려견 생성은 여러 테이블을 한꺼번에 준비하므로 트랜잭션으로 묶습니다.
    // 중간 단계가 실패하면 반려견만 만들어지고 일정/예측이 없는 불완전한 온보딩 상태를 남기지 않습니다.
    const result = await prisma.$transaction(async (tx) => {
      // 사용자가 입력한 최소 프로필을 Dog 원본 레코드로 저장합니다.
      // 이후 기본 일정 생성과 비용 예측은 이 dog.id를 기준으로 같은 트랜잭션 안에서 이어집니다.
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
      // 온보딩을 수행한 사용자를 즉시 owner 멤버로 등록합니다.
      // 협업 권한 검사는 dog_memberships를 기준으로 동작하므로 첫 반려견도 같은 권한 경로를 타야 합니다.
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

      // 온보딩 요청에 초기 질환 목록이 포함된 경우 함께 저장합니다.
      // 현재 모바일 화면은 빈 목록을 보내지만, API는 초기 데이터 마이그레이션이나 확장 화면을 대비해 배열을 허용합니다.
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

      // 온보딩 요청에 초기 복약 목록이 포함된 경우 함께 저장합니다.
      // 복약 정보는 방문 리포트와 비용 예측 모두에 영향을 줄 수 있어 반려견 생성 시점부터 연결합니다.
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

      // 신규 반려견이 바로 사용할 수 있도록 기본 케어 일정과 첫 비용 예측을 생성합니다.
      // 응답에는 전체 예측 row가 아니라 화면 초기 요약에 필요한 숫자만 내려보냅니다.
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

// 온보딩 이후 추가 반려견을 등록하는 API입니다.
// 생성자에게 owner 멤버십을 즉시 부여해 이후 모든 반려견 단위 권한 검사와 같은 규칙을 타게 합니다.
appRoutes.post(
  "/dogs",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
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

// 현재 사용자가 접근할 수 있는 모든 반려견 목록을 반환합니다.
// 직접 소유한 반려견과 가족 멤버로 참여 중인 반려견을 함께 보여주는 앱 홈의 기본 데이터입니다.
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

// 반려견 상세 조회 API입니다.
// 단순 조회라도 가족 멤버 권한 검사를 거쳐 URL만 아는 사용자가 데이터를 볼 수 없게 합니다.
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

// 반려견 프로필 수정 API입니다.
// 프로필 값은 비용 예측과 돌봄 일정의 기준이 되므로 owner 권한만 허용하고 수정 후 예측을 다시 계산합니다.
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

// 반려견 삭제 전에 함께 지워질 데이터 규모를 보여주는 미리보기 API입니다.
// 삭제가 되돌리기 어려운 작업이므로 화면에서 기록 수와 첨부 용량을 먼저 안내할 수 있게 합니다.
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

// 반려견 삭제 API입니다.
// 데이터베이스 삭제 뒤 남아 있는 첨부 파일도 파일 시스템에서 제거해 저장소 찌꺼기가 남지 않게 합니다.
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

// 가족 멤버 목록 API입니다.
// 화면의 협업 패널과 담당자 선택지가 같은 활성 멤버 목록을 기준으로 움직이게 합니다.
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

// 가족 멤버 초대 또는 역할 갱신 API입니다.
// 이미 등록된 이메일이면 멤버십을 되살리거나 역할을 바꾸고, 새 멤버면 owner가 초대한 관계로 저장합니다.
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

// 가족 멤버십 역할 또는 상태를 수정하는 API입니다.
// owner가 자기 자신의 owner 권한을 제거하지 못하게 막아 반려견 데이터가 관리자 없는 상태가 되지 않게 합니다.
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

// 가족 멤버 제거 API입니다.
// 실제 row를 삭제하지 않고 removed 상태로 바꿔 과거 감사 로그와 작성자 추적을 유지합니다.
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

// 모바일 대시보드가 한 번에 그릴 수 있는 종합 데이터 API입니다.
// 일정, 최근 기록, 비용 예측, 가족 멤버, 활동 피드, 숨겨진 민감 기록 수를 역할에 맞춰 묶어 내려줍니다.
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
    // 대시보드는 여러 독립 데이터를 한 화면에 보여주므로 병렬 조회로 응답 시간을 줄입니다.
    // 각 조회는 같은 권한/민감 기록 정책을 사용해 화면 섹션 간 노출 범위가 달라지지 않게 합니다.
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
        // 오늘 탭에는 너무 먼 미래 일정까지 보여주지 않도록 월말까지만 가져옵니다.
        // 30일 지난 pending 일정은 지연 상태 확인이 필요하므로 함께 포함합니다.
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
        // 최근 건강 기록은 민감 기록 필터를 먼저 적용합니다.
        // viewer가 볼 수 없는 기록은 대시보드 요약에도 노출하지 않습니다.
        prisma.healthLog.findMany({
          where: { dogId, ...recordVisibility },
          orderBy: { recordedAt: "desc" },
          take: 5,
        }),
        // 월간 지출 요약은 현재 달 범위만 사용합니다.
        // 비용 예측 전체와 달리 대시보드 숫자는 사용자가 바로 확인하는 이번 달 현황입니다.
        prisma.expense.findMany({
          where: {
            dogId,
            ...recordVisibility,
            expenseDate: { gte: monthStart, lte: monthEnd },
          },
        }),
        latestForecasts(prisma, dogId),
        // 멤버 목록은 담당자 라벨과 협업 패널 양쪽에서 재사용됩니다.
        // userSummarySelect만 포함해 화면에 필요한 최소 사용자 정보만 내려보냅니다.
        prisma.dogMembership.findMany({
          where: { dogId, status: "active" },
          orderBy: [{ role: "asc" }, { createdAt: "asc" }],
          include: { user: { select: userSummarySelect } },
        }),
        // 감사 로그는 넉넉히 20개를 읽고 아래에서 민감 기록 노출 가능 여부를 다시 필터링합니다.
        // 일부 이벤트가 숨겨질 수 있으므로 최종 8개보다 크게 가져옵니다.
        prisma.recordAuditEvent.findMany({
          where: { dogId },
          orderBy: { createdAt: "desc" },
          take: 20,
          include: { actor: { select: userSummarySelect } },
        }),
        // owner/editor는 민감 기록을 볼 수 있으므로 숨김 개수를 계산할 필요가 없습니다.
        // viewer일 때만 테이블별 숨김 수를 세어 협업 패널에서 "가려진 기록"을 설명합니다.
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
    // 멤버 목록에서 사용자 디렉터리를 만들어 일정/기록 응답의 작성자와 담당자 라벨을 붙입니다.
    // 각 응답 함수가 DB를 다시 조회하지 않도록 한 번 만든 디렉터리를 공유합니다.
    const userDirectory = buildUserDirectory(
      members.map((membership) => membership.user),
    );
    // 감사 로그 중 현재 사용자가 볼 수 있는 이벤트만 남깁니다.
    // 민감 기록의 존재 자체가 간접 노출되지 않도록 metadata의 isSensitive 값까지 확인합니다.
    const recentActivity = rawActivity
      .filter((event) => auditEventVisible(event, ownerId, role))
      .slice(0, 8)
      .map((event) => auditEventResponse(event, ownerId));

    // 이번 달 지출을 카테고리별로 합산해 대시보드 요약에 맞는 간단한 배열로 변환합니다.
    // Decimal 값은 Number로 바꿔 모바일 JSON 직렬화와 합산 로직을 단순하게 만듭니다.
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

// 질환 목록 조회 API입니다.
// 민감 표시된 질환은 viewer에게 숨겨지며, 작성자 정보는 recordResponse에서 collaboration 메타데이터로 붙습니다.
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

// 질환 생성 API입니다.
// 새 질환은 비용 예측의 위험 요인에도 반영되므로 저장 직후 예측을 다시 계산하고 활동 로그를 남깁니다.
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

// 질환 수정 API입니다.
// 민감 여부가 바뀔 수 있으므로 감사 로그에도 새 공개 범위 정보를 함께 기록합니다.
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

// 질환 삭제 API입니다.
// 삭제된 질환은 비용 예측에서 빠져야 하므로 삭제 후 예측을 다시 계산합니다.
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

// 복약 목록 조회 API입니다.
// active=true 쿼리를 주면 현재 복용 중인 약만 보여주고, 민감 기록 필터는 역할에 따라 항상 적용합니다.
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

// 복약 생성 API입니다.
// 처방 정보는 건강 요약과 비용 예측의 근거가 되므로 작성자와 민감 여부를 함께 저장합니다.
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

// 복약 수정 API입니다.
// 복용 종료, 용량 변경, 민감 여부 변경 모두 가족 활동 피드에서 추적할 수 있게 감사 로그를 남깁니다.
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

// 복약 삭제 API입니다.
// 비용 예측과 건강 요약에서 해당 복약 정보가 빠지도록 삭제 후 예측을 다시 계산합니다.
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

// 기본 돌봄 일정을 다시 생성하는 API입니다.
// 온보딩 이후에도 사용자가 기준일을 바꿔 예방접종, 구충, 검진 같은 기본 일정을 보강할 수 있게 합니다.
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

// 돌봄 일정 목록 조회 API입니다.
// 상태와 날짜 범위로 필터링하고 담당자/작성자 메타데이터를 함께 붙여 가족 협업 화면에 맞춥니다.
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

// 수동 돌봄 일정 생성 API입니다.
// 사용자가 직접 만든 일정도 담당자와 감사 로그를 남겨 가족 피드에서 누가 무엇을 추가했는지 보이게 합니다.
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

// 돌봄 일정 단건 조회 API입니다.
// 상세 편집 화면이 열릴 때 현재 담당자와 협업 메타데이터를 함께 가져옵니다.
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

// 돌봄 일정 수정 API입니다.
// 반복 주기, 알림, 담당자를 바꿀 수 있으므로 기존 일정 ID를 유지한 채 협업 로그를 남깁니다.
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

// 돌봄 일정 삭제 API입니다.
// 일정 ID에서 반려견을 찾고 owner/editor 권한을 확인한 뒤 해당 일정 row만 제거합니다.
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

// 돌봄 일정 완료 API입니다.
// 반복 일정이면 현재 일정을 완료 처리한 뒤 다음 예정 일정을 자동으로 생성합니다.
appRoutes.post(
  "/care-schedules/:scheduleId/complete",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const scheduleId = parseId(req.params.scheduleId, "scheduleId");
    const existing = await requireScheduleWriteAccess(ownerId, scheduleId);
    const { role } = await dogAccessContext(ownerId, existing.dogId);
    if (existing.status !== "pending") {
      // 이미 완료되었거나 건너뛴 일정은 다시 완료 처리하지 않습니다.
      // 클라이언트가 중복 탭해도 현재 상태를 그대로 반환해 멱등적으로 동작하게 합니다.
      const users = await loadDogUserDirectory(existing.dogId, [
        existing.createdBy,
        existing.assignedTo,
      ]);
      ok(res, careScheduleResponse(existing, ownerId, role, users));
      return;
    }
    const completedAt = optionalDate(req.body.completedAt) ?? new Date();
    // 현재 일정을 완료 처리한 뒤 반복 주기가 있으면 다음 회차를 별도 row로 생성합니다.
    // 기존 row의 날짜를 바꾸지 않아 과거 완료 기록과 다음 예정 일을 분리해 추적할 수 있습니다.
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

// 돌봄 일정 건너뛰기 API입니다.
// 완료와 마찬가지로 반복 주기가 있으면 다음 일정을 만들되, 현재 일정은 skipped 상태로 남깁니다.
appRoutes.post(
  "/care-schedules/:scheduleId/skip",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const scheduleId = parseId(req.params.scheduleId, "scheduleId");
    const existing = await requireScheduleWriteAccess(ownerId, scheduleId);
    const { role } = await dogAccessContext(ownerId, existing.dogId);
    if (existing.status !== "pending") {
      // 이미 처리된 일정은 건너뛰기 요청도 상태를 바꾸지 않습니다.
      // 완료/건너뛰기 버튼의 중복 호출이 기록을 여러 번 만들지 않게 하는 방어 코드입니다.
      const users = await loadDogUserDirectory(existing.dogId, [
        existing.createdBy,
        existing.assignedTo,
      ]);
      ok(res, careScheduleResponse(existing, ownerId, role, users));
      return;
    }
    // 건너뛴 일정도 반복 주기가 있으면 다음 회차를 생성합니다.
    // 사용자가 이번 회차만 건너뛰고 장기 케어 루틴은 유지할 수 있게 하기 위한 처리입니다.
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

// 반려견 타임라인 API입니다.
// 건강 로그, 병원 방문, 비용 기록을 날짜순으로 합쳐 보여주며 민감 기록 필터를 각 기록 종류에 동일하게 적용합니다.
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
    // 각 기록 테이블이 서로 다른 날짜 컬럼을 쓰므로 공통 from/to 값을 테이블별 필터에 재사용합니다.
    // 빈 필터 객체는 Prisma가 조건 없음으로 해석해 전체 기간 조회와 같은 의미가 됩니다.
    const dateFilter = {
      ...(from ? { gte: from } : {}),
      ...(to ? { lte: to } : {}),
    };
    const recordVisibility = sensitiveRecordWhere(role, ownerId);
    const healthWhere = { dogId, ...recordVisibility, recordedAt: dateFilter };
    const visitWhere = { dogId, ...recordVisibility, visitDate: dateFilter };
    const expenseWhere = { dogId, ...recordVisibility, expenseDate: dateFilter };

    // 세 종류의 기록을 각각 조회한 뒤 애플리케이션 레벨에서 하나의 타임라인으로 합칩니다.
    // DB union을 쓰지 않는 대신 테이블별 권한 필터와 include 요구사항을 명확하게 유지합니다.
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
    // 타임라인 카드의 작성자/민감 기록 라벨을 붙이기 위해 등장한 createdBy만 모아 사용자 디렉터리를 만듭니다.
    // 같은 사용자가 여러 기록을 작성해도 디렉터리 조회는 한 번으로 충분합니다.
    const users = await loadDogUserDirectory(dogId, [
      ...logs.map((log) => log.createdBy),
      ...visits.map((visit) => visit.createdBy),
      ...expenses.map((expense) => expense.createdBy),
    ]);

    // 서로 다른 테이블 row를 같은 타임라인 카드 스키마로 변환합니다.
    // itemType을 함께 내려 모바일이 기록 종류별 아이콘과 상세 진입을 구분할 수 있게 합니다.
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

// 가족 활동 피드 API입니다.
// 감사 로그를 최신순으로 읽고, 민감 기록과 관련된 이벤트는 현재 역할에 맞춰 한 번 더 걸러서 내려줍니다.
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

// 건강 로그 목록 조회 API입니다.
// 페이지네이션과 타입 필터를 적용하고, viewer에게 보이면 안 되는 민감 로그는 쿼리 단계에서 제외합니다.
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

// 건강 로그 생성 API입니다.
// 체중, 컨디션, 메모 같은 짧은 기록을 저장하고 가족 활동 피드에 생성 이벤트를 남깁니다.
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

// 건강 로그 단건 조회 API입니다.
// 직접 URL 접근도 권한 검사를 거쳐 민감 기록이 우회 노출되지 않도록 합니다.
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

// 건강 로그 수정 API입니다.
// 로그 내용과 민감 여부가 바뀌면 기록 응답과 감사 로그 모두 최신 상태를 반영합니다.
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

// 건강 로그 삭제 API입니다.
// 삭제 사실도 활동 피드에 남겨 가족 구성원이 기록 변경 이력을 추적할 수 있게 합니다.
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

// 병원 방문 기록 목록 조회 API입니다.
// 첨부 파일 수와 작성자 메타데이터까지 함께 내려 방문 기록 카드가 별도 호출 없이 표시되게 합니다.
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

// 병원 방문 기록 생성 API입니다.
// 방문 정보는 비용 예측과 방문 리포트의 핵심 데이터라서 저장 뒤 예측 재계산과 감사 로그를 함께 수행합니다.
appRoutes.post(
  "/dogs/:dogId/medical-visits",
  asyncHandler(async (req, res) => {
    const ownerId = userId(req as AuthedRequest);
    const dogId = parseId(req.params.dogId, "dogId");
    await requireDogWriteAccess(ownerId, dogId);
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

// 병원 방문 기록 단건 조회 API입니다.
// 첨부 파일과 협업 메타데이터를 함께 내려 상세 화면이 추가 요청 없이 표시되게 합니다.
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

// 병원 방문 첨부 파일 목록 API입니다.
// 방문 기록 접근 권한을 먼저 확인해 민감 방문에 연결된 파일 목록도 보호합니다.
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

// 병원 방문 첨부 파일 업로드 API입니다.
// multer가 파일을 저장한 뒤 데이터베이스에는 상대 경로와 원본 파일 정보를 기록합니다.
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

// 첨부 파일 다운로드 API입니다.
// 파일 시스템 경로를 서버 내부 업로드 루트로 제한해 저장소 밖 파일을 내려주지 않도록 합니다.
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

// 첨부 파일 삭제 API입니다.
// 데이터베이스 row를 지운 뒤 실제 업로드 파일도 삭제해 사용자 삭제 동작과 저장소 상태를 맞춥니다.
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

// 병원 방문 기록 수정 API입니다.
// 진단, 처방, 후속 방문일, 민감 여부 변경을 반영하고 활동 피드에 수정 이력을 남깁니다.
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

// 병원 방문 기록 삭제 API입니다.
// 연결된 비용 기록은 유지하되 방문 연결만 끊고, 첨부 파일은 함께 삭제해 참조가 남지 않게 합니다.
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

// 비용 기록 목록 조회 API입니다.
// 카테고리와 날짜 범위를 기준으로 필터링하고, 민감 비용은 역할에 맞게 제외합니다.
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

// 비용 기록 생성 API입니다.
// 새 지출은 비용 예측의 핵심 입력이므로 저장 직후 예측을 다시 계산하고 가족 활동에 남깁니다.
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

// 월별 비용 요약 API입니다.
// 모바일 리포트 화면이 특정 월의 총액과 카테고리별 금액을 빠르게 보여줄 수 있게 집계합니다.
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

// 비용 기록 단건 조회 API입니다.
// 직접 접근 시에도 민감 기록 규칙을 적용해 목록에서 숨겨진 비용이 상세 URL로 노출되지 않게 합니다.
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

// 비용 기록 수정 API입니다.
// 금액이나 카테고리가 바뀌면 예측 결과가 달라지므로 수정 후 비용 예측을 다시 계산합니다.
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

// 비용 기록 삭제 API입니다.
// 예측 입력에서 빠진 변경을 반영하고 삭제 이벤트를 활동 피드에 남깁니다.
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

// 최신 비용 예측 조회 API입니다.
// 기본, 주의, 고위험 시나리오를 같은 응답 구조로 내려 모바일이 비교 카드로 표시할 수 있게 합니다.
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

// 비용 예측 재계산 API입니다.
// 사용자가 기록을 정리한 뒤 수동으로 최신 예측을 다시 만들 수 있게 하는 쓰기 작업입니다.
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

// 비용 예측 이력 조회 API입니다.
// 과거에 계산된 예측을 시간순으로 확인해 비용 전망이 어떻게 변했는지 볼 수 있게 합니다.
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

// 방문 리포트 생성 API입니다.
// 현재까지의 건강/복약/방문 기록을 모아 다음 진료 준비용 요약 리포트를 새로 만듭니다.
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

// 최신 방문 리포트 조회 API입니다.
// 대시보드와 리포트 탭에서 가장 최근 생성된 리포트를 빠르게 가져오는 읽기 경로입니다.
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

// 방문 리포트 목록 조회 API입니다.
// 같은 반려견에 대해 생성된 리포트 이력을 페이지 단위로 내려 과거 진료 준비 내용을 다시 확인하게 합니다.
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

// 방문 리포트 단건 조회 API입니다.
// 리포트 ID를 직접 열어도 해당 반려견 접근 권한을 확인한 뒤 상세 내용을 내려줍니다.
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
