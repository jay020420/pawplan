# PawPlan 결과보고서

반려견 예방관리와 생애비용 계획을 함께 제공하는 모바일 케어 관리 시스템

---

## 0. 표지

| 항목 | 내용 |
| --- | --- |
| 제목 | PawPlan: 반려견 예방관리 및 비용관리 모바일 앱 |
| 학과 | 컴퓨터공학과 |
| 학번 | `[학번 기입]` |
| 이름 | 최지훈 |
| 조 | 6조 |
| 조원 | 최민기, 박상민, 최지훈, 정재운 |
| 제출날짜 | 2026년 5월 23일 |
| 교과목 | 종합프로젝트 |
| 담당교수 | `[담당교수명 기입]` |

---

## 1. 제목

**PawPlan: 반려견 예방관리와 생애비용 계획을 위한 모바일 케어 관리 시스템**

PawPlan은 반려견 보호자가 예방 일정, 건강 기록, 병원 방문 기록, 지출 내역, 비용 예측 정보를 하나의 모바일 앱에서 관리할 수 있도록 지원하는 소프트웨어 시스템이다. 본 프로젝트는 Flutter 기반 Android 앱, Express 기반 REST API 서버, PostgreSQL 데이터베이스를 연동하여 실제 사용 가능한 MVP를 구현하는 것을 목표로 한다.

---

## 2. 개요(서론)

### 2.1 프로젝트 배경

반려견을 양육하는 보호자는 예방접종, 구충, 심장사상충 예방, 건강검진, 복약, 병원 방문, 사료 및 용품 구매 등 반복적인 관리 업무를 수행한다. 그러나 실제 생활에서는 이러한 정보가 캘린더, 메모장, 사진첩, 병원 영수증, 가계부 등에 분산되는 경우가 많다.

정보가 분산되면 보호자는 다음과 같은 문제를 경험한다.

- 예방접종, 구충, 복약, 검진 일정을 놓칠 수 있다.
- 반려견의 체중 변화, 증상 변화, 복약 이력, 병원 방문 이력을 장기적으로 파악하기 어렵다.
- 병원 방문 시 최근 증상과 이전 진료 내용을 정확히 설명하기 어렵다.
- 병원비, 사료비, 용품비 등 월별 반려견 지출 규모를 파악하기 어렵다.
- 갑작스러운 병원비에 대비하기 위한 비용 계획을 세우기 어렵다.
- 가족이 함께 반려견을 돌보는 경우 누가 어떤 기록을 관리했는지 파악하기 어렵다.

PawPlan은 이러한 문제를 해결하기 위해 반려견을 중심으로 건강관리 기록과 비용관리 정보를 통합한다. 단순히 데이터를 저장하는 앱이 아니라, 보호자가 “지금 무엇을 해야 하는지”, “최근 어떤 변화가 있었는지”, “앞으로 어느 정도 비용을 예상해야 하는지”를 확인할 수 있도록 설계하였다.

### 2.2 프로젝트 필요성

PawPlan의 필요성은 사용자 관점, 사회적 관점, 기술적 관점에서 정리할 수 있다.

| 관점 | 필요성 |
| --- | --- |
| 사용자 관점 | 보호자가 예방 일정, 증상 변화, 병원 방문, 지출 내역을 한 곳에서 관리할 필요가 있다. |
| 건강관리 관점 | 반려견은 스스로 상태를 설명할 수 없으므로 보호자의 장기 기록이 중요하다. |
| 비용관리 관점 | 반려견 양육비와 병원비는 변동성이 크므로 월별 지출과 예상 비용 확인이 필요하다. |
| 협업 관점 | 가족 단위 보호자가 함께 기록하고 조회할 수 있는 권한 관리가 필요하다. |
| 기술 교육 관점 | 모바일, 백엔드, DB, 배포, 테스트를 통합한 실서비스형 개발 경험을 제공한다. |

### 2.3 개념 설명

PawPlan은 `Paw`와 `Plan`을 결합한 이름이다. 반려견의 건강과 비용을 계획적으로 관리한다는 의미를 담고 있다. 시스템의 핵심 개념은 다음과 같다.

| 개념 | 설명 |
| --- | --- |
| 반려견 중심 데이터 구조 | 사용자 계정보다 반려견을 중심 엔터티로 두고 일정, 기록, 지출, 리포트를 연결 |
| 예방 중심 관리 | 예방접종, 구충, 검진, 미용, 복약 등 반복 케어 일정을 관리 |
| 통합 타임라인 | 건강 기록, 병원 방문, 지출 기록을 날짜순으로 통합 조회 |
| 비용 예측 | 실제 지출, 케어 일정, 반려견 프로필을 기준으로 월/6개월/연간 예상 비용 산출 |
| 병원 방문 리포트 | 최근 건강 기록과 병원 기록을 병원 방문 전 참고 자료로 요약 |
| 가족 공유 | owner/editor/viewer 역할을 구분하여 공동 보호자가 함께 관리 |
| 로컬 알림 | 서버 푸시 대신 기기 로컬 알림으로 MVP 리마인더 구현 |

### 2.4 구체적인 목표

본 프로젝트의 목표는 실제 Android 환경에서 동작하는 MVP를 구현하고, 백엔드 API와 데이터베이스까지 연동된 형태로 시연 가능한 시스템을 완성하는 것이다.

구체적인 목표는 다음과 같다.

