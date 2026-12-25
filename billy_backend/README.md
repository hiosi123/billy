# billy_backend

Billy 건물 관리비 시스템 — NestJS 11 + TypeORM + PostgreSQL.

## 실행
```bash
npm install
cp .env.example .env     # DB / JWT 설정
npm run start:dev        # watch 모드, http://localhost:3000/api/v1
npm run build && npm start
```

## 구조 (모듈 = 기능 1개)
```
src/
├── main.ts                 globalPrefix=api/v1, CORS, ValidationPipe
├── app.module.ts           모듈 조립 (BillHistories 를 Bills 보다 먼저 등록)
├── config/database.config  PostgreSQL TypeORM (synchronize:false)
├── common/                 decimal transformer, sha256, logger, @CurrentUser
├── auth/                   JWT + SHA-256 로그인 (기존 계정 호환)
├── users/ buildings/ floors/ rooms/ building-fees/ bill-histories/
└── bills/                  검침입력·관리비계산·엑셀
    ├── bill-calc.ts        계산 코어 (기존 Go 공식 1:1)
    ├── bills.service.ts    insertMeasure / calculate / getByCondition
    └── excel.service.ts    exceljs 템플릿 치환
```

## 데이터 보존
- `synchronize:false` 고정. 스키마 변경은 `sql/migrations/*.sql`(멱등).
- 엔티티는 기존 snake_case 컬럼에 `@Column({ name })` 로 정확히 매핑.
- DECIMAL 컬럼은 `DecimalTransformer` 로 number 변환(문자열 직렬화 버그 방지).

## 주요 엔드포인트 (모두 `/api/v1` prefix)
| Method | Path | 설명 |
|---|---|---|
| POST | `/auth/login` | 로그인 (JWT 발급) |
| GET | `/buildings` `/buildings/user` | 건물 목록 / 내 건물 |
| GET | `/floors/buildings/:id` | 건물의 층 |
| GET | `/rooms/buildings/:id` | 건물의 호실(+floor 조인) |
| POST | `/bills/measurements` | 검침값 입력 → 사용량 계산 |
| POST | `/bills/calculate` | 관리비 계산 |
| POST | `/bills/excel` | 호실별 명세서 엑셀 다운로드 |
| GET/POST | `/building-fees/...` | 건물 고정 관리비 |
| GET/POST | `/bills/histories/...` | 확정 명세 보관 |

## 사진 읽기 요청 (서버는 AI 를 부르지 않는다)
고지서 · 손글씨 검침표 · 계량기 중 어떤 사진이든 올리면 읽기 루틴이 가져가 읽고 답을 올린다.
답은 늘 같은 모양(`read-requests/read-answer.ts` 의 `ReadAnswer`)이고, 사람이 확인해 저장하기 전까지 `read_requests` 에만 있다.

| 누가 | Method · Path | 설명 |
|---|---|---|
| 화면 | POST `/buildings/:id/months/:month/read-requests` `{photos, hint?}` | 읽기 부탁. 계량기 칸에서 찍었으면 `hint: {meterId, type}` |
| 화면 | GET `/buildings/:id/months/:month/read-requests` | `{enabled, requests}` — 그달 요청, 새것부터(상태 · 답 · 검산). 루틴 키가 없으면 `enabled: false` |
| 화면 | DELETE `/buildings/:id/months/:month/read-requests/:requestId` | 저장하지 않을 요청을 사진과 함께 지움. 정산에 쓰인 사진은 남긴다. 버킷 키에 `s3:DeleteObject` 권한이 없으면 사진은 남는다 |
| 루틴 | POST `/runner/read-requests/claim` | 하나 집기(10분 빌림, 3번까지). 사진 · 고지서 칸 · 계량기와 지난 지침 · 지난 고지서 견본 |
| 루틴 | POST `/runner/read-requests/:id/check` · `/result` · `/fail` | 검산만 · 답 올리기 · 못 읽음 |

- 루틴은 `Authorization: Bearer <READ_RUNNER_TOKEN>` 으로 부른다. 키가 없으면 루틴 길은 닫혀 있다(503).
- 루틴이 읽는 법과 부르는 스크립트는 `.claude/skills/read-photos/` 에 있다.
- `READ_ROUTINE_FIRE_URL` · `READ_ROUTINE_FIRE_TOKEN` 이 있으면 새 요청이 올 때 클라우드 작업을 깨운다. 읽는 중이거나 방금 깨웠으면 다시 깨우지 않는다.

## 사진 주소
DB 에는 서명 없는 원래 주소만 두고, 응답으로 나갈 때 6시간짜리 서명 주소로 바꾼다(`upload/photo-url.service.ts`).
S3 키에 `s3:GetObject` 권한이 있어야 버킷을 비공개로 돌려도 사진이 보인다.
