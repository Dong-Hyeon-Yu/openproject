# 의존성 지도 (사내 포크)

기준: `inhouse` 브랜치, 2026-12-03. 표시: **[V]** 소스·설정에서 확인, **[I]** 이름·관례로 추론, **[U]** 확인하지 못함.
그래프 근거는 Codebase Memory MCP v0.12.1 인덱스(노드 119,985, 엣지 424,254)입니다. 사용법은 [ai-development.md](ai-development.md).

## 계층 간 의존 (우선순위 순)

```mermaid
flowchart TD
  subgraph FE["frontend/"]
    NG["Angular 컴포넌트<br/>src/app/features, shared"]
    ST["Stimulus 컨트롤러<br/>src/stimulus"]
    APIC["ApiV3Service + 경로 객체<br/>src/app/core/apiv3"]
  end
  subgraph BE["Rails"]
    CTRL["컨트롤러 + ViewComponent<br/>app/controllers, app/components"]
    GR["Grape API v3<br/>lib/api/v3"]
    SVC["서비스 + 계약<br/>app/services, app/contracts"]
    MOD["모델<br/>app/models"]
    JOB["잡<br/>app/workers"]
    EVT["OpenProject::Notifications<br/>lib/open_project/events.rb"]
  end
  DB[("PostgreSQL")]
  NG --> APIC -->|"HTTP /api/v3"| GR
  ST -->|"fetch / Turbo"| CTRL
  CTRL --> SVC
  GR --> SVC --> MOD --> DB
  SVC -->|"perform_later"| JOB
  JOB --> MOD
  MOD -->|"journal 생성 후 이벤트"| EVT -->|"subscribe"| JOB
```

| 관계 | 상태 | 근거 |
| --- | --- | --- |
| Angular → API 클라이언트 → `/api/v3` | [V] | `frontend/src/app/core/apiv3/api-v3.service.ts` |
| API 클라이언트 경로 객체 ↔ 특정 Grape 엔드포인트 | [I] | 이름 대응. 그래프 엣지 없음 |
| Stimulus/Turbo → Rails 컨트롤러 | [V] 구조, [I] 개별 연결 | `frontend/src/stimulus/`, `config/routes.rb` |
| Grape 엔드포인트 → 서비스 | [V] | 예: `API::V3::Utilities::Endpoints::Modify#deduce_process_service`가 모델 네임스페이스의 `UpdateService`/`CreateService`를 찾음 (`lib/api/utilities/endpoints/modify.rb`) |
| 서비스 → 계약 → 모델 | [V] | `app/services/base_services/`, `app/contracts/` |
| 모델 → 테이블 | [V] | `db/migrate/tables/*.rb`, [data-model.md](data-model.md) |
| 서비스 → 잡(GoodJob, DB 큐) | [V] | `app/workers/`, `good_jobs` 테이블 |
| 이벤트 → 웹훅 잡 | [V] | `modules/webhooks/lib/open_project/webhooks/event_resources/base.rb` |
| 이벤트 → 알림·메일 잡 | [I] | `app/workers/notifications/`, `app/workers/mails/` |
| cron → 잡 | [V] | `config/initializers/cronjobs.rb` |

## API 의존

| 생산자 | 소비자 | 상태 |
| --- | --- | --- |
| `/api/v3/**` | Angular 프런트엔드 | [V] |
| `/api/v3/**` | hocuspocus(OAuth 토큰) | [V] `extensions/op-blocknote-hocuspocus/src/services/resourceService.ts` |
| `/api/v3/**` | XWiki project-management 확장 | [V] 사용 사실, [U] 경로 목록 |
| `/api/v3/**` | 모바일 앱, 사용자 스크립트 | [I] `docs/mobile-app-guide` |
| `/mcp` | AI 클라이언트 | [V] 엔드포인트, [U] 사내 사용처 |
| `/api/bcf/2.1` | BIM 클라이언트 | [V] `modules/bim/config/routes.rb` |
| `/scim_v2` | IdP 프로비저닝 | [V] |
| XWiki REST | `modules/wikis` | [V] |
| Nextcloud/OneDrive/SharePoint API | `modules/storages` | [V] |
| Jira REST | `app/services/import/jira_client.rb` | [V] |

## 모듈 의존

- 모든 `modules/*`는 `OpenProject::Plugins::ActsAsOpEngine`으로 코어에 붙고, 코어 모델·서비스·API에 의존합니다 [V].
- 모듈이 코어에 끼어드는 지점: `add_api_endpoint`, `extend_api_response`(12개 모듈), 메뉴·권한 등록, 패치(`patches`) [V] `lib/open_project/plugins/acts_as_op_engine.rb`.
  코어 변경이 모듈을 깨뜨릴 수 있으므로 코어 API·representer를 바꿀 때 `modules/**`를 함께 검색하세요.