- Flutter 기반 Android 모바일 앱 구현
- Express + TypeScript 기반 REST API 서버 구현
- PostgreSQL + Prisma 기반 데이터베이스 schema 및 migration 관리
- JWT 기반 회원가입, 로그인, 인증 기능 구현
- 반려견 등록, 프로필 수정, 삭제 영향도 확인, 가족 공유 권한 관리 구현
- 케어 일정 생성, 조회, 완료, 건너뛰기, 반복 일정 다음 회차 생성 구현
- 건강 상태, 복약 정보, 건강 기록, 병원 방문 기록, 지출 기록 CRUD 구현
- 병원 방문 첨부파일 업로드, 목록 조회, 인증 다운로드, 삭제 구현
- 건강 기록, 병원 방문 기록, 지출 기록을 통합 타임라인으로 제공
- 규칙 기반 비용 예측 및 병원 방문 리포트 구현
- Android Emulator 및 APK 기반 시연 가능 상태 확보
- API smoke test, Flutter 정적 분석, 모바일 통합 테스트 기반 검증

### 2.5 개발 범위와 제외 범위

| 구분 | 내용 |
| --- | --- |
| MVP 포함 | 회원가입/로그인, 반려견 등록, 가족 공유, 일정, 건강 기록, 병원 기록, 지출, 타임라인, 비용 예측, 방문 리포트, 로컬 알림 |
| MVP 제외 | 병원 예약 연동, 보험 청구 자동화, AI 진단, 서버 푸시 알림, 플레이스토어 정식 배포 |
| 향후 확장 | 보험 상품 추천, 병원 데이터 export, 서버 푸시, AI/통계 기반 비용 예측, 다기기 동기화 |

---

## 3. 설계

### 3.1 요구분석

#### 3.1.1 이해관계자

| 이해관계자 | 관심사 |
| --- | --- |
| 반려견 보호자 | 일정 누락 방지, 건강 기록 축적, 병원 방문 준비, 비용 확인 |
| 가족 보호자 | 같은 반려견 데이터 공동 관리, 역할별 권한 구분 |
| 수의사 | 보호자가 병원 방문 시 최근 증상과 기록을 명확히 전달하는 것 |
| 개발팀 | 명확한 API/DB 계약, 테스트 가능한 MVP, 배포 가능한 구조 |
| 평가자 | 캡스톤 결과물의 완성도, 기능 시연 가능성, 문서화 수준 |

#### 3.1.2 기능 요구사항

| ID | 요구사항 | 설명 | 우선순위 |
| --- | --- | --- | --- |
| FR-01 | 회원가입/로그인 | 이메일과 비밀번호 기반 계정 생성 및 JWT 인증 | 상 |
| FR-02 | 반려견 등록 | 이름, 견종, 생년월일, 성별, 체중 등 등록 | 상 |
| FR-03 | 반려견 프로필 관리 | 선택 반려견 조회, 수정, 삭제 영향도 확인 | 상 |
| FR-04 | 가족 공유 | owner/editor/viewer 역할 기반 멤버 관리 | 중 |
| FR-05 | 케어 일정 관리 | 예방접종, 구충, 검진 등 일정 조회/완료/건너뛰기 | 상 |
| FR-06 | 건강 상태/복약 관리 | 알레르기, 기저질환, 복약 정보 관리 | 중 |
| FR-07 | 건강 기록 | 체중, 증상, 식사, 산책, 메모 기록 | 상 |
| FR-08 | 병원 방문 기록 | 병원명, 방문 사유, 진단, 처방, 재방문 일정 기록 | 상 |
| FR-09 | 첨부파일 | 영수증, 처방전, 검사 결과 이미지 첨부 | 중 |
| FR-10 | 지출 기록 | 병원비, 사료비, 용품비 등 지출 기록 및 월별 요약 | 상 |
| FR-11 | 통합 타임라인 | 건강/병원/지출 기록을 날짜순 통합 조회 | 상 |
| FR-12 | 비용 예측 | 프로필, 일정, 지출 기반 예상 비용 계산 | 중 |
| FR-13 | 병원 방문 리포트 | 최근 기록을 병원 방문 전 참고용으로 요약 | 중 |
| FR-14 | 로컬 알림 | pending 일정 기반 기기 로컬 알림 예약 | 중 |

#### 3.1.3 비기능 요구사항

| ID | 요구사항 | 설계 반영 |
| --- | --- | --- |
| NFR-01 보안 | 비밀번호 평문 저장 금지, 인증된 API 접근 | bcrypt, JWT, Authorization 헤더 |
| NFR-02 개인정보 | 건강 기록과 첨부파일은 민감 정보로 취급 | 인증 기반 다운로드, 권한 검증 |
| NFR-03 신뢰성 | API 오류 응답 형식 통일 | `success`, `data`, `error` 구조 |
| NFR-04 유지보수성 | DB 구조와 API 명세를 코드와 함께 관리 | Prisma migration, Markdown 문서 |
| NFR-05 확장성 | 가족 공유, 보험 연동, 서버 푸시 확장 가능 | role 기반 멤버십, 모듈 분리 |
| NFR-06 사용성 | 모바일에서 빠르게 주요 정보를 파악 | 탭 기반 UI, 홈 대시보드 |
| NFR-07 테스트 가능성 | 주요 사용자 흐름 자동 검증 가능 | E2E smoke test, Flutter integration test |
| NFR-08 배포 가능성 | 로컬 개발과 클라우드 배포 모두 고려 | Docker Compose, Railway 설정 |

#### 3.1.4 요구사항 추적성 매트릭스

