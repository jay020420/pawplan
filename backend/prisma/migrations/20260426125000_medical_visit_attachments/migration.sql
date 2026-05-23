-- 이 마이그레이션은 병원 방문 기록에 첨부 파일 정보를 연결하기 위한 구조 변경입니다.
-- 이미지나 문서 같은 방문 증빙 자료를 기록과 함께 관리할 수 있게 합니다.
-- 첨부 파일 저장 방식이 바뀌면 API 업로드 처리와 함께 검토해야 합니다.

-- 병원 방문 하나에 여러 첨부를 연결하기 위한 별도 테이블입니다.
-- 실제 파일 바이너리는 파일 시스템에 두고, DB에는 경로와 표시/검증용 메타데이터만 저장합니다.
-- CreateTable
CREATE TABLE "medical_visit_attachments" (
    "id" BIGSERIAL NOT NULL,
    "medical_visit_id" BIGINT NOT NULL,
    "file_type" VARCHAR(30) NOT NULL,
    "file_url" TEXT NOT NULL,
    "original_filename" VARCHAR(255),
    "mime_type" VARCHAR(100),
    "file_size_bytes" INTEGER,
    "uploaded_by" BIGINT,
    "created_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "medical_visit_attachments_pkey" PRIMARY KEY ("id")
);

-- 방문 상세 화면에서 특정 방문의 첨부를 최신순으로 빠르게 찾기 위한 인덱스입니다.
-- CreateIndex
CREATE INDEX "idx_medical_visit_attachments_visit_id" ON "medical_visit_attachments"("medical_visit_id");

-- 영수증, 처방전, 검사 결과 같은 타입별 필터가 필요할 때 사용하는 인덱스입니다.
-- CreateIndex
CREATE INDEX "idx_medical_visit_attachments_file_type" ON "medical_visit_attachments"("file_type");

-- 방문 기록이 삭제되면 연결 첨부 메타데이터도 함께 삭제합니다.
-- 실제 파일 삭제는 API 삭제 흐름에서 파일 시스템까지 별도로 처리합니다.
-- AddForeignKey
ALTER TABLE "medical_visit_attachments" ADD CONSTRAINT "medical_visit_attachments_medical_visit_id_fkey" FOREIGN KEY ("medical_visit_id") REFERENCES "medical_visits"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- 업로드 사용자가 삭제되어도 첨부 파일 자체는 방문 기록에 남도록 uploaded_by만 null로 둡니다.
-- AddForeignKey
ALTER TABLE "medical_visit_attachments" ADD CONSTRAINT "medical_visit_attachments_uploaded_by_fkey" FOREIGN KEY ("uploaded_by") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;
