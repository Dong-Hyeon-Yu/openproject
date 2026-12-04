# AI 개발 환경 (사내 포크)

이 포크에서 AI 코딩 에이전트가 쓰는 코드 인텔리전스 설정과 변경 절차입니다.
Claude Code가 매 세션 읽는 사내 규칙은 `.claude/rules/`에 있습니다(아래 "에이전트 지침 파일").

## Codebase Memory MCP

| 항목 | 값 |
| --- | --- |
| 프로젝트 | [DeusData/codebase-memory-mcp](https://github.com/DeusData/codebase-memory-mcp), MIT |
| 버전 | v0.12.1 (2026-10-16 릴리스), 고정 |
| 설치 위치 | `~/.local/opt/codebase-memory-mcp/v0.12.1/codebase-memory-mcp`, `~/.local/bin/codebase-memory-mcp`는 그 심볼릭 링크 |
| 전송 | stdio, MCP 프로토콜 `2025-06-18` |
| 인덱스 저장 | `~/.cache/codebase-memory-mcp/` (SQLite) |
| 프로젝트 설정 | 저장소 루트 `.mcp.json`(서버 등록), `.cbmignore`(인덱스 제외) |

### 설치 (사용자 계정, sudo 불필요)

공식 `install.sh`/`install` 명령은 감지한 모든 에이전트의 전역 설정(`~/.claude.json`, 훅, 스킬 등)을 바꿉니다.
여기서는 전역 설정을 건드리지 않도록 릴리스 바이너리만 수동 설치했습니다.

```shell
mkdir -p /tmp/cbm && cd /tmp/cbm
gh release download v0.12.1 -R DeusData/codebase-memory-mcp \
  -p 'codebase-memory-mcp-linux-amd64.tar.gz' -p checksums.txt
grep ' codebase-memory-mcp-linux-amd64.tar.gz$' checksums.txt | sha256sum -c -
tar xzf codebase-memory-mcp-linux-amd64.tar.gz
install -D -m 0755 codebase-memory-mcp ~/.local/opt/codebase-memory-mcp/v0.12.1/codebase-memory-mcp
ln -sfn ~/.local/opt/codebase-memory-mcp/v0.12.1/codebase-memory-mcp ~/.local/bin/codebase-memory-mcp
codebase-memory-mcp --version   # codebase-memory-mcp 0.12.1
```

아카이브 SHA-256: `8453015145f072c1b9b019cbdd02cea8cc6f18cc5e116036dd20992631c638c7`.
업그레이드는 새 버전 폴더에 같은 절차로 설치하고 심볼릭 링크를 바꿉니다. 바꾼 뒤 `codebase-memory-mcp daemon stop`으로 데몬을 내리세요.

### Claude Code 연결

`.mcp.json`은 프로젝트 범위 설정이라 승인이 필요합니다. 공식 문서 기준 동작:

- 대화형 `claude`는 신뢰(trust) 창과 승인 창을 띄웁니다. `bypassPermissions` 모드에 `skipDangerousModePermissionPrompt`가 켜져 있거나, `claude -p`·Agent SDK(Orca 채팅 등) 세션이면 창 없이 바로 로드합니다. 그래서 "실행해도 아무것도 안 나오는" 것이 정상일 수 있습니다.
- 저장소에 커밋한 `.claude/settings.json`의 승인은 신뢰하지 않은 폴더에서 무시됩니다. 그래서 승인은 커밋하지 않는 `.claude/settings.local.json`에 둡니다:

```json
{ "enabledMcpjsonServers": ["codebase-memory-mcp"] }
```

  이 파일은 `git rev-parse --git-path info/exclude`가 가리키는 로컬 exclude에 넣어 git에 안 잡히게 했습니다. 다른 worktree에서는 같은 파일을 만드세요.
- 확인: `claude mcp list`에서 `codebase-memory-mcp: ... ✔ Connected`, 세션 안에서 `/mcp`. 승인 선택 초기화: `claude mcp reset-project-choices`.
`.mcp.json`의 `command`는 `PATH`에서 찾으므로 `~/.local/bin`이 `PATH`에 있어야 합니다.

### 인덱싱

```shell
codebase-memory-mcp cli --progress index_repository --repo-path "$PWD"   # 약 3분
codebase-memory-mcp cli list_projects
codebase-memory-mcp cli index_status --project <이름>
```

- 프로젝트 이름은 경로에서 만들어집니다. 작업공간(worktree)마다 따로 인덱스됩니다. `list_projects`로 이름을 확인하세요.
- CLI로 인덱스한 저장소는 자동 감시되지 않습니다. 큰 변경 뒤에는 `index_repository`를 다시 실행하세요. MCP 세션 안에서는 세션 루트를 감시합니다.
- 제외: 내장 목록(`.git`, `node_modules`, `vendor`, `tmp` 등) → `.gitignore` → `.cbmignore`(환경 파일, Crowdin 번역, `docs/`, `public/`, `screenshots/`).
- 2026-12-03 첫 인덱스: 노드 119,985, 엣지 424,254. Ruby 13,718, TypeScript 2,204, YAML 490, HTML 263 파일. 부분 파싱 93개, 파싱 실패 5개(Apache conf 4개, `config/i18n-tasks.yml`).

### 도구 (v0.12.1에서 `tools/list`로 확인한 17개)

| 목적 | 도구 |
| --- | --- |
| 인덱싱 / 상태 | `index_repository`, `index_status`, `list_projects`, `delete_project`, `check_index_coverage` |
| 구조 개요 / 스키마 | `get_architecture`, `get_graph_schema` |
| 심볼 검색 | `search_graph`, `get_file_outline` |
| 텍스트 검색 | `search_code` |
| 호출자·피호출자, 경로 추적 | `trace_path` (`direction: inbound/outbound/both`, `mode: calls/data_flow/cross_service/run/...`) |
| 의존·관계 질의 | `query_graph` (읽기 전용 openCypher 부분집합) |
| 변경 영향 / git diff | `detect_changes` (`base_branch`, `since`, `scope`) |
| 코드 조각 | `get_code_snippet` (qualified name 필요, `search_graph`로 먼저 찾기) |
| 문서 관리 | `manage_adr` (아키텍처 결정 기록) |
| 스냅숏 비교 / 런타임 추적 | `compare_graphs`, `ingest_traces` |

모든 도구는 `codebase-memory-mcp cli <도구> --help`로 같은 인자를 CLI에서 쓸 수 있습니다.

### 쓸 만한 질의

```shell
P=<list_projects의 이름>
codebase-memory-mcp cli search_graph --project $P --name-pattern '^EnterpriseToken$' --label Class
codebase-memory-mcp cli trace_path --project $P \
  --function-name "$P.app.models.enterprise_token.EnterpriseToken.allows_to?" --direction inbound --depth 1
codebase-memory-mcp cli detect_changes --project $P --base-branch origin/inhouse
codebase-memory-mcp cli query_graph --project $P \
  --query 'MATCH (r:Route) WHERE r.name STARTS WITH "/api/v3/work_packages" RETURN r.name'
```

### 이 저장소에서의 한계

- Grape API v3 엔드포인트가 `Route`-`HANDLES` 엣지로 잡히지 않습니다(`HANDLES` 0개). 엔드포인트 ↔ 핸들러 ↔ 프런트엔드 연결은 `search_code`와 소스 읽기로 확인하세요.
- DB 테이블이 `Table` 노드로 잡히지 않습니다. 스키마는 `db/migrate/tables/*.rb`와 마이그레이션을 읽으세요.
- Ruby는 LSP 수준 타입 해석 대상이 아닙니다. `CALLS` outbound는 이름만 같은 메서드로 잘못 연결될 수 있습니다. inbound 결과도 소스로 확인하세요.
- `docs/`를 인덱스에서 뺐으므로 OpenAPI 명세(`docs/api/apiv3/`)는 그래프에 없습니다.
- 그래프에 결과가 없다는 것은 "관계가 없다"는 증거가 아닙니다. `check_index_coverage`로 해당 경로가 인덱스됐는지 먼저 보세요.

## 에이전트 지침 파일

Claude Code 공식 가이드(<https://code.claude.com/docs/en/memory>)에 맞춰 이렇게 나눴습니다.

| 파일 | 로드 시점 | 내용 |
| --- | --- | --- |
| `CLAUDE.md` → `AGENTS.md` (업스트림 심볼릭 링크) | 항상 | 업스트림 공통 지침. 사내에서 고치지 않음 |
| `.claude/rules/inhouse-fork.md` | 항상 | 포크 맥락, 문서 위치, MCP 사용법, Docker 주의 |
| `.claude/rules/change-workflow.md` | 항상 | 7단계 변경 절차 |
| `.claude/rules/safety.md` | 항상 | 승인 없이 하면 안 되는 일 |
| `.claude/rules/api-contracts.md` | `lib/api/**` 등 API 파일을 다룰 때 | API v3 변경 규칙 |
| `.claude/rules/migrations.md` | `db/migrate/**`, `app/models/**`를 다룰 때 | 스키마 변경 규칙 |

- `AGENTS.md`/`CLAUDE.md`를 고치지 않는 이유: 업스트림이 자주 고치는 파일이라 주간 병합마다 충돌이 납니다. `.claude/rules/`는 업스트림에 없는 경로라 충돌하지 않고, `CLAUDE.md`와 함께 세션 시작 때 로드됩니다.
- 공식 권장 크기(파일당 200줄 미만)를 지키고, 특정 파일에만 필요한 규칙은 `paths`로 범위를 좁혔습니다.
- `CLAUDE.local.md`를 만들면 기본 설정에서 Claude가 `AGENTS.md`를 읽지 않게 됩니다(여기서는 `CLAUDE.md`가 심볼릭 링크라 영향은 없지만 피하세요).
- Codex 등 다른 에이전트는 `.claude/rules/`를 읽지 않습니다. 그런 에이전트에게는 작업 지시에 `docs/inhouse/README.md`와 이 문서를 명시하세요.
- 로드 확인: 세션에서 `/context all`의 Memory files 목록.

## 변경 절차

`.claude/rules/change-workflow.md`가 기준입니다. 각 단계에서 쓰는 문서:

| 단계 | 참고 |
| --- | --- |
| 영향 분석 | 이 문서의 도구, [dependency-map.md](dependency-map.md) |
| 계층 간 호환성 | [api-contracts.md](api-contracts.md), [data-model.md](data-model.md) |
| 구조 | [architecture.md](architecture.md) |
| 사내 패치 규칙 | [README.md](README.md) |