| 요구사항 | 설계 요소 | 구현 모듈 | 테스트 |
| --- | --- | --- | --- |
| FR-01 | 인증 구조 | `authRoutes.ts`, `auth.ts`, `ApiClient.login` | 로그인 API, 앱 로그인 |
| FR-02 | 온보딩 흐름 | `POST /onboarding/dogs`, Flutter 온보딩 화면 | 반려견 등록 테스트 |
| FR-05 | 일정 모델 | `care_schedules`, `carePlan.ts` | 일정 조회/완료/건너뛰기 |
| FR-07 | 건강 기록 모델 | `health_logs`, Records tab | 건강 기록 CRUD |
| FR-08 | 병원 기록 모델 | `medical_visits`, upload route | 병원 기록 CRUD |
| FR-10 | 지출 모델 | `expenses`, 월별 요약 API | 지출 생성/요약 |
| FR-11 | 통합 조회 모델 | timeline API, Records tab | 필터별 타임라인 |
| FR-12 | 예측 엔진 | `costForecast.ts` | 비용 재계산 테스트 |
| FR-13 | 리포트 엔진 | `visitReport.ts` | 리포트 생성 테스트 |
| NFR-01 | 인증/권한 | `requireAuth`, `requireDogAccess` | 권한 없는 접근 테스트 |
| NFR-07 | 테스트 전략 | `e2e-smoke.mjs`, integration test | smoke/integration test |

### 3.2 구성도

#### 3.2.1 전체 시스템 구성도

```mermaid
flowchart TD
    User["반려견 보호자"] --> Mobile["Flutter Android App"]
    Mobile -->|REST API / JSON / JWT| API["Express + TypeScript API Server"]
    API -->|Prisma Client| DB["PostgreSQL"]
    API --> FileStore["Local Upload Storage / Railway Volume"]
    Mobile --> Notify["Device Local Notification"]
    API --> Domain["Domain Services<br/>CarePlan / CostForecast / VisitReport"]
```

각 구성요소의 책임은 다음과 같다.

| 구성요소 | 책임 |
| --- | --- |
| Flutter App | 화면 표시, 입력 검증, API 호출, 세션 저장, 로컬 알림 예약 |
| Express API | 인증/인가, 요청 검증, 비즈니스 로직 실행, 응답 표준화 |
| Prisma | DB schema와 TypeScript 코드 사이의 ORM 계층 |
| PostgreSQL | 영속 데이터 저장, 관계형 제약 관리 |
| Domain Services | 케어 일정 생성, 비용 예측, 방문 리포트 생성 |
| Upload Storage | 병원 방문 첨부파일 저장 |

#### 3.2.2 배포 구성도

```mermaid
flowchart LR
    DevPC["개발 PC"] --> Docker["Docker PostgreSQL"]
    DevPC --> Emulator["Android Emulator"]
    Emulator --> LocalAPI["Local API<br/>10.0.2.2:4000"]
    LocalAPI --> Docker

    GitHub["GitHub Repository"] --> Railway["Railway Backend"]
    Railway --> RailwayDB["Railway PostgreSQL"]
    Android["Android APK"] --> Railway
```

로컬 개발 환경에서는 Android Emulator가 호스트 PC의 백엔드에 접근하기 위해 `http://10.0.2.2:4000/api/v1`을 사용한다. 배포 환경에서는 Railway 도메인을 API base URL로 지정하여 APK를 다시 빌드할 수 있다.

### 3.3 개념설계

#### 3.3.1 주요 사용자 흐름

```mermaid
flowchart LR
    A["회원가입 / 로그인"] --> B["반려견 등록"]
    B --> C["기본 케어 일정 생성"]
    C --> D["홈 대시보드"]
    D --> E["일정 완료 / 건너뛰기"]
    D --> F["건강 / 병원 / 지출 기록"]
    F --> G["통합 타임라인"]
    F --> H["비용 예측"]
    F --> I["병원 방문 리포트"]
```

#### 3.3.2 유스케이스

| Use Case | Actor | Precondition | Main Flow | Postcondition |
| --- | --- | --- | --- | --- |
| UC-01 로그인 | 보호자 | 계정이 존재함 | 이메일/비밀번호 입력 → 서버 인증 → JWT 저장 | 인증된 세션 생성 |
| UC-02 반려견 등록 | 보호자 | 로그인됨 | 프로필 입력 → 서버 저장 → 기본 일정 생성 | 반려견 대시보드 접근 가능 |
| UC-03 일정 처리 | 보호자 | 반려견 선택됨 | 일정 조회 → 완료/건너뛰기 | 상태 변경, 반복 일정 다음 회차 생성 |
| UC-04 건강 기록 | 보호자 | 반려견 선택됨 | 건강 로그 입력 → 저장 → 목록 조회 | 건강 기록 축적 |
| UC-05 병원 방문 기록 | 보호자 | 반려견 선택됨 | 방문 내용 입력 → 필요 시 첨부파일 업로드 | 병원 이력 저장 |
| UC-06 지출 기록 | 보호자 | 반려견 선택됨 | 금액/카테고리 입력 → 월별 요약 갱신 | 비용 관리 가능 |
| UC-07 리포트 생성 | 보호자 | 기록 데이터 존재 | 리포트 생성 요청 → 요약 결과 표시 | 병원 방문 준비 자료 생성 |
| UC-08 가족 공유 | owner | 공유 대상 계정 존재 | 이메일로 초대 → 역할 지정 | 공동 관리 가능 |

