# PawPlan 최소 실행 소스

Android Flutter 앱, Express API, PostgreSQL 스키마만 포함한 제출용 브랜치입니다.

## 실행

```powershell
docker compose up -d postgres

cd backend
Copy-Item .env.example .env
npm ci
npm run db:migrate
npm run build
npm start
```

새 터미널에서 Android 앱을 실행합니다.

```powershell
cd mobile
flutter pub get
flutter run -d android --dart-define=API_BASE_URL=http://10.0.2.2:4000/api/v1
```

실기기에서는 `10.0.2.2` 대신 백엔드 PC의 LAN IP를 사용합니다.

## 포함 범위

- `backend/src`: API 실행 코드
- `backend/prisma`: DB 스키마와 마이그레이션
- `backend/data`: 비용 예측에 사용하는 진료비 기준 데이터
- `mobile/lib`: Flutter 앱 코드
- `mobile/android`: Android 빌드 설정
- `mobile/assets/fonts`: 앱에서 사용하는 폰트

보고서, 설계 문서, 테스트, 검증 스크립트, Web/Windows 타깃은 제외했습니다.