- 모듈 사이 의존: `bim` → `boards`, `storages`/`wikis` → OAuth 클라이언트(`oauth_clients`), `costs`/`reporting`/`budgets` 상호 [I]. 정확한 목록은 각 모듈 `*.gemspec`과 `Gemfile.modules`.
- 루트 `Gemfile.modules`가 모듈을 gem으로 묶습니다 [V].

## DB 의존

- 모든 쓰기는 같은 PostgreSQL 하나 [V].
- FK가 있는 관계와 없는 관계가 섞여 있습니다. 예: `work_packages.project_id/type_id/status_id`는 FK(cascade), `relations.from_id/to_id`는 FK 없음 [V].
  삭제·이동 영향은 FK만 보지 말고 모델 `dependent:`와 서비스 코드를 같이 보세요.
- 잡 큐가 같은 DB에 있으므로 DB 장애는 웹과 잡을 함께 멈춥니다 [V].

## 이벤트 의존

| 이벤트(`OpenProject::Events`) | 생산자 | 소비자 | 상태 |
| --- | --- | --- | --- |
| `journal_created`, `aggregated_*_journal_ready` | 저널 생성 경로 | 알림, 메일, 웹훅 | [I] 개별 구독 위치는 `OpenProject::Notifications.subscribe` 검색 |
| `project_created/updated/renamed/archived` | 프로젝트 서비스 | 웹훅 `project_webhook_job` 등 | [I] |
| `time_entry_created` | 시간 기록 서비스 | 웹훅 `time_entry_webhook_job` | [I] |
| `attachment_created`, `attachment_file_available` | 첨부 서비스 | 웹훅 `attachment_webhook_job` 등 | [I] |
| `member_created/updated/destroyed` | 멤버 서비스 | 알림 | [I] |
| `oauth_client_token_created` | OAuth 클라이언트 | 스토리지 | [I] |

프로세스 내 동기 이벤트입니다. 메시지 브로커는 없습니다 [V].

## 인프라 의존 (개발 compose, 선언 기준)

```mermaid
flowchart LR
  backend --> db & cache & frontend & hocuspocus
  worker --> db & cache
  hocuspocus -. "external: gateway" .- traefik["docker/dev/tls traefik"]
  xwiki["docker/dev/xwiki web"] -. gateway .- traefik
  backend-test --> db-test & selenium-hub & frontend-test & cuprite-chrome & hocuspocus-test
```

- 선언된 의존은 [V] `docker-compose.yml`. 2026-12-03 런타임 확인 결과 이 개발 스택은 실행 중이 아니고 `gateway` 네트워크와 `openproject/dev` 이미지도 없었습니다 [V] `docker network ls`, `docker images`. 실행 중이던 것은 `vodyanoy` 작업공간의 `inhouse-xwiki-e2e` 스택(OpenProject 18.0.0 all-in-one :8082, XWiki 18.4.8 :8081, postgres 17, socat 2개)뿐입니다.
- `gateway` 네트워크는 외부에서 미리 만들어야 합니다 [V] `external: true`.
- 작업공간(git worktree)마다 compose 프로젝트 이름이 디렉터리 이름으로 달라지지만 포트 기본값(3000, 4200)은 같습니다 [I]. 두 작업공간을 동시에 띄우려면 `.env`/override로 포트를 나누세요.

## 확인하지 못한 것 / 추론 목록

1. 프런트엔드 경로 객체와 Grape 엔드포인트의 1:1 대응 [I].
2. 이벤트별 구독자 전체 목록 [I].
3. 운영 환경의 Redis 필요 여부: all-in-one 컨테이너에는 Redis가 없었고 ActionCable 채널 코드도 없음 [I] 불필요.
4. XWiki 확장이 부르는 API v3 경로 [U].
5. 개발 compose 스택의 런타임 동작(띄우지 않았으므로 미확인) [U].
6. 모듈 간 gem 의존 그래프 [I].
7. Ruby 메서드 호출 그래프의 정확도: 동적 디스패치 때문에 그래프의 `CALLS` outbound는 이름만 같은 엉뚱한 메서드를 가리킬 수 있습니다 [V] (예: `EnterpriseToken#allows_to?` → `Category#to_s`). inbound(호출자) 결과가 더 믿을 만했습니다.