#### 3.3.3 데이터 개념 모델

```mermaid
erDiagram
    USERS ||--o{ DOGS : owns
    USERS ||--o{ DOG_MEMBERSHIPS : joins
    DOGS ||--o{ DOG_MEMBERSHIPS : shared_with
    DOGS ||--o{ CARE_SCHEDULES : has
    DOGS ||--o{ HEALTH_LOGS : records
    DOGS ||--o{ MEDICAL_VISITS : visits
    MEDICAL_VISITS ||--o{ MEDICAL_VISIT_ATTACHMENTS : attaches
    DOGS ||--o{ EXPENSES : spends
    DOGS ||--o{ COST_FORECASTS : forecasts
    DOGS ||--o{ VISIT_REPORTS : reports
```

### 3.4 상세설계 / 구현 목표

#### 3.4.1 H/W 설계

본 프로젝트는 소프트웨어 중심 작품이므로 별도 PCB, 센서, MCU 등의 하드웨어 회로는 사용하지 않는다. H/W는 개발 및 시연 장비를 의미한다.

| 항목 | 사양/역할 |
| --- | --- |
| 개발 PC | Flutter, Node.js, Docker, Android SDK 실행 |
| Android Emulator | 앱 화면 및 API 연동 테스트 |
| Android 스마트폰 | APK 실기기 설치 테스트 |
| 네트워크 | 에뮬레이터/실기기에서 백엔드 API 접근 |
| 서버 환경 | 로컬 개발은 PC, 배포는 Railway 고려 |

#### 3.4.2 S/W 아키텍처 설계

PawPlan은 3계층 구조를 따른다.

| 계층 | 구성 | 역할 |
| --- | --- | --- |
| Presentation Layer | Flutter UI | 사용자 입력, 화면 표시, 상태 전환 |
| Application/API Layer | Express Routes, Auth Middleware | 요청 검증, 인증/인가, 도메인 서비스 호출 |
| Data Layer | Prisma, PostgreSQL | 데이터 저장, 관계 관리, migration |

백엔드 내부는 다음 방식으로 책임을 분리하였다.

| 모듈 | 책임 |
| --- | --- |
| `auth.ts` | 비밀번호 해싱, JWT 발급/검증, 인증 미들웨어 |
| `routes/appRoutes.ts` | 앱 기능 REST API 라우팅 |
| `domain/carePlan.ts` | 기본 케어 일정 생성 및 반복 일정 처리 |
| `domain/costForecast.ts` | 룰 기반 비용 예측 |
| `domain/visitReport.ts` | 병원 방문 리포트 생성 |
| `prisma.ts` | Prisma Client 단일 인스턴스 관리 |
| `scripts/e2e-smoke.mjs` | API 주요 흐름 자동 검증 |

#### 3.4.3 모듈별 입출력 설계

| 모듈 | Input | Processing | Output |
| --- | --- | --- | --- |
| 인증 모듈 | 이메일, 비밀번호 | 사용자 조회, bcrypt 검증, JWT 발급 | access token, 사용자 정보 |
| 반려견 모듈 | 반려견 프로필 | DB 저장, owner 멤버십 생성 | dog object |
| 일정 모듈 | dogId, scheduleId | 일정 조회/상태 변경/다음 회차 생성 | schedule list/status |
| 건강 기록 모듈 | logType, title, value, date | 권한 검증 후 저장 | health log |
| 병원 기록 모듈 | hospital, reason, diagnosis, files | 방문 정보 저장, 첨부파일 저장 | medical visit |
| 지출 모듈 | amount, category, date | 지출 저장, 월별 집계 | expense, monthly summary |
| 타임라인 모듈 | dogId, type filter | health/medical/expense 통합 정렬 | timeline items |
| 비용 예측 모듈 | profile, schedules, expenses | 룰 기반 비용 계산 | forecast |
| 리포트 모듈 | recent logs/visits/expenses | 병원 방문 전 요약 생성 | visit report |

#### 3.4.4 권한 설계

PawPlan은 반려견 공유 기능을 위해 역할 기반 권한을 적용한다.

| 역할 | 조회 | 추가/수정 | 삭제 | 멤버 관리 |
| --- | --- | --- | --- | --- |
| owner | 가능 | 가능 | 가능 | 가능 |
| editor | 가능 | 가능 | 제한 | 불가 |
| viewer | 가능 | 불가 | 불가 | 불가 |

권한 검증은 API 서버에서 수행한다. 모바일 화면에서 버튼을 비활성화하더라도 서버 검증을 반드시 거치도록 설계하였다.

#### 3.4.5 비용 예측 설계

비용 예측은 AI 기반이 아니라 룰 기반 모델로 설계하였다.

선택 이유:

- MVP 단계에서 충분한 학습 데이터가 없다.
- 비용 예측 결과는 보호자에게 설명 가능해야 한다.
- 건강/의료 판단처럼 오해될 위험을 줄여야 한다.
- 계산식 수정과 테스트가 빠르다.
- 이후 실제 데이터가 쌓이면 통계/AI 모델로 확장할 수 있다.

입력 요소:

- 반려견 나이, 체중, 품종, 활동량
- 예방 일정
- 최근 지출 카테고리와 금액
- 병원 방문 이력
- 건강 상태 및 복약 정보

출력:

- 월 예상 비용
- 6개월 예상 비용
- 연간 예상 비용
- 비용 산출 근거 및 confidence level

### 3.5 실험 계획 / Test 계획

