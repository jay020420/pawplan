// 이 스크립트는 가족 협업 권한과 민감 기록 처리 규칙을 빠르게 검증합니다.
// owner, editor, viewer가 볼 수 있는 데이터 차이를 예시 데이터로 확인하는 안전망입니다.
// 협업 관련 라우트나 Prisma 필드를 바꾼 뒤에는 이 스크립트를 먼저 실행하는 것이 좋습니다.

import assert from "node:assert/strict";
import {
  assignmentMeta,
  buildUserDirectory,
  canViewSensitiveRecord,
  collaborationMeta,
  normalizeSensitiveFlag,
  sensitiveRecordWhere,
} from "../src/domain/collaboration.js";

const ownerId = 1n;
const editorId = 2n;
const viewerId = 3n;

// 협업 메타데이터는 사용자 ID를 표시 이름으로 바꾸는 사전에 의존합니다.
// 실제 DB 없이도 owner/editor/viewer 라벨이 올바르게 붙는지 확인하기 위해 고정 사용자 목록을 둡니다.
const users = buildUserDirectory([
  { id: ownerId, email: "owner@pawplan.local", name: "Owner" },
  { id: editorId, email: "editor@pawplan.local", name: "Editor" },
  { id: viewerId, email: "viewer@pawplan.local", name: "Viewer" },
]);

// 클라이언트가 visibility=private로 보내도 서버는 isSensitive와 같은 의미로 처리해야 합니다.
// 기존 화면과 새 화면의 입력 이름이 달라도 민감 기록 규칙이 유지되는지 확인합니다.
assert.equal(
  normalizeSensitiveFlag({ visibility: "private" }),
  true,
  "private visibility should be treated as sensitive",
);
// viewer는 다른 보호자가 작성한 민감 기록을 볼 수 없어야 합니다.
// 이 규칙이 깨지면 가족 공유에서 가장 중요한 개인정보 경계가 무너집니다.
assert.equal(
  canViewSensitiveRecord({
    accessRole: "viewer",
    viewerId,
    createdBy: ownerId,
    isSensitive: true,
  }),
  false,
  "viewer should not see another guardian's sensitive record",
);
// 같은 viewer라도 본인이 작성한 민감 기록은 계속 볼 수 있어야 합니다.
// 작성자가 자기 기록을 잃지 않게 하는 예외 규칙입니다.
assert.equal(
  canViewSensitiveRecord({
    accessRole: "viewer",
    viewerId,
    createdBy: viewerId,
    isSensitive: true,
  }),
  true,
  "record author should still see their own sensitive record",
);
// editor는 공유 반려견의 기록 관리를 맡는 역할이므로 민감 기록도 볼 수 있습니다.
// owner와 editor는 기록 수정 권한까지 공유하는 신뢰 역할로 다룹니다.
assert.equal(
  canViewSensitiveRecord({
    accessRole: "editor",
    viewerId: editorId,
    createdBy: ownerId,
    isSensitive: true,
  }),
  true,
  "editor should see sensitive records for the shared dog",
);

// viewer 목록 조회에 섞이는 Prisma where 조건을 명시적으로 검증합니다.
// 민감하지 않은 기록 또는 본인이 작성한 기록만 내려가야 합니다.
const hiddenWhere = sensitiveRecordWhere("viewer", viewerId);
assert.deepEqual(hiddenWhere, {
  OR: [{ isSensitive: false }, { createdBy: viewerId }],
});

// 협업 카드에 붙는 작성자, 공개 범위, 변경 상태 라벨을 검증합니다.
// 화면은 이 메타데이터를 그대로 사용하므로 여기서 깨지면 UI 설명도 함께 틀어집니다.
const updatedMeta = collaborationMeta({
  record: {
    createdBy: editorId,
    isSensitive: true,
    createdAt: new Date("2026-05-18T00:00:00Z"),
    updatedAt: new Date("2026-05-18T00:10:00Z"),
  },
  viewerId,
  accessRole: "viewer",
  users,
});
assert.equal(updatedMeta.authorLabel, "Editor");
assert.equal(updatedMeta.visibility, "private");
assert.equal(updatedMeta.historyLabel, "수정됨");

// 담당자 메타데이터는 assignedTo가 있으면 작성자보다 담당자를 우선해야 합니다.
// 가족 협업에서 실제 책임자를 명확히 보여주기 위한 규칙입니다.
const assignee = assignmentMeta({
  assignedTo: editorId,
  fallbackUserId: ownerId,
  viewerId,
  users,
});
assert.equal(assignee.responsibleUser?.name, "Editor");
assert.equal(assignee.responsibilitySource, "assignee");

console.log("Collaboration checks passed");
