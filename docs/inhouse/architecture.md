# 아키텍처 (사내 포크)

기준: `inhouse` 브랜치(`bf39731ebb4`, 업스트림 `v18.0.0` 기반), 2026-12-03 분석.
관계 표시: **[V]** 소스나 설정에서 직접 확인, **[I]** 이름·관례로 추론, **[U]** 확인하지 못함.
런타임은 2026-12-03에 읽기 전용(`docker ps`, `docker top`)으로 확인했습니다. 이 작업공간의 개발 compose 스택은 떠 있지 않았고, 다른 작업공간의 `inhouse-xwiki-e2e` 스택만 실행 중이었습니다.

## 시스템 개요

OpenProject는 하나의 Rails 모놀리스입니다. 독립 서비스로 나뉘어 있지 않습니다.
같은 코드베이스가 웹 프로세스(Puma)와 잡 워커(GoodJob)로 따로 실행되고, 둘 다 같은 PostgreSQL을 씁니다.
협업 편집용 Node 서버(hocuspocus) 하나만 별도 프로세스입니다.

```mermaid
flowchart LR
  Browser["브라우저<br/>Angular + Turbo/Stimulus"]
  subgraph Rails["Rails 모놀리스 (같은 코드)"]
    Web["web: Puma<br/>Rails 컨트롤러 + Grape API v3 + MCP"]
    Worker["worker: good_job start<br/>ApplicationJob 하위 잡, cron"]
  end
  PG[("PostgreSQL 18")]
  MC[("memcached")]
  HP["hocuspocus<br/>(extensions/op-blocknote-hocuspocus)"]
  Ext["외부: XWiki, Nextcloud/OneDrive/SharePoint,<br/>GitHub/GitLab, LDAP, OIDC/SAML, SMTP, Jira"]

  Browser -->|"HTML, /api/v3 JSON(HAL)"| Web
  Browser -->|"WebSocket (BlockNote)"| HP
  HP -->|"HTTP + OAuth 토큰"| Web
  Web --> PG
  Worker --> PG
  Web -->|"잡 enqueue (good_jobs 테이블)"| PG
  Web --> MC
  Worker --> Ext
  Web --> Ext
```

- Web과 Worker가 같은 이미지·같은 코드를 쓴다 [V] `docker-compose.yml`의 `x-op-backend` 앵커, `docker/prod/worker`.
- 잡 큐는 PostgreSQL 테이블(`good_jobs` 등)이다. Redis/RabbitMQ 큐는 없다 [V] `Gemfile`(`good_job`), `db/migrate/tables/good_jobs.rb`.
- ActionCable 채널은 없다 [V] `app/channels` 없음. `config/cable.yml` production은 Redis 어댑터를 선언만 한다.

## 프런트엔드

| 항목 | 값 | 근거 |
| --- | --- | --- |
| 프레임워크 | Angular 22(레거시, 점진 이전 중) + Hotwire Turbo 8 / Stimulus 3 | [V] `frontend/package.json` |
| 서버 렌더링 UI | ViewComponent + Primer(`@openproject/primer-view-components`) | [V] `app/components/`, `Gemfile` |
| 상태 | Akita 스토어, RxJS | [V] `@datorama/akita`, `frontend/src/app/core/state/` |
| API 클라이언트 | `ApiV3Service`와 경로별 리소스 클래스 | [V] `frontend/src/app/core/apiv3/` |
| 빌드 | Angular CLI(`@angular/build`, esbuild), 결과는 `public/assets/frontend` | [V] `frontend/package.json` scripts |
| 테스트 | `ng test` → `@angular-builders/custom-esbuild:unit-test`, Vitest | [V] `frontend/angular.json`, [I] 러너가 Vitest(`vitest` devDependency, `runnerConfig`) |
| 협업 편집 | BlockNote + `@hocuspocus/provider` | [V] `frontend/package.json` |

디렉터리: `frontend/src/app/`(Angular), `frontend/src/common/`(프레임워크 무관), `frontend/src/stimulus/`, `frontend/src/turbo/`.
Rails 뷰가 페이지를 렌더링하고, 일부 영역에 Angular 컴포넌트를 커스텀 엘리먼트로 끼워 넣습니다 [V] `frontend/AGENTS.md`.

## 백엔드