#### 3.5.1 테스트 전략

소프트웨어 공학의 검증/검토 관점에서 테스트를 다음 단계로 나누었다.

| 단계 | 목적 | 대상 |
| --- | --- | --- |
| 단위 테스트 | 개별 함수/서비스 동작 확인 | local notification service, domain logic |
| API 테스트 | 백엔드 API 입출력 검증 | auth, dogs, schedules, records, forecast |
| 통합 테스트 | DB/API/앱 흐름 확인 | Flutter integration test |
| E2E smoke test | 핵심 사용자 흐름 자동 검증 | demo account flow |
| 수동 시연 테스트 | 발표 환경에서 실제 동작 확인 | Android Emulator |

#### 3.5.2 테스트 패턴

| Test ID | Test Pattern | Input | Expected Output |
| --- | --- | --- | --- |
| T-01 | 정상 로그인 | `demo@pawplan.kr/password123` | JWT token, 홈 진입 |
| T-02 | 잘못된 로그인 | wrong password | 401 error, 안내 메시지 |
| T-03 | 반려견 조회 | valid token | dog list |
| T-04 | 반려견 등록 | name, breed, sex, weight | new dog, default schedules |
| T-05 | 일정 완료 | scheduleId | status `done`, next occurrence |
| T-06 | 일정 건너뛰기 | scheduleId | status `skipped`, next occurrence |
| T-07 | 건강 기록 생성 | logType, title, value | created health log |
| T-08 | 병원 방문 생성 | hospital, reason, date | created medical visit |
| T-09 | 지출 생성 | amount, category | expense list, monthly summary |
| T-10 | 타임라인 필터 | type=`health/medical/expense` | filtered timeline |
| T-11 | 비용 재계산 | dogId | forecast result |
| T-12 | 리포트 생성 | dogId | visit report summary |
| T-13 | 권한 없는 수정 | viewer token | 403/404 equivalent failure |
| T-14 | 서버 미실행 | app login | socket/server error message |

#### 3.5.3 Demo 시연 계획

1. Docker PostgreSQL 실행
2. Express 백엔드 실행
3. Android Emulator 실행
4. 데모 계정 로그인
5. 반려견 `초코` 홈 대시보드 확인
6. 반려견 프로필과 가족 공유 확인
7. 케어 일정 완료/건너뛰기 시연
8. 건강 기록, 병원 방문, 지출 기록 확인
9. 통합 타임라인 필터 전환
10. 비용 예측 및 병원 방문 리포트 확인

---

## 4. 구현

### 4.1 H/W 구현

본 프로젝트는 소프트웨어 중심 작품이므로 별도 하드웨어 회로도는 없다. 대신 다음 실행 환경을 구축하였다.

| 구분 | 구현 내용 |
| --- | --- |
| 개발 PC | Windows 환경에서 Flutter, Node.js, Docker Desktop, Android SDK 사용 |
| Android Emulator | `PawPlan_API36`, API 36 기반 테스트 |
| DB 실행 환경 | Docker Compose로 PostgreSQL 컨테이너 실행 |
| 실기기 배포 | APK 파일 생성 후 Android 기기 설치 가능 |

### 4.2 S/W 구현

#### 4.2.1 1차 모델 / 실험 test

1차 모델은 기획과 골격 구현 단계이다.

구현 내용:

- Flutter 프로젝트 생성
- Express 서버 기본 구조 생성
- PostgreSQL schema 초안 작성
- Prisma migration 구성
- 회원가입/로그인 API 초안 구현
- 로그인 화면과 API client 초안 구현

실험 test:

- `/health` API 응답 확인
- `POST /auth/login` 응답 확인
- Android Emulator에서 `10.0.2.2:4000` 접근 확인

#### 4.2.2 2차 모델 / 실험 test

2차 모델은 MVP 핵심 기능 구현 단계이다.

구현 내용:

- 반려견 등록 및 온보딩 초기화
- owner 멤버십 생성 및 가족 공유 기능
- 케어 일정 자동 생성, 조회, 완료, 건너뛰기
- 건강 상태, 복약 정보, 건강 로그 CRUD
- 병원 방문 기록 및 첨부파일 관리
- 지출 기록 및 월별 요약
- 비용 예측 및 병원 방문 리포트

실험 test:

- 데모 seed 데이터 생성
- API smoke test
- Flutter analyze/test
- Android Emulator 앱 실행
- 로그인 후 홈 대시보드 확인

#### 4.2.3 최종 모델

최종 모델은 통합 흐름 검증이 가능한 Android MVP이다.

최종 구현 범위:

- 이메일 회원가입/로그인/JWT 인증
- 반려견 등록, 수정, 삭제, 삭제 영향도 확인
- 가족 공유 멤버 관리(owner/editor/viewer)
- 케어 일정 생성, 완료, 건너뛰기, 반복 일정 다음 회차 생성
- 건강 상태, 복약 정보, 건강 기록 관리
- 병원 방문 기록 및 첨부파일 관리
- 지출 기록 및 월별 요약
- 통합 타임라인 필터
- 룰 기반 비용 예측
- 병원 방문 리포트
- 로컬 알림 동기화

### 4.3 디렉토리 구성도

```text
backend/
  src/
    auth.ts
    env.ts
    http.ts
    index.ts
    prisma.ts
    routes/
      authRoutes.ts
      appRoutes.ts
    domain/
      carePlan.ts
      costForecast.ts
      visitReport.ts
      collaboration.ts
  prisma/
    schema.prisma
    migrations/
  scripts/
    seed-demo.ts
    e2e-smoke.mjs

mobile/
  lib/
    main.dart
    api/
      api_client.dart
    services/
      local_notification_service.dart
  integration_test/
    app_flow_test.dart
  test/
```

