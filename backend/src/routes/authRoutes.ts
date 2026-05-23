// 이 파일은 회원가입과 로그인 같은 인증 API 엔드포인트를 정의합니다.
// 비밀번호 해시, 사용자 조회, 토큰 발급 흐름이 이 라우트 안에서 순서대로 처리됩니다.
// 인증 응답 형식을 바꾸면 모바일 앱의 로그인 저장 로직도 함께 맞춰야 합니다.

import { Router } from "express";
import { AuthedRequest, hashPassword, requireAuth, signAccessToken, verifyPassword } from "../auth.js";
import { asyncHandler, HttpError, ok, requireString } from "../http.js";
import { prisma } from "../prisma.js";

export const authRoutes = Router();

// 회원가입 API입니다.
// 이메일 중복과 비밀번호 길이를 확인한 뒤 해시된 비밀번호만 저장합니다.
authRoutes.post(
  "/register",
  asyncHandler(async (req, res) => {
    const email = requireString(req.body.email, "email").toLowerCase();
    const password = requireString(req.body.password, "password");
    const name = requireString(req.body.name, "name");
    const phone = typeof req.body.phone === "string" ? req.body.phone.trim() : undefined;

    if (password.length < 8) {
      throw new HttpError(400, "VALIDATION_ERROR", "password must be at least 8 characters");
    }

    const existing = await prisma.user.findUnique({ where: { email } });
    if (existing) {
      throw new HttpError(409, "CONFLICT", "email already exists");
    }

    const user = await prisma.user.create({
      data: {
        email,
        passwordHash: await hashPassword(password),
        name,
        phone,
      },
      select: { id: true, email: true, name: true, phone: true },
    });

    ok(res, user, 201);
  }),
);

// 로그인 API입니다.
// 이메일과 비밀번호가 맞으면 마지막 로그인 시각을 갱신하고 모바일 앱이 저장할 access token을 발급합니다.
authRoutes.post(
  "/login",
  asyncHandler(async (req, res) => {
    const email = requireString(req.body.email, "email").toLowerCase();
    const password = requireString(req.body.password, "password");
    const user = await prisma.user.findUnique({ where: { email } });

    if (!user || !(await verifyPassword(password, user.passwordHash))) {
      throw new HttpError(401, "UNAUTHORIZED", "invalid email or password");
    }

    await prisma.user.update({ where: { id: user.id }, data: { lastLoginAt: new Date() } });

    ok(res, {
      accessToken: signAccessToken(user.id),
      user: {
        id: user.id,
        email: user.email,
        name: user.name,
      },
    });
  }),
);

// 현재 토큰의 사용자 정보를 확인하는 API입니다.
// 앱 시작 시 저장된 토큰이 아직 유효한지 검증하고 세션 복원 여부를 결정하는 데 사용됩니다.
authRoutes.get(
  "/me",
  requireAuth,
  asyncHandler(async (req, res) => {
    const userId = (req as AuthedRequest).userId;
    const user = await prisma.user.findUniqueOrThrow({
      where: { id: userId },
      select: { id: true, email: true, name: true, phone: true, status: true },
    });
    ok(res, user);
  }),
);
