-- 이 마이그레이션은 반려견 단위 가족 멤버십과 권한 모델을 추가합니다.
-- owner, editor, viewer 역할을 데이터베이스에 저장해 협업 기능의 기준으로 사용합니다.
-- 권한 이름이나 의미를 바꾸면 기존 데이터 마이그레이션 전략이 필요합니다.

-- 반려견과 사용자 사이의 가족 공유 관계를 저장합니다.
-- role은 권한 수준, status는 현재 참여 여부를 표현해 삭제 대신 비활성화도 가능하게 합니다.
-- CreateTable
CREATE TABLE "dog_memberships" (
    "id" BIGSERIAL NOT NULL,
    "dog_id" BIGINT NOT NULL,
    "user_id" BIGINT NOT NULL,
    "role" VARCHAR(20) NOT NULL DEFAULT 'viewer',
    "status" VARCHAR(20) NOT NULL DEFAULT 'active',
    "invited_by" BIGINT,
    "joined_at" TIMESTAMPTZ(6),
    "created_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(6) NOT NULL,

    CONSTRAINT "dog_memberships_pkey" PRIMARY KEY ("id")
);

-- 기존에는 Dog.primary_owner_id만 권한 기준이었으므로,
-- 이미 있는 반려견의 주 보호자를 owner 멤버십으로 채워 새 권한 모델과 호환되게 합니다.
-- Backfill existing primary owners as active owner memberships.
INSERT INTO "dog_memberships" (
    "dog_id",
    "user_id",
    "role",
    "status",
    "joined_at",
    "created_at",
    "updated_at"
)
SELECT
    "id",
    "primary_owner_id",
    'owner',
    'active',
    "created_at",
    "created_at",
    "updated_at"
FROM "dogs"
;

-- 같은 반려견에 같은 사용자가 중복 멤버로 들어가지 못하게 합니다.
-- user/status와 dog/role 인덱스는 사용자의 공유 반려견 목록과 반려견의 권한 목록 조회를 빠르게 합니다.
-- CreateIndex
CREATE UNIQUE INDEX "dog_memberships_dog_id_user_id_key" ON "dog_memberships"("dog_id", "user_id");
-- 사용자별 활성 멤버십 조회를 빠르게 하기 위한 보조 인덱스입니다.
-- 로그인한 사용자가 접근 가능한 반려견 목록을 만들 때 user_id와 status 조건을 함께 사용합니다.
CREATE INDEX "idx_dog_memberships_user_status" ON "dog_memberships"("user_id", "status");
-- 반려견별 역할 분포를 빠르게 조회하기 위한 보조 인덱스입니다.
-- owner 유지 검증과 가족 협업 패널의 역할 목록 조회에 사용됩니다.
CREATE INDEX "idx_dog_memberships_dog_role" ON "dog_memberships"("dog_id", "role");

-- 반려견이 삭제되면 가족 멤버십도 함께 사라집니다.
-- 사용자가 삭제될 때도 해당 사용자의 멤버십은 남기지 않습니다.
-- AddForeignKey
ALTER TABLE "dog_memberships" ADD CONSTRAINT "dog_memberships_dog_id_fkey" FOREIGN KEY ("dog_id") REFERENCES "dogs"("id") ON DELETE CASCADE ON UPDATE CASCADE;
-- 멤버십의 user_id를 users 테이블과 연결하고, 사용자가 삭제되면 멤버십도 함께 제거합니다.
-- 남아 있는 멤버십이 삭제된 계정을 가리키지 않도록 참조 무결성을 유지합니다.
ALTER TABLE "dog_memberships" ADD CONSTRAINT "dog_memberships_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
