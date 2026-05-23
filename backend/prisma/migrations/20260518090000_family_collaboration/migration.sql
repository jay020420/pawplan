-- 이 마이그레이션은 가족 협업 고도화를 위해 민감 기록, 담당자, 작성자, 감사 로그 필드를 추가합니다.
-- viewer가 볼 수 없는 정보와 기록 변경 이력을 데이터 차원에서 분리하기 위한 기반입니다.
-- 협업 정책을 바꿀 때는 기존 레코드의 기본값과 노출 규칙을 함께 점검해야 합니다.

-- 장기 질환과 복약 정보는 가족에게 공개하기 부담스러운 기록일 수 있으므로 민감 표시와 작성자를 저장합니다.
ALTER TABLE "dog_conditions" ADD COLUMN "is_sensitive" BOOLEAN NOT NULL DEFAULT false;
-- 질환 기록을 만든 사용자를 저장합니다.
-- 민감 기록일 때 작성자 본인과 owner/editor만 볼 수 있도록 접근 제어 근거로 사용합니다.
ALTER TABLE "dog_conditions" ADD COLUMN "created_by" BIGINT;

-- 복약 기록에 민감 여부를 추가합니다.
-- 약 이름과 복용 정보도 가족 viewer에게 숨길 수 있는 기록으로 다룰 수 있게 합니다.
ALTER TABLE "dog_medications" ADD COLUMN "is_sensitive" BOOLEAN NOT NULL DEFAULT false;
-- 복약 기록을 만든 사용자를 저장합니다.
-- 가족 구성원이 같은 약 정보를 수정할 때 작성자 라벨과 감사 로그 근거로 활용됩니다.
ALTER TABLE "dog_medications" ADD COLUMN "created_by" BIGINT;

-- 돌봄 일정 담당자를 별도로 저장해 작성자와 실제 책임자를 구분합니다.
ALTER TABLE "care_schedules" ADD COLUMN "assigned_to" BIGINT;

-- 일상 건강 로그, 병원 방문, 비용 기록도 viewer에게 숨길 수 있는 민감 기록으로 표시할 수 있게 합니다.
ALTER TABLE "health_logs" ADD COLUMN "is_sensitive" BOOLEAN NOT NULL DEFAULT false;
-- 병원 방문 기록에 민감 여부를 추가합니다.
-- 진단 내용처럼 가족 viewer에게 숨길 수 있는 정보를 서버 필터링 대상으로 삼습니다.
ALTER TABLE "medical_visits" ADD COLUMN "is_sensitive" BOOLEAN NOT NULL DEFAULT false;
-- 지출 기록에 민감 여부를 추가합니다.
-- 보호자가 공개하고 싶지 않은 비용 정보를 viewer 권한에서 숨길 수 있게 합니다.
ALTER TABLE "expenses" ADD COLUMN "is_sensitive" BOOLEAN NOT NULL DEFAULT false;

-- 가족 활동 피드의 원본 이벤트 테이블입니다.
-- 기록 종류와 action을 문자열로 열어 두어 여러 도메인 이벤트를 같은 구조로 쌓습니다.
CREATE TABLE "record_audit_events" (
  "id" BIGSERIAL NOT NULL,
  "dog_id" BIGINT NOT NULL,
  "actor_id" BIGINT,
  "entity_type" VARCHAR(40) NOT NULL,
  "entity_id" BIGINT,
  "action" VARCHAR(30) NOT NULL,
  "summary" VARCHAR(180),
  "metadata" JSONB,
  "created_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,

  CONSTRAINT "record_audit_events_pkey" PRIMARY KEY ("id")
);

-- 반려견별 최신 활동 조회, 엔티티별 이력 조회, 작성자별 활동 조회를 위한 인덱스입니다.
CREATE INDEX "idx_record_audit_events_dog_created" ON "record_audit_events"("dog_id", "created_at" DESC);
-- 특정 기록 엔티티의 변경 이력을 찾기 위한 인덱스입니다.
-- 상세 화면이나 삭제 전 검증에서 entity_type과 entity_id로 감사 로그를 좁힐 수 있습니다.
CREATE INDEX "idx_record_audit_events_entity" ON "record_audit_events"("entity_type", "entity_id");
-- 특정 사용자가 수행한 활동을 찾기 위한 인덱스입니다.
-- 가족 협업 패널에서 작성자별 활동을 확장할 때 actor_id 조건 조회를 빠르게 합니다.
CREATE INDEX "idx_record_audit_events_actor" ON "record_audit_events"("actor_id");

-- 반려견이 삭제되면 활동 이벤트도 함께 삭제합니다.
ALTER TABLE "record_audit_events"
  ADD CONSTRAINT "record_audit_events_dog_id_fkey"
  FOREIGN KEY ("dog_id") REFERENCES "dogs"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- 사용자가 삭제되어도 과거 활동은 남기되 actor_id만 null로 바꿉니다.
ALTER TABLE "record_audit_events"
  ADD CONSTRAINT "record_audit_events_actor_id_fkey"
  FOREIGN KEY ("actor_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;
