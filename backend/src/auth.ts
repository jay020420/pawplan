// 이 파일은 로그인 이후 요청자를 식별하기 위한 인증 유틸리티를 모아둔 곳입니다.
// JWT 생성과 검증, 사용자 식별값 추출처럼 여러 라우트가 공유하는 보안 흐름을 담당합니다.
// 인증 정책을 바꿀 때는 토큰 형식과 기존 클라이언트 호환성을 함께 확인해야 합니다.

import bcrypt from "bcrypt";
import type { NextFunction, Request, Response } from "express";
import jwt from "jsonwebtoken";
import { env } from "./env.js";
import { HttpError } from "./http.js";

export type AuthedRequest = Request & {
  userId: bigint;
};

type JwtPayload = {
  sub: string;
};

// 사용자 비밀번호를 bcrypt 해시로 바꿔 저장합니다.
// 원문 비밀번호는 데이터베이스에 남기지 않고, salt round는 현재 MVP에서 충분한 비용의 12로 둡니다.
export async function hashPassword(password: string) {
  return bcrypt.hash(password, 12);
}

// 로그인 시 입력 비밀번호와 저장된 해시를 비교합니다.
// bcrypt.compare가 salt와 해시 검증을 처리하므로 라우트는 boolean 결과만 사용합니다.
export async function verifyPassword(password: string, hash: string) {
  return bcrypt.compare(password, hash);
}

// 인증된 사용자 ID를 JWT access token으로 발급합니다.
// sub에는 bigint를 문자열로 넣어 JSON 토큰과 데이터베이스 ID 사이의 정밀도 문제를 피합니다.
export function signAccessToken(userId: bigint) {
  return jwt.sign({ sub: userId.toString() }, env.jwtSecret, { expiresIn: "7d" });
}

// 보호된 앱 API 앞에 붙는 Express 인증 미들웨어입니다.
// Bearer 토큰을 검증하고 성공하면 이후 라우트가 req.userId로 요청자를 식별할 수 있게 합니다.
export function requireAuth(req: Request, _res: Response, next: NextFunction) {
  const header = req.header("authorization");
  const token = header?.startsWith("Bearer ") ? header.slice("Bearer ".length) : undefined;

  if (!token) {
    next(new HttpError(401, "UNAUTHORIZED", "missing access token"));
    return;
  }

  try {
    const payload = jwt.verify(token, env.jwtSecret) as JwtPayload;
    (req as AuthedRequest).userId = BigInt(payload.sub);
    next();
  } catch {
    next(new HttpError(401, "UNAUTHORIZED", "invalid access token"));
  }
}