| 항목 | 값 | 근거 |
| --- | --- | --- |
| 언어/프레임워크 | Ruby 4.0.10, Rails 8.1.4.1 | [V] `.ruby-version`, `Gemfile.lock` |
| 웹 서버 | Puma 8 | [V] `Gemfile.lock` |
| REST API | Grape 4 + Roar(HAL+JSON), `/api/v3` | [V] `config/routes.rb:158`, `lib/api/root.rb` |
| MCP 서버(내장) | `/mcp` | [V] `config/routes.rb:54`, `lib/api/mcp.rb` |
| SCIM | Scimitar 엔진 | [V] `config/routes.rb` |
| 인증 | Warden 전략 + Doorkeeper(OAuth2 서버) + OmniAuth(OIDC/SAML) | [V] `config/initializers/warden.rb` |
| 잡 | GoodJob 4.19, `ApplicationJob` | [V] `app/workers/`, `config/initializers/cronjobs.rb` |
| 캐시 | memcached(Dalli) 또는 file_store | [V] `docker-compose.yml` env |
| 첨부 저장 | CarrierWave + fog-aws(S3) 또는 로컬 | [V] `Gemfile` |

### 계층

`app/controllers`(얇게) → `app/contracts`(검증·권한) → `app/services`(비즈니스 로직, `ServiceResult` 반환) → `app/models`(ActiveRecord) → PostgreSQL.
API v3는 `lib/api/v3/<리소스>/*_api.rb`(Grape 엔드포인트) → 같은 서비스·계약 → 모델, 응답은 `*_representer.rb`(Roar)가 만듭니다.

예: 작업 패키지 수정 [V]

```mermaid
sequenceDiagram
  participant FE as Angular (ApiV3Service.work_packages)
  participant API as lib/api/v3/work_packages/work_packages_api.rb
  participant EP as API::V3::WorkPackages::UpdateEndPoint
  participant SV as WorkPackages::UpdateService
  participant CT as WorkPackages::UpdateContract
  participant M as WorkPackage (work_packages 테이블)
  FE->>API: PATCH /api/v3/work_packages/:id (HAL JSON, lockVersion)
  API->>EP: patch(&UpdateEndPoint)
  EP->>SV: call(params)
  SV->>CT: validate
  SV->>M: save + journal
  EP-->>FE: WorkPackageRepresenter JSON
```

### 인증 범위 [V] `config/initializers/warden.rb`

| 범위 | 전략 순서 |
| --- | --- |
| API v3 | global_basic_auth, user_basic_auth, basic_auth_failure, user_api_token, oauth, jwt_oidc, session, anonymous_fallback |
| SCIM v2 | oauth, jwt_oidc |
| MCP | user_api_token, oauth, jwt_oidc, user_basic_auth, basic_auth_failure, session |
| BCF 2.1 | `modules/bim/lib/open_project/bim/engine.rb`에서 설정 |

### 모듈(플러그인 엔진)

`modules/` 아래 34개 Rails 엔진이 기능을 붙입니다. 각 모듈은 자체 `app/`, `lib/`, `config/routes.rb`, `db/migrate`, `spec/`, 때로는 `frontend/`를 가집니다 [V] `lib/open_project/plugins/acts_as_op_engine.rb`.
주요 모듈: `backlogs`, `bim`, `boards`, `costs`, `meeting`, `storages`, `webhooks`, `wikis`(XWiki 연동), `github_integration`, `gitlab_integration`, `openid_connect`, `auth_saml`, `ldap_groups`, `two_factor_authentication`, `reporting`, `team_planner`, `gantt`.

### 백그라운드 잡과 이벤트

- 잡 기반 클래스: `app/workers/application_job.rb`. 주제별 폴더: `notifications`, `mails`, `journals`, `work_packages`, `ldap`, `exports`, `cron` 등 [V].
- cron은 `config/initializers/cronjobs.rb`에서 `good_job.cron`에 등록합니다. 켜기: 설정 `good_job_enable_cron` [V] `config/application.rb:212`.
  등록된 잡: 세션 정리, 메일 수신자 정리, tmp 캐시 정리, 업로드 정리, OAuth 정리, PaperTrail 감사 정리, 미연결 첨부 정리, 날짜 알림, 리마인더 메일, LDAP 동기화, 반복 회의 감시, AI 변환 정리.
- 프로세스 내 이벤트: `OpenProject::Notifications`(ActiveSupport::Notifications 래퍼)와 `lib/open_project/events.rb`의 이벤트 이름 [V].
  웹훅 모듈이 이 이벤트를 구독해 `Webhooks::*WebhookJob`으로 외부 URL에 보냅니다 [V] `modules/webhooks/lib/open_project/webhooks/event_resources/base.rb`.

## 데이터베이스

PostgreSQL(개발 이미지 `openproject/postgres:18`). 스키마는 마이그레이션으로만 관리하며 `schema_format = :sql`이고 `db/structure.sql`은 커밋하지 않습니다.
자세한 내용은 [data-model.md](data-model.md).

## 인프라 (Docker)

### 개발용 `docker-compose.yml` [V]

