// 이 파일은 실제 백엔드 서버 프로세스를 시작하는 실행 진입점입니다.
// HTTP 앱을 생성한 뒤 설정된 포트로 수신을 시작하고, 실행 중 치명적인 오류를 로깅합니다.
// 서버 시작 절차를 바꾸는 코드는 배포 환경의 포트와 종료 동작까지 함께 검토해야 합니다.

import cors from "cors";
import express from "express";
import multer from "multer";
import { authRoutes } from "./routes/authRoutes.js";
import { appRoutes } from "./routes/appRoutes.js";
import { env } from "./env.js";
import { HttpError } from "./http.js";
import { prisma } from "./prisma.js";

// Express 앱 인스턴스입니다.
// 이 파일은 실제 서버 실행까지 맡기 때문에 테스트용 app factory가 아니라 프로세스 진입점으로 동작합니다.
const app = express();

// CORS와 JSON body 파서를 가장 먼저 등록합니다.
// 인증 라우트와 앱 라우트 모두 같은 요청 크기 제한과 출처 정책을 적용받습니다.
app.use(cors({ origin: env.corsOrigin === "*" ? true : env.corsOrigin }));
app.use(express.json({ limit: "1mb" }));

// 배포 환경과 스모크 테스트가 서버 생존 여부를 확인하는 최소 엔드포인트입니다.
// 데이터베이스 조회 없이 빠르게 응답해 프로세스 상태를 확인합니다.
app.get("/health", (_req, res) => {
  res.json({ ok: true });
});

app.use("/api/v1/auth", authRoutes);
app.use("/api/v1", appRoutes);

// 모든 라우트 뒤에 붙는 공통 오류 응답 처리기입니다.
// JSON 파싱 오류, 명시적 HttpError, 파일 업로드 오류, 알 수 없는 서버 오류를 사용자 응답 형식으로 정리합니다.
app.use(
  (
    error: unknown,
    _req: express.Request,
    res: express.Response,
    _next: express.NextFunction,
  ) => {
    if (
      error &&
      typeof error === "object" &&
      "type" in error &&
      (error as { type?: unknown }).type === "entity.parse.failed"
    ) {
      res.status(400).json({
        success: false,
        error: {
          code: "VALIDATION_ERROR",
          message: "invalid JSON body",
        },
      });
      return;
    }

    if (error instanceof HttpError) {
      res.status(error.status).json({
        success: false,
        error: {
          code: error.code,
          message: error.message,
        },
      });
      return;
    }

    if (error instanceof multer.MulterError) {
      res.status(400).json({
        success: false,
        error: {
          code: "VALIDATION_ERROR",
          message:
            error.code === "LIMIT_FILE_SIZE"
              ? "file must be 8MB or smaller"
              : error.message,
        },
      });
      return;
    }

    console.error(error);
    res.status(500).json({
      success: false,
      error: {
        code: "INTERNAL_SERVER_ERROR",
        message: "unexpected server error",
      },
    });
  },
);

// 설정된 host/port로 HTTP 서버를 시작합니다.
// env.ts에서 기본값과 운영 환경 필수값 검사를 처리하므로 여기서는 실행만 담당합니다.
const server = app.listen(env.port, env.host, () => {
  console.log(`PawPlan API listening on http://${env.host}:${env.port}`);
});

// 프로세스 종료 신호가 오면 서버 수신을 닫고 Prisma 연결을 해제합니다.
// 개발 중 재시작이나 배포 종료 시 데이터베이스 연결이 남지 않도록 합니다.
async function shutdown() {
  server.close();
  await prisma.$disconnect();
}

process.on("SIGINT", () => void shutdown());
process.on("SIGTERM", () => void shutdown());