### 4.4 핵심 source code 설명

#### 4.4.1 반려견 접근 권한 확인

```ts
async function requireDogAccess(ownerId: bigint, dogId: bigint) {
  const dog = await prisma.dog.findFirst({
    where: {
      id: dogId,
      OR: [
        { primaryOwnerId: ownerId },
        { memberships: { some: { userId: ownerId, status: "active" } } },
      ],
    },
  });
  if (!dog) {
    throw new HttpError(404, "NOT_FOUND", "dog not found");
  }
  return dog;
}
```

이 코드는 사용자가 특정 반려견 데이터에 접근할 수 있는지 확인한다. 주 보호자이거나 활성 가족 멤버인 경우에만 접근을 허용한다. 권한이 없는 경우 `404 NOT_FOUND`를 반환하여 다른 사용자의 데이터 존재 여부를 노출하지 않는다.

#### 4.4.2 쓰기 권한 확인

```ts
async function requireDogWriteAccess(userId: bigint, dogId: bigint) {
  const dog = await prisma.dog.findFirst({
    where: {
      id: dogId,
      OR: [
        { primaryOwnerId: userId },
        {
          memberships: {
            some: {
              userId,
              status: "active",
              role: { in: ["owner", "editor"] },
            },
          },
        },
      ],
    },
  });
  if (!dog) {
    throw new HttpError(404, "NOT_FOUND", "dog not found");
  }
  return dog;
}
```

viewer는 조회만 가능하고 owner/editor만 생성·수정 기능을 수행할 수 있도록 서버에서 검증한다. 모바일 UI에서 버튼을 숨기는 것만으로는 보안이 충분하지 않기 때문에 백엔드 권한 검증을 별도로 두었다.

#### 4.4.3 Flutter API Client 로그인

```dart
Future<JsonMap> login({
  required String email,
  required String password,
}) async {
  final data = await _request<JsonMap>(
    'POST',
    '/auth/login',
    body: {'email': email, 'password': password},
  );
  _accessToken = data['accessToken'] as String?;
  return data;
}
```

로그인 성공 시 서버가 반환한 access token을 API client 내부 상태에 저장한다. 이후 `_request` 메서드가 Authorization 헤더를 자동으로 붙여 인증 API를 호출한다.

#### 4.4.4 비용 예측 엔진

```ts
// costForecast.ts
// 품종, 나이, 체중, 건강 상태, 방문 기록을 조합해 월별 또는 연간 예상 비용과 근거를 계산한다.
```

비용 예측은 AI 기반이 아니라 룰 기반 모델이다. MVP 단계에서 학습 데이터가 부족하고, 보호자에게 계산 근거를 설명할 수 있어야 하기 때문이다. 예방 일정, 최근 지출, 병원 방문 기록, 건강 상태 등을 기준으로 예상 비용을 계산한다.

#### 4.4.5 로컬 알림 정책

서버 푸시나 FCM은 MVP 범위에서 제외하고, 앱이 pending 상태의 케어 일정을 조회한 뒤 `flutter_local_notifications`로 기기 로컬 알림을 예약한다. 이 방식은 백엔드 복잡도를 줄이면서도 예방 일정 리마인더 기능을 제공할 수 있다.

---

## 5. 실험 결과 및 분석(검토)

### 5.1 정상동작 테스트 결과

| 항목 | 결과 | 분석 |
| --- | --- | --- |
| 회원가입/로그인 | 정상 | JWT 발급 후 인증 API 호출 가능 |
| 반려견 등록 | 정상 | 등록 후 owner 멤버십 및 기본 일정 생성 |
| 가족 공유 | 정상 | 멤버 추가, 역할 변경, 제거 가능 |
| 홈 대시보드 | 정상 | 이번 달 지출, 예정 일정, 예상 비용 표시 |
| 케어 일정 | 정상 | 조회, 완료, 건너뛰기 가능 |
| 건강 기록 | 정상 | 생성, 수정, 삭제 가능 |
| 병원 방문 기록 | 정상 | 진료 내용과 첨부파일 관리 가능 |
| 지출 기록 | 정상 | 월별 요약과 비용 예측에 반영 |
| 통합 타임라인 | 정상 | 건강/병원/지출 필터 전환 가능 |
| 비용 예측 | 정상 | 룰 기반 예상 비용과 이력 표시 |
| 방문 리포트 | 정상 | 최근 기록 기반 요약 생성 |
| 로컬 알림 | 부분 정상 | 기기 권한이 허용된 경우 pending 일정 동기화 가능 |

### 5.2 비정상동작 테스트 결과

| 상황 | 기대 결과 | 분석 |
| --- | --- | --- |
| 잘못된 비밀번호 입력 | 로그인 실패 메시지 | 인증 실패 응답 처리 필요 |
| 백엔드 서버 미실행 | socket/server error | 서버 실행 여부와 API URL 확인 필요 |
| Emulator에서 localhost 사용 | 연결 실패 | Android Emulator는 `10.0.2.2` 사용 |
| 권한 없는 반려견 수정 | 실패 응답 | 서버 권한 검증 필요 |
| 필수 입력값 누락 | validation error | 프론트/백엔드 양쪽 검증 필요 |
| 첨부파일 용량 초과 | 업로드 실패 | 파일 크기 제한 안내 필요 |
| DB migration 누락 | API 오류 | 실행 전 migration 적용 필요 |