| 서비스 | 이미지/빌드 | 명령 | 네트워크 | 포트 | 의존 |
| --- | --- | --- | --- | --- | --- |
| backend | `docker/dev/backend/Dockerfile` target `develop` | `run-app` | network | `${PORT:-3000}:3000` | db, cache, frontend, hocuspocus |
| worker | 같은 이미지 | `bundle exec good_job start` | network | - | db, cache |
| frontend | `docker/dev/frontend/Dockerfile` | `ng serve` | network | `${FE_PORT:-4200}:4200` | - |
| db | `openproject/postgres:${POSTGRES_VERSION:-18}` | - | network | - | - |
| cache | `memcached` | - | network | - | - |
| hocuspocus | `node:24-alpine` | `npm run dev` | network, external(`gateway`) | traefik 라벨 | - |
| db-test, backend-test, frontend-test, hocuspocus-test, selenium-hub, chrome, firefox, cuprite-chrome | 테스트 전용 | | testing | | |

- 볼륨: `pgdata`, `opdata`, `bundle`, `tmp`, 테스트용 `pgdata-test`, `tmp-test`, `fedata-test`, `downloads-test`.
- `external` 네트워크는 외부에서 만든 `gateway` 네트워크입니다. `docker/dev/tls`(traefik + step-ca)와 `docker/dev/xwiki` 등이 같은 네트워크를 씁니다.
- 필수 변수 `LOCAL_DEV_CHECK`가 없으면 compose가 실패합니다(`.env.example` 참고).
- 헬스체크: `frontend-test`만 선언. `depends_on`은 시작 순서만 보장합니다.
- 연동 테스트용 compose: `docker/dev/{xwiki,keycloak,gitlab,jira-software,nextcloud,squashtm,garage,tls}`.

### 운영

- 운영 compose는 별도 저장소(`opf/openproject-docker-compose`)에 있습니다 [V] `LOCAL_DEV_CHECK` 메시지.
- 이 저장소의 `docker/prod/Dockerfile`이 all-in-one·slim 이미지를 만듭니다. all-in-one 이미지는 supervisord로 web, worker, cron, memcached, hocuspocus, caddy, postfix, postgres를 함께 실행(`docker/prod/supervisord.conf.erb`), `RAILS_ENV=production` [V].
- 프로덕션 ActionCable 어댑터는 Redis(`REDIS_URL`)로 선언돼 있지만 채널을 쓰는 코드가 없습니다. 실행 중인 all-in-one 컨테이너에도 Redis 프로세스는 없었습니다 [V] 2026-12-03 `docker top`.
- 실행 중인 all-in-one 컨테이너(`openproject/openproject:18.0.0`, `inhouse-xwiki-e2e-openproject-1`)의 프로세스 [V] `docker top`: supervisord 아래 PostgreSQL 18, Caddy, Puma 8.0.5(:8080), `good_job start`, hocuspocus(tsx), memcached, postfix. `cron` 프로그램은 실행 중이 아니었습니다. `IMAP_ENABLED=true`일 때만 자동 시작합니다 [V] `docker/prod/supervisord.conf.erb`. 정기 잡은 GoodJob cron이 맡습니다.

## 외부 연동

| 연동 | 위치 | 방향 |
| --- | --- | --- |
| XWiki | `modules/wikis/app/services/wikis/adapters/providers/xwiki/` | OP → XWiki REST [V]. XWiki → OP API 방향은 XWiki 확장 쪽 [V] `docs/inhouse/xwiki-project-management.md` |
| Nextcloud / OneDrive / SharePoint | `modules/storages/app/common/storages/adapters/providers/` | OP → 스토리지 API [V] |
| GitHub / GitLab | `modules/github_integration`, `modules/gitlab_integration` | 외부 → OP 웹훅 수신 [I] |
| 웹훅 발신 | `modules/webhooks` | OP → 외부 URL(잡) [V] |
| Jira 가져오기 | `app/services/import/jira_client.rb` | OP → Jira REST [V] |
| LDAP | `app/workers/ldap/`, `modules/ldap_groups` | OP → LDAP [V] |
| OIDC / SAML | `modules/openid_connect`, `modules/auth_saml` | 브라우저 리다이렉트 [V] |
| hocuspocus | `extensions/op-blocknote-hocuspocus` | 브라우저 ↔ hocuspocus(WebSocket), hocuspocus → OP HTTP(OAuth 토큰) [V] `src/services/resourceService` |

## 사내 패치

[README.md](README.md)를 보세요. 요약: `OPENPROJECT_UNLOCKED__FEATURES`로 Enterprise 기능을 토큰 없이 열기, 사내 spec 묶음 워크플로, 업스트림 주간 병합 워크플로.
