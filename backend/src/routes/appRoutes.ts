import { Router } from "express";
import { requireAuth } from "../auth.js";
import { appRouteDeps } from "./app/shared.js";
import { registerCatCareRoutes } from "./app/catCareRoutes.js";
import { registerCatDashboardRoutes } from "./app/catDashboardRoutes.js";
import { registerCatInsightRoutes } from "./app/catInsightRoutes.js";
import { registerCatProfileRoutes } from "./app/catProfileRoutes.js";
import { registerCatRecordRoutes } from "./app/catRecordRoutes.js";
import { registerDogCareRoutes } from "./app/dogCareRoutes.js";
import { registerDogDashboardRoutes } from "./app/dogDashboardRoutes.js";
import { registerDogInsightRoutes } from "./app/dogInsightRoutes.js";
import { registerDogProfileRoutes } from "./app/dogProfileRoutes.js";
import { registerDogRecordRoutes } from "./app/dogRecordRoutes.js";

export const appRoutes = Router();

// 앱 API는 인증 라우트를 제외한 모든 기능에서 JWT 인증을 요구합니다.
// 기능별 라우터는 이 인증 전제를 공유하므로 aggregator에서 한 번만 적용합니다.
appRoutes.use(requireAuth);

// 기능별 등록 순서는 기존 appRoutes.ts의 endpoint 선언 순서를 보존합니다.
// 경로와 응답 wire shape를 바꾸지 않기 위해 각 모듈은 원래 라우트 본문을 그대로 등록합니다.
registerDogProfileRoutes(appRoutes, appRouteDeps);
registerDogDashboardRoutes(appRoutes, appRouteDeps);
registerDogCareRoutes(appRoutes, appRouteDeps);
registerDogRecordRoutes(appRoutes, appRouteDeps);
registerDogInsightRoutes(appRoutes, appRouteDeps);
registerCatProfileRoutes(appRoutes, appRouteDeps);
registerCatDashboardRoutes(appRoutes, appRouteDeps);
registerCatCareRoutes(appRoutes, appRouteDeps);
registerCatRecordRoutes(appRoutes, appRouteDeps);
registerCatInsightRoutes(appRoutes, appRouteDeps);
