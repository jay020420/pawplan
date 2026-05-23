// 이 파일은 Express 애플리케이션을 구성하는 HTTP 계층의 시작점입니다.
// 공통 미들웨어, 인증 라우트, 앱 라우트를 연결해서 서버 실행 코드와 요청 처리 구성을 분리합니다.
// 라우트가 늘어날 때는 여기에서 연결 순서와 공통 보안 설정이 의도대로 유지되는지 확인해야 합니다.

import { Prisma } from "@prisma/client";
import type { NextFunction, Request, Response } from "express";

// 라우트에서 의도적으로 던지는 HTTP 오류입니다.
// 상태 코드와 앱 내부 에러 코드를 함께 담아 클라이언트가 사용자 메시지를 구분할 수 있게 합니다.
export class HttpError extends Error {
  status: number;
  code: string;

  constructor(status: number, code: string, message: string) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export type AsyncHandler = (req: Request, res: Response, next: NextFunction) => Promise<void>;

// async 라우트의 reject를 Express error handler로 넘기는 래퍼입니다.
// 라우트마다 try/catch를 반복하지 않아도 모든 비동기 오류가 한 경로로 모입니다.
export function asyncHandler(handler: AsyncHandler) {
  return (req: Request, res: Response, next: NextFunction) => {
    handler(req, res, next).catch(next);
  };
}

// 성공 응답 형식을 success/data 구조로 통일합니다.
// serialize를 거쳐 bigint, Date, Decimal처럼 JSON이 직접 처리하기 어려운 값을 안전하게 바꿉니다.
export function ok(res: Response, data: unknown, status = 200) {
  res.status(status).json(serialize({ success: true, data }));
}

// URL 파라미터의 숫자 ID를 bigint로 변환합니다.
// 잘못된 ID 형식은 데이터베이스 조회 전에 400 오류로 빠르게 차단합니다.
export function parseId(value: string | undefined, label = "id") {
  if (!value || !/^\d+$/.test(value)) {
    throw new HttpError(400, "VALIDATION_ERROR", `${label} must be a positive integer`);
  }
  return BigInt(value);
}

// 필수 문자열 입력을 검증하고 앞뒤 공백을 제거합니다.
// 빈 문자열을 허용하면 이름이나 제목 같은 필수 데이터가 화면에서 깨지므로 라우트 입구에서 막습니다.
export function requireString(value: unknown, label: string) {
  if (typeof value !== "string" || value.trim().length === 0) {
    throw new HttpError(400, "VALIDATION_ERROR", `${label} is required`);
  }
  return value.trim();
}

// 선택 날짜 입력을 Date로 변환합니다.
// undefined, null, 빈 문자열은 필드 생략으로 보고, 형식이 잘못된 값만 명시적으로 오류를 냅니다.
export function optionalDate(value: unknown) {
  if (value === undefined || value === null || value === "") return undefined;
  const date = new Date(String(value));
  if (Number.isNaN(date.getTime())) {
    throw new HttpError(400, "VALIDATION_ERROR", "invalid date");
  }
  return date;
}

// 선택 숫자 입력을 number로 변환합니다.
// 금액과 체중처럼 숫자 필드는 NaN이나 Infinity가 들어오면 예측 계산을 망치므로 검증합니다.
export function optionalNumber(value: unknown) {
  if (value === undefined || value === null || value === "") return undefined;
  const number = Number(value);
  if (!Number.isFinite(number)) {
    throw new HttpError(400, "VALIDATION_ERROR", "invalid number");
  }
  return number;
}

// API 응답 전체를 JSON 직렬화 가능한 값으로 바꿉니다.
// Prisma의 bigint, Decimal, Date는 그대로 res.json에 넣기 어렵기 때문에 재귀적으로 변환합니다.
export function serialize(value: unknown): unknown {
  if (typeof value === "bigint") return Number(value);
  if (value instanceof Date) return value.toISOString();
  if (value instanceof Prisma.Decimal) return value.toNumber();
  if (Array.isArray(value)) return value.map(serialize);
  if (value && typeof value === "object") {
    return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, serialize(item)]));
  }
  return value;
}
