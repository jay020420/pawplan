// 이 파일은 Prisma 클라이언트를 한 번만 생성해서 백엔드 전체에서 공유하도록 합니다.
// 데이터베이스 연결 객체가 여러 번 만들어지는 것을 막아 요청 처리와 스크립트 실행을 안정적으로 유지합니다.
// Prisma 설정을 바꿔야 할 때는 각 라우트가 아니라 이 공용 클라이언트 경계를 먼저 확인합니다.

import { PrismaClient } from "@prisma/client";

// 애플리케이션 전체에서 공유하는 Prisma 클라이언트입니다.
// 라우트마다 새 클라이언트를 만들면 연결 수가 불필요하게 늘어나므로 단일 인스턴스를 export합니다.
export const prisma = new PrismaClient();
