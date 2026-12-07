# API 계약 (사내 포크)

기준: `inhouse` 브랜치, 2026-12-03. 표시: **[V]** 확인, **[I]** 추론, **[U]** 미확인.
엔드포인트별 요청·응답 스키마는 이 문서에 옮기지 않습니다. 정본은 업스트림 OpenAPI 명세입니다.

## 정본

- OpenAPI 3.2 명세: `docs/api/apiv3/openapi-spec.yml`과 `docs/api/apiv3/paths/`(경로 파일 262개), `components/` [V].
- 앱이 이 파일을 읽어 `GET /api/v3/spec.json`, `GET /api/v3/spec.yml`로 내보냅니다 [V] `lib/api/v3/root.rb:101`, `lib/api/open_api.rb`.
  그래서 API를 바꾸면 이 명세도 같은 변경에서 고쳐야 합니다.
- 문서 화면: `GET /api/docs` [V] `config/routes.rb:52`.

## 표면

| 경로 | 구현 | 형식 | 인증 범위 |
| --- | --- | --- | --- |
| `/api/v3/**` | Grape `API::V3::Root` (`lib/api/v3/<리소스>/*_api.rb`) | HAL+JSON(Roar representer) | API_V3 |
| `/api/bcf/2.1/**` | `Bim::Bcf::API::Root` (`modules/bim`) | BCF JSON | BCF_V2_1 |
| `/mcp` | `API::Mcp` (`lib/api/mcp.rb`), 도구 `app/services/mcp_tools/*.rb`, 리소스 `McpResources` | MCP JSON-RPC over HTTP POST | MCP |
| `/scim_v2/**` | Scimitar 엔진 + `scim_v2/*` 컨트롤러 (`config/routes.rb` `namespace :scim_v2`) | SCIM JSON | SCIM_V2 |
| `/health_checks/**` | OkComputer | 텍스트/JSON | 없음 [I] |
| `/oauth/**` | Doorkeeper(`use_doorkeeper`), 메타데이터 `/.well-known/oauth-*` [I] 접두사 | OAuth2 | - |
| 나머지 | Rails 컨트롤러(`config/routes.rb` 1,642줄 + 모듈 `config/routes.rb`) | HTML, Turbo Stream, 일부 JSON | 세션 |

모듈은 `add_api_endpoint`, `extend_api_response`로 API v3에 엔드포인트와 응답 필드를 덧붙입니다 [V] `lib/open_project/plugins/acts_as_op_engine.rb:236`, 12개 모듈이 사용.
그래서 코어 representer만 보면 응답 필드를 다 알 수 없습니다. 응답을 바꾸기 전에 `extend_api_response(:v3, :<리소스>, ...)`를 검색하세요.

## 인증 [V] `config/initializers/warden.rb`

| 방식 | 헤더 | 사용 범위 |
| --- | --- | --- |
| 세션 쿠키 | Cookie(+CSRF) | API v3, MCP. 프런트엔드가 쓰는 방식 |
| API 토큰 | `Authorization: Basic apikey:<token>` 또는 Bearer | API v3, MCP |
| OAuth2(Doorkeeper) | Bearer | API v3, SCIM, MCP |
| OIDC JWT | Bearer | API v3, SCIM, MCP |
| 전역 Basic | Basic | API v3(설정 시) |
| 익명 대체 | - | API v3(`login_required`가 꺼져 있을 때) |

권한은 엔드포인트 안에서 `authorize_*` 헬퍼와 서비스의 계약(contract)이 검사합니다.
Enterprise 기능 제한은 `EnterpriseToken.allows_to?`를 거치고, 실패하면 `API::Errors::EnterpriseTokenMissing`을 냅니다 [V] `lib/api/errors/enterprise_token_missing.rb`.
사내 패치로 `OPENPROJECT_UNLOCKED__FEATURES`에 든 기능은 토큰 없이 통과하며, `/api/v3/configuration`의 `availableFeatures`에 활성 토큰의 기능과 함께 나타납니다. `triallingFeatures`는 활성 토큰을 기준으로 계산합니다 [V] `docs/inhouse/README.md`.

## 공통 규칙 [V]

- 응답 `Content-Type: application/json; charset=utf-8`, 본문은 HAL(`_links`, `_embedded`, `_type`) [V] `lib/api/root_api.rb`.
- 쓰기 요청은 Content-Type을 검사합니다. 없으면 406, 틀리면 415 허용 타입은 `application/json`, `application/hal+json`(업로드 엔드포인트는 multipart) [V] `lib/api/root_api.rb` `enforce_content_type`, `allowed_content_types`.
- 낙관적 잠금: 작업 패키지 등은 `lockVersion`을 보내야 하고, 어긋나면 409 `UpdateConflict` [V] `lib/api/errors/conflict.rb`.
- 오류 본문은 `_type: "Error"`, `errorIdentifier`, `message`의 HAL 오류 객체이고 식별자는 각 `lib/api/errors/*.rb`의 `identifier`(예: `UpdateConflict`) [I] 직렬화 형식은 업스트림 명세 `components`에서 확인.
- 폼 엔드포인트(`.../form`)로 스키마·검증을 먼저 받고, 같은 페이로드로 생성·수정합니다 [V] `lib/api/v3/work_packages/create_form_api.rb`, `update_form_api.rb`.
- 컬렉션은 `offset`, `pageSize`, `filters`(JSON), `sortBy`(JSON) 쿼리 파라미터를 씁니다 [I] 업스트림 명세.