### 5.3 테스트 커맨드 및 결과 기록

| 테스트 | 명령 | 기대 결과 |
| --- | --- | --- |
| 백엔드 빌드 | `npm run build` | TypeScript compile 성공 |
| DB migration | `npx prisma migrate deploy` | migration 적용 |
| 데모 데이터 | `npm run seed:demo` | demo 계정 및 반려견 생성 |
| API smoke test | `npm run smoke:e2e` | 주요 API 흐름 통과 |
| Flutter 정적 분석 | `flutter analyze` | No issues found |
| Flutter 테스트 | `flutter test` | widget/service test 통과 |
| Android 실행 | `flutter run -d emulator-5554` | 앱 설치 및 실행 |

### 5.4 동작 화면 자료

최종 제출 시 다음 정지영상과 동영상을 첨부한다.

| 자료 | 내용 |
| --- | --- |
| 정지영상 1 | 로그인 화면 |
| 정지영상 2 | 반려견 홈 대시보드 |
| 정지영상 3 | 가족 공유 다이얼로그 |
| 정지영상 4 | 기록 탭 통합 타임라인 |
| 정지영상 5 | 리포트 탭 비용 예측/방문 리포트 |
| 동영상 1 | 로그인부터 홈 화면 진입 |
| 동영상 2 | 건강 기록/지출 기록 추가 |
| 동영상 3 | 병원 방문 리포트 생성 |

### 5.5 결과 분석

PawPlan MVP는 반려견 건강관리와 비용관리를 하나의 흐름으로 연결한다는 목표를 충족하였다. 특히 홈 대시보드, 통합 타임라인, 비용 예측, 병원 방문 리포트는 개별 기록을 단순 저장하는 수준을 넘어 보호자가 최근 상태와 비용 흐름을 이해하는 데 도움을 준다.

개선이 필요한 점은 다음과 같다.

- 비용 예측은 룰 기반이므로 실제 사용자 데이터가 쌓이기 전까지 정밀도에 한계가 있다.
- 로컬 알림은 기기 단위 기능이므로 다기기 동기화에는 한계가 있다.
- 첨부파일은 운영 배포 시 Railway Volume 또는 외부 스토리지 설정이 필요하다.
- 의료 판단 기능이 아니므로 사용자에게 보조 도구임을 명확히 안내해야 한다.
- 다양한 Android 기기 해상도에서 UI 반응형 검증이 더 필요하다.

---

## 6. 결론

PawPlan은 반려견 보호자가 예방 일정, 건강 기록, 병원 방문 기록, 지출 내역, 비용 예측을 하나의 앱에서 관리할 수 있도록 구현한 모바일 케어 관리 시스템이다. Flutter Android 앱, Express REST API, PostgreSQL 데이터베이스를 연동하여 실제 시연 가능한 MVP를 구축하였다.

본 프로젝트의 주요 성과는 다음과 같다.

- 반려견 중심 데이터 구조를 설계하고 구현하였다.
- 사용자 인증과 반려견별 권한 관리를 적용하였다.
- 케어 일정, 건강 기록, 병원 기록, 지출 기록을 하나의 흐름으로 연결하였다.
- 통합 타임라인과 병원 방문 리포트로 기록 활용성을 높였다.
- 규칙 기반 비용 예측으로 설명 가능한 비용 계획 기능을 제공하였다.
- 모바일 앱, 백엔드, DB, 테스트, 배포 준비를 모두 포함한 실서비스형 구조를 경험하였다.

향후에는 보험 연계, 병원 자료 export, 서버 푸시 알림, AI/통계 기반 비용 예측, 다기기 동기화를 추가하여 서비스 완성도를 높일 수 있다.

---

## 7. 참고문헌

[1] 농림축산식품부. (2026). 「2025년 반려동물 양육현황 조사」 보도자료. https://www.mafra.go.kr/bbs/home/792/594753/download.do

[2] KB금융지주 경영연구소. (2025). 「2025 한국 반려동물 보고서」. https://kbthink.com/investment/deepdive/research/250629-1.html

[3] AAHA/AVMA Preventive Healthcare Task Force. (2011). *AAHA-AVMA Canine Preventive Healthcare Guidelines*. https://www.aaha.org/wp-content/uploads/2019/05/caninepreventiveguidelines_ppph.pdf

[4] Creevy, K. E., et al. (2019). 2019 AAHA Canine Life Stage Guidelines. *Journal of the American Animal Hospital Association, 55*(6), 267-290. https://doi.org/10.5326/JAAHA-MS-6999

[5] Chandler, M., et al. (2017). Obesity and associated comorbidities in people and companion animals: A One Health perspective. *Journal of Comparative Pathology, 156*(4), 296-309. https://doi.org/10.1016/j.jcpa.2017.03.006

[6] Thakkar, J., et al. (2016). Mobile telephone text messaging for medication adherence in chronic disease: A meta-analysis. *JAMA Internal Medicine, 176*(3), 340-349. https://doi.org/10.1001/jamainternmed.2015.7667

[7] Flutter. (2026). *Flutter documentation*. https://docs.flutter.dev/

[8] Express. (2026). *Express - Node.js web application framework*. https://expressjs.com/

[9] PostgreSQL Global Development Group. (2026). *PostgreSQL Documentation*. https://www.postgresql.org/docs/

