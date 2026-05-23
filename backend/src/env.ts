// 이 파일은 백엔드가 실행될 때 필요한 환경 변수를 한곳에서 읽어오는 진입점입니다.
// 포트와 JWT 비밀값처럼 여러 모듈에서 공유하는 설정을 여기서 정리해 둡니다.
// 새 환경 변수가 필요하면 이 파일에 기본값과 필수 여부를 먼저 명시하면 추적하기 쉽습니다.

import dotenv from "dotenv";

// 로컬 개발 환경의 .env 파일을 process.env로 불러옵니다.
// Railway나 Docker처럼 이미 환경 변수를 주입하는 환경에서는 기존 값을 그대로 사용합니다.
dotenv.config();

// 서버 실행에 필요한 환경 설정을 한 객체로 모읍니다.
// 숫자형 포트와 문자열 기반 보안 설정을 라우트 코드가 직접 process.env에서 읽지 않게 합니다.
export const env = {
  host: process.env.HOST ?? "0.0.0.0",
  port: Number(process.env.PORT ?? 4000),
  jwtSecret: process.env.JWT_SECRET ?? "dev-only-secret-change-me",
  corsOrigin: process.env.CORS_ORIGIN ?? "*",
};

// 운영 환경에서 개발용 JWT 비밀값이 그대로 쓰이는 사고를 막습니다.
// 개발 편의를 위한 기본값은 유지하되 production에서는 명시 설정을 강제합니다.
if (env.jwtSecret === "dev-only-secret-change-me" && process.env.NODE_ENV === "production") {
  throw new Error("JWT_SECRET must be configured in production");
}