## 프런트엔드 → 백엔드 매핑

Angular는 `ApiV3Service`(`frontend/src/app/core/apiv3/api-v3.service.ts`)에서 리소스별 경로 객체로 URL을 만듭니다.

| 프런트엔드 경로 객체 | 엔드포인트 | 백엔드 |
| --- | --- | --- |
| `endpoints/work_packages/api-v3-work-packages-paths.ts`, `api-v3-work-package-paths.ts`, `apiv3-work-package-form.ts` | `/api/v3/work_packages[/:id][/form]` | `lib/api/v3/work_packages/` → `WorkPackages::{Create,Update,Delete}Service` [V] |
| `endpoints/projects/` | `/api/v3/projects` | `lib/api/v3/projects/` [I] |
| `endpoints/queries/` | `/api/v3/queries` | `lib/api/v3/queries/` [I] |
| `endpoints/users/`, `groups/`, `placeholder-users/`, `memberships/` | `/api/v3/users` 등 | `lib/api/v3/{users,groups,placeholder_users,memberships}/` [I] |
| `endpoints/time-entries/` | `/api/v3/time_entries` | `modules/costs` [I] |
| `endpoints/storages/`, `project-storages/` | `/api/v3/storages`, `/api/v3/project_storages` | `modules/storages` [I] |
| `endpoints/grids/` | `/api/v3/grids` | `modules/grids/app/controllers/api/v3/` [I] |
| `endpoints/notifications/` | `/api/v3/notifications` | `lib/api/v3/notifications/` [I] |
| `endpoints/configuration/` | `/api/v3/configuration` | `lib/api/v3/configuration/` [I] |

경로 객체 이름과 Grape 폴더 이름이 대응하는 것은 관례에 따른 추론[I]입니다. Codebase Memory 그래프는 이 연결을 만들지 못합니다(아래 "한계").
Hotwire 화면은 JSON API가 아니라 Rails 컨트롤러가 HTML/Turbo Stream을 직접 돌려줍니다. 그 경우 계약은 컨트롤러 액션과 ViewComponent입니다.

다른 클라이언트:

- hocuspocus(`extensions/op-blocknote-hocuspocus`)는 사용자 OAuth 토큰으로 OP 리소스 URL을 가져옵니다 [V] `src/services/resourceService.ts`.
- XWiki 확장(project-management-openproject-api)은 OP API v3를 호출합니다 [V] `docs/inhouse/xwiki-project-management.md`. 호출하는 정확한 경로 목록은 [U].

## 바깥으로 나가는 호출

| 대상 | 코드 |
| --- | --- |
| XWiki REST | `modules/wikis/app/services/wikis/adapters/providers/xwiki/` |
| Nextcloud, OneDrive, SharePoint | `modules/storages/app/common/storages/adapters/providers/` |
| 웹훅 수신자 | `modules/webhooks/app/workers/*_webhook_job.rb` |
| Jira | `app/services/import/jira_client.rb` |

외부 HTTP 호출은 SSRF 보호를 거칩니다(개발 compose는 `OPENPROJECT_SSRF_PROTECTION_IP_ALLOWLIST`로 끔) [V] `docker-compose.yml`, `lib/api/errors/outbound_request_forbidden.rb`.

## 깨지는 변경을 피하려면

- API v3는 공개 API이고 외부 클라이언트(XWiki 확장, 모바일 앱, 사용자 스크립트)가 씁니다. 필드 삭제·이름 변경·타입 변경은 깨지는 변경입니다.
- 응답 필드 추가는 대체로 안전하지만, `extend_api_response`를 쓰는 모듈과 겹치지 않는지 확인하세요.
- 명세(`docs/api/apiv3/`)와 `spec/requests/api/v3/**`, `spec/lib/api/v3/**` representer spec을 같은 변경에서 고치세요.
- 사내 패치는 업스트림 API를 바꾸지 않는 것을 원칙으로 합니다. 바꿔야 하면 `docs/inhouse/README.md`에 적고 `script/inhouse/spec_bundle`에 spec을 넣으세요.

## 한계

- Codebase Memory 그래프의 `Route` 노드(624개)는 `config/routes.rb`, 클라이언트 코드의 URL 문자열, spec에서 나온 것입니다. Grape 엔드포인트에 `HANDLES` 엣지가 없습니다(0개 확인).
  그래서 "이 엔드포인트를 처리하는 코드"와 "이 엔드포인트를 부르는 프런트엔드"는 그래프로 답할 수 없고, `search_code`와 소스 읽기로 확인해야 합니다.