[10] Prisma. (2026). *PostgreSQL database connector*. https://www.prisma.io/docs/v6/orm/overview/databases/postgresql

[11] flutter_local_notifications. (2026). *Package documentation*. https://pub.dev/packages/flutter_local_notifications

[12] PawPlan 내부 산출물: `pawplan-api-spec.md`, `pawplan-db-design.md`, `backend/README.md`, `mobile/README.md`

---

## 8. 매뉴얼(사용설명서)

### 8.1 설치, 환경구축

#### 8.1.1 H/W

- Windows 개발 PC
- Android Emulator 또는 Android 스마트폰
- 인터넷 연결

#### 8.1.2 S/W

- Flutter SDK: `H:\tools\flutter`
- Android SDK: `H:\Android\Sdk`
- Node.js
- Docker Desktop
- PostgreSQL Docker image
- Git

#### 8.1.3 백엔드 실행

```powershell
cd H:\programming\jonsulpu
docker compose up -d postgres

cd H:\programming\jonsulpu\backend
npm install
npx prisma migrate deploy
npm run seed:demo
npm run dev
```

정상 확인:

```powershell
Invoke-RestMethod http://localhost:4000/health
```

정상 응답:

```json
{
  "ok": true
}
```

#### 8.1.4 Android Emulator 실행

```powershell
cd H:\programming\jonsulpu\mobile
flutter emulators --launch PawPlan_API36
flutter devices
```

#### 8.1.5 앱 실행

```powershell
cd H:\programming\jonsulpu\mobile
flutter pub get
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:4000/api/v1
```

#### 8.1.6 APK 빌드

```powershell
cd H:\programming\jonsulpu\mobile
flutter build apk --debug --dart-define=API_BASE_URL=http://10.0.2.2:4000/api/v1
```

APK 위치:

```text
mobile/build/app/outputs/flutter-apk/app-debug.apk
```

### 8.2 사용법 설명

#### 8.2.1 로그인

데모 계정:

```text
Email: demo@pawplan.kr
Password: password123
```

1. 앱 실행
2. 이메일과 비밀번호 입력
3. 로그인 버튼 클릭
4. 홈 대시보드 진입

#### 8.2.2 반려견 관리

1. 반려견이 없으면 온보딩 화면에서 반려견 등록
2. 이름, 견종, 생년월일, 성별, 체중 입력
3. 등록 완료 후 홈 화면에서 반려견 정보 확인
4. 필요 시 프로필 수정 또는 삭제

#### 8.2.3 가족 공유

1. 선택 반려견 헤더에서 가족 공유 메뉴 선택
2. 초대할 사용자의 이메일 입력
3. 역할 선택: viewer, editor, owner
4. 필요 시 역할 변경 또는 멤버 제거

#### 8.2.4 케어 일정 관리

1. 홈 화면에서 예정 일정 확인
2. 일정 상세 확인
3. 완료 또는 건너뛰기 선택
4. 반복 일정은 다음 회차가 이어서 생성됨

#### 8.2.5 기록 관리

1. 기록 탭 이동
2. 건강 기록, 병원 방문, 지출 기록 추가
3. 목록에서 수정 또는 삭제
4. 통합 타임라인에서 날짜순 흐름 확인

#### 8.2.6 정보 관리

1. 정보 탭 이동
2. 건강 상태 등록
3. 복약 정보 등록
4. 병원 방문 시 참고 자료로 활용

#### 8.2.7 리포트 및 비용 예측

1. 리포트 탭 이동
2. 병원 방문 리포트 생성
3. 비용 예측 재계산
4. 월/6개월/연간 예상 비용 확인

### 8.3 문제 발생시 해결 방법(Trouble Shooting)

| 문제 | 원인 | 해결 방법 |
| --- | --- | --- |
| Android 로그인 시 socket error | 백엔드 서버 미실행 또는 주소 오류 | `npm run dev` 실행, API URL을 `10.0.2.2:4000`으로 설정 |
| `/health` 응답 없음 | 서버가 포트 4000에서 실행되지 않음 | `Get-NetTCPConnection -LocalPort 4000` 확인 |
| DB 연결 실패 | PostgreSQL 컨테이너 미실행 | `docker compose up -d postgres` 실행 |
| Prisma 오류 | migration 미적용 또는 client 미생성 | `npx prisma migrate deploy`, `npm run prisma:generate` 실행 |
| 데모 계정 로그인 실패 | seed 데이터 없음 | `npm run seed:demo` 실행 |
| 에뮬레이터가 보이지 않음 | AVD 미실행 | `flutter emulators --launch PawPlan_API36` 실행 |
| 실기기에서 서버 접속 실패 | `10.0.2.2`는 에뮬레이터 전용 주소 | PC LAN IP 사용 또는 `adb reverse tcp:4000 tcp:4000` 적용 |
| 알림이 표시되지 않음 | Android 알림 권한 거부 | 앱 알림 권한 허용 후 일정 동기화 |
| 첨부파일 업로드 실패 | 파일 크기 초과 또는 서버 저장 경로 문제 | 8MB 이하 파일 사용, `UPLOAD_ROOT` 확인 |

---

## 부록 A. 제출 전 확인 항목

- `[학번 기입]`, `[담당교수명 기입]` 수정
- 실제 제출 날짜 확인
- 발표용 정지영상/동영상 캡처 삽입
- 최종 실행 환경과 배포 URL 반영
- `flutter analyze`, `flutter test`, `npm run build`, `npm run smoke:e2e` 결과 갱신

