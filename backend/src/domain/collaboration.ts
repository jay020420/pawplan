// 이 파일은 가족 협업 기능에서 권한, 작성자, 담당자, 민감 기록 노출 규칙을 다룹니다.
// 라우트가 직접 조건을 흩뿌리지 않도록 협업 관련 판단과 감사 로그 생성을 이곳에 모읍니다.
// owner, editor, viewer 역할이 실제 데이터 노출에 영향을 주므로 변경 시 회귀 테스트가 필요합니다.

import { Prisma, type PrismaClient } from "@prisma/client";

type Tx = Prisma.TransactionClient | PrismaClient;

export type AccessRole = "owner" | "editor" | "viewer" | null;

export type UserSummary = {
  id: bigint;
  email: string;
  name: string;
};

export type UserDirectory = Map<string, UserSummary>;

type CollaboratedRecord = {
  createdBy?: bigint | null;
  createdAt?: Date | null;
  updatedAt?: Date | null;
  isSensitive?: boolean | null;
};

export const userSummarySelect = {
  id: true,
  email: true,
  name: true,
} satisfies Prisma.UserSelect;

// Prisma 조회 결과를 userId 문자열로 빠르게 찾을 수 있는 사전으로 바꿉니다.
// JSON 응답을 만들 때 bigint를 직접 Map 키로 노출하지 않기 위해 문자열 키를 사용합니다.
export function buildUserDirectory(users: UserSummary[]) {
  const directory: UserDirectory = new Map();
  for (const user of users) {
    directory.set(user.id.toString(), user);
  }
  return directory;
}

// 작성자나 담당자 ID가 있을 때 사용자 사전에서 표시용 정보를 찾습니다.
// 사전에 없으면 null을 반환해 호출부가 안전하게 기본 라벨을 사용할 수 있게 합니다.
export function userFromDirectory(
  directory: UserDirectory | undefined,
  userId: bigint | null | undefined,
) {
  if (!userId) return null;
  return directory?.get(userId.toString()) ?? null;
}

// 클라이언트가 여러 이름으로 보낼 수 있는 민감 기록 플래그를 하나의 boolean으로 정리합니다.
// 기존 화면과 새 화면이 isSensitive, sensitive, visibility 중 어떤 값을 보내도 같은 규칙을 탑니다.
export function normalizeSensitiveFlag(body: Record<string, unknown>) {
  return (
    body.isSensitive === true ||
    body.sensitive === true ||
    body.visibility === "private"
  );
}

// 특정 민감 기록을 현재 사용자가 볼 수 있는지 판단합니다.
// owner/editor는 모두 볼 수 있고, viewer는 본인이 작성한 민감 기록만 볼 수 있습니다.
export function canViewSensitiveRecord(args: {
  accessRole: AccessRole;
  viewerId: bigint;
  createdBy?: bigint | null;
  isSensitive?: boolean | null;
}) {
  if (!args.isSensitive) return true;
  if (args.accessRole === "owner" || args.accessRole === "editor") return true;
  return args.createdBy === args.viewerId;
}

// Prisma where 조건에 바로 섞을 수 있는 민감 기록 필터를 반환합니다.
// 라우트가 목록을 가져올 때 이 조건을 적용하면 숨겨야 할 기록을 데이터베이스 단계에서 제외합니다.
export function sensitiveRecordWhere(accessRole: AccessRole, viewerId: bigint) {
  if (accessRole === "owner" || accessRole === "editor") return {};
  return {
    OR: [{ isSensitive: false }, { createdBy: viewerId }],
  };
}

// 기록 응답에 붙는 협업 표시용 메타데이터를 만듭니다.
// 작성자 라벨, 공개 범위, 수정 여부를 한 구조로 맞춰 모바일 카드들이 같은 방식으로 렌더링하게 합니다.
export function collaborationMeta(args: {
  record: CollaboratedRecord;
  viewerId: bigint;
  accessRole: AccessRole;
  users?: UserDirectory;
}) {
  const createdBy = args.record.createdBy ?? null;
  const author = userFromDirectory(args.users, createdBy);
  const isMine = createdBy === args.viewerId;
  const isSensitive = args.record.isSensitive === true;
  const createdAt = args.record.createdAt ?? null;
  const updatedAt = args.record.updatedAt ?? null;
  const changed =
    createdAt !== null &&
    updatedAt !== null &&
    Math.abs(updatedAt.getTime() - createdAt.getTime()) > 1000;

  return {
    author: author
      ? { id: author.id, email: author.email, name: author.name }
      : null,
    authorLabel: createdBy
      ? isMine
        ? "나"
        : author?.name ?? "가족 구성원"
      : "작성자 미상",
    isMine,
    isSensitive,
    visibility: isSensitive ? "private" : "family",
    changeState: changed ? "updated" : "created",
    historyLabel: changed ? "수정됨" : "작성됨",
    createdAt,
    updatedAt,
    accessRole: args.accessRole,
  };
}

// 일정이나 기록의 담당자 표시 정보를 만듭니다.
// assignedTo가 없으면 작성자를 기본 책임자로 삼아 화면이 빈 담당자 상태로 보이지 않게 합니다.
export function assignmentMeta(args: {
  assignedTo?: bigint | null;
  fallbackUserId?: bigint | null;
  viewerId: bigint;
  users?: UserDirectory;
}) {
  const responsibleUserId = args.assignedTo ?? args.fallbackUserId ?? null;
  const responsible = userFromDirectory(args.users, responsibleUserId);
  return {
    responsibleUserId,
    responsibleUser: responsible
      ? { id: responsible.id, email: responsible.email, name: responsible.name }
      : null,
    responsibleLabel: responsibleUserId
      ? responsibleUserId === args.viewerId
        ? "나"
        : responsible?.name ?? "가족 구성원"
      : "담당자 미지정",
    responsibilitySource: args.assignedTo
      ? "assignee"
      : args.fallbackUserId
        ? "creator"
        : "none",
  };
}

// 가족 활동 피드에 남길 감사 로그를 기록합니다.
// 모든 생성, 수정, 삭제 흐름이 같은 함수로 들어오면 나중에 활동 피드 정책을 바꾸기 쉽습니다.
export async function writeAuditEvent(
  tx: Tx,
  args: {
    dogId: bigint;
    actorId: bigint;
    entityType: string;
    entityId?: bigint | null;
    action: string;
    summary?: string | null;
    metadata?: Prisma.InputJsonValue;
  },
) {
  await tx.recordAuditEvent.create({
    data: {
      dogId: args.dogId,
      actorId: args.actorId,
      entityType: args.entityType,
      entityId: args.entityId ?? null,
      action: args.action,
      summary: args.summary ?? null,
      metadata:
        args.metadata === undefined ? Prisma.JsonNull : args.metadata,
    },
  });
}
