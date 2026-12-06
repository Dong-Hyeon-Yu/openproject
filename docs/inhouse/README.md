# 사내 포크 운영

이 포크는 업스트림 `opf/openproject`의 안정 릴리스 태그를 기준으로 사내 패치를 얹어 운영합니다.
기준 브랜치는 `inhouse`이고, 첫 기준점은 `v18.0.0`입니다.

## 토큰 없이 여는 Enterprise 기능

`OPENPROJECT_UNLOCKED__FEATURES`에 기능 이름을 쉼표나 공백으로 나열합니다.
목록에 든 기능은 `EnterpriseToken.allows_to?`가 토큰 없이 `true`를 반환합니다.

```shell
OPENPROJECT_UNLOCKED__FEATURES="xwiki_integration,time_entry_time_restrictions,resource_management,calculated_values"
```

- 패치는 `app/models/enterprise_token.rb`와 `config/constants/settings/definition.rb`의 `unlocked_features` 정의 두 곳뿐입니다.
- 이 설정은 환경변수나 `config/configuration.yml`로만 바꿀 수 있고 관리자 화면에서는 바꿀 수 없습니다.
- 프런트엔드가 받는 `/api/v3/configuration`의 `availableFeatures`에는 들어가지 않습니다.
  위 네 기능은 프런트엔드에서 그 값으로 막지 않으므로 영향이 없습니다.
  다른 기능을 추가할 때는 `frontend/src/app/core/enterprise/banners.service.ts`를 거치는지 먼저 확인하세요.

## 사내 패치를 지키는 spec 묶음

`script/inhouse/spec_bundle`이 spec 파일 목록을 출력합니다.
`.github/workflows/inhouse-specs.yml`이 `inhouse`로 가는 PR마다 이 목록을 GitHub 호스트 러너에서 실행합니다.
Feature(브라우저) spec은 뺐습니다.

```shell
bundle exec rspec $(script/inhouse/spec_bundle)
```

## 업스트림 자동 병합

[Upstream sync](../../.github/workflows/upstream-sync.yml)는 6시간마다
`opf/openproject`의 공식 최신 안정 릴리스를 확인합니다. **Actions → Upstream sync → Run workflow**에서
수동으로 실행할 수도 있습니다. **dry_run**을 선택하면 릴리스 조회와 로컬 Git 병합만 수행합니다.

1. 릴리스가 `inhouse`에 포함되어 있으면 종료합니다. 새 릴리스는 `sync/<태그>-<기준 커밋>` 후보로 병합합니다.
2. 텍스트 충돌이 있으면 GPT가 충돌 파일을 해결합니다. 워크플로 파일, 바이너리, 삭제 충돌은 실행 로그에서 확인하고 수동 해결합니다.
3. Claude가 코드 회귀와 포크 변경 유지를 검토합니다. 검증 역할의 GPT가 spec 묶음의 누락을 점검하고, CI는 후보 커밋에서 spec 묶음을 실행합니다.
4. 두 리뷰가 통과하고 spec이 성공하면 일반 PR을 엽니다. 결과가 부족하면 초안 PR을 열고 다음 예약 실행에서 다시 확인합니다. `inhouse`에 반영하려면 PR을 병합합니다.

PR 본문에서 후보 커밋과 검증 상태를 확인합니다. 모델 소견은 연결된 Actions 실행 요약에 있습니다.
큰 변경은 전체 파일 통계와 포크에서도 바뀐 파일의 diff를 검토합니다. 리뷰 범위는 실행 요약에 표시됩니다.

- `UPSTREAM_SYNC_TOKEN`은 후보 브랜치와 PR을 만드는 저장소 secret입니다. 이 저장소의 Contents, Workflows, Pull requests 쓰기 권한이 필요합니다.
- `CLAUDE_CODE_OAUTH_TOKEN`은 Claude Code 구독 인증용 secret입니다. `OPENAI_API_KEY`는 OpenAI API 인증용 secret입니다. 두 secret을 등록하면 모든 역할이 다른 공급자로 전환할 수 있습니다.
- 일시적인 제한이나 연결 오류가 나면 한 번 재시도합니다. 한도가 소진되거나 응답을 사용할 수 없으면 다른 공급자로 전환합니다. 두 공급자에서 충돌 해결에 실패하면 실행 요약에 충돌 경로를 남기고 다음 예약 실행을 기다립니다.
- 기본 모델은 병합과 코드 리뷰 대체에 `gpt-5.2`, 검증에 `gpt-5-mini`, Claude 역할에 `sonnet`입니다. Actions 변수 `UPSTREAM_SYNC_OPENAI_MERGE_MODEL`, `UPSTREAM_SYNC_OPENAI_REVIEW_MODEL`, `UPSTREAM_SYNC_OPENAI_VERIFY_MODEL`, `UPSTREAM_SYNC_CLAUDE_MODEL`로 바꿀 수 있습니다.

## 업스트림 워크플로 정리 제안

업스트림 워크플로 대부분은 `github.repository_owner == 'opf'` 조건으로 포크에서 건너뜁니다.
조건 없이 포크에서 도는 것은 아래와 같습니다.
파일을 지우면 업스트림 병합마다 충돌이 나므로, `gh workflow disable <file>`로 저장소 설정에서 끄는 것을 제안합니다.
이 설정은 병합과 상관없이 유지됩니다.

| 워크플로 | 포크에서의 상태 | 제안 |
| --- | --- | --- |
| `ai-involvement-check.yml`, `cla.yml`, `label-contribution.yml` | `pull_request_target`, 매번 startup_failure | 끄기 |
| `dependency-review.yml` | Dependency graph가 꺼져 있어 실패 | 끄기, 또는 Settings에서 Dependency graph 켜기 |
| `work-package-check.yml`, `danger.yml` | 업스트림 PR 규칙 검사 | 끄기 |
| `hocuspocus-*.yml`, `blocknote-extensions-test.yml` | 해당 경로를 바꿀 때만 실행 | 유지 |
| `rubocop-core.yml`, `erb-lint-core.yml`, `eslint-core.yml`, `typos-core.yml`, `yamllint-core.yml` | 린트, 정상 동작 | 유지 |
| `migrate-without-optional-extensions.yml`, `test-frontend-unit.yml` | `dev`/`release/*` push에서만 실행 | 유지 |

`test-core.yml`(전체 테스트)은 업스트림 전용 runs-on 러너를 쓰고 `opf` 조건으로 건너뛰므로, 포크에서는 `inhouse-specs.yml`이 대신합니다.

## XWiki 연동

[XWiki 쪽 빌드](xwiki-project-management.md)와 [Docker E2E 절차와 결과](xwiki-e2e/README.md)를 보세요.

사내 배포에서 꼭 설정할 것:

- `OPENPROJECT_SSRF__PROTECTION__IP__ALLOWLIST`에 XWiki의 IP를 넣습니다(공백으로 구분).
  OpenProject는 loopback과 사설망으로 가는 요청을 막습니다. 빠뜨리면 OAuth 코드 교환은 되지만 XWiki 사용자 조회가 막혀 콜백이 `connection_error`로 끝납니다.
- 위키 URL은 HTTPS(또는 loopback)여야 합니다. `http://xwiki:8080` 같은 내부 이름은 공급자 등록에서 거부됩니다.
- XWiki에서 `oidc-provider-bridge` 인증 서비스를 켭니다. 켜지 않으면 REST가 Bearer 토큰을 받지 않아 콜백이 `unauthorized`로 끝납니다.

## AI 개발 환경과 시스템 문서

- [AI 개발 환경](ai-development.md): Codebase Memory MCP 설치·인덱싱·도구, 에이전트 지침 파일(`.claude/rules/`), 변경 절차
- [아키텍처](architecture.md), [의존성 지도](dependency-map.md), [데이터 모델](data-model.md), [API 계약](api-contracts.md)

업스트림 `docs/`는 공식 문서 사이트 원본이므로 사내 문서는 모두 이 폴더에 둡니다.

## Claude 리뷰 워크플로

`.github/workflows/claude-code-review.yml`은 PR이 열리거나 커밋이 추가될 때 `code-review@claude-code-plugins`의 `/code-review --comment`를 돌립니다.
`.github/workflows/claude.yml`은 이슈·PR 댓글에서 `@claude`를 부를 때만 돕니다.

- 인증은 저장소 secret `CLAUDE_CODE_OAUTH_TOKEN`입니다. 댓글은 Claude GitHub App(`claude[bot]`)으로 달립니다.
- 플러그인은 haiku·sonnet·opus 하위 에이전트를 여러 개 띄워야 합니다. 리뷰 없이 초록으로 끝나는 원인은 두 가지입니다.
  1. 하위 에이전트가 백그라운드로 돌면 액션이 첫 결과에서 끝납니다([claude-code-action#1499](https://github.com/anthropics/claude-code-action/issues/1499)). `settings` 입력의 `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1`로 막습니다(#6).
  2. 지휘 모델(sonnet)이 작은 PR이나 문서 PR을 사소하다고 보고 에이전트를 하나도 띄우지 않은 채 말없이 멈춥니다([#1646](https://github.com/anthropics/claude-code-action/issues/1646)). `--append-system-prompt`로 단계를 그대로 따르고, 건너뛸 때는 이유를 댓글로 남기게 합니다(#8).
  2026-12-03~04 실행 7건(#6 이후 1건 포함)은 모두 2~5턴, 4~12초였고 `modelUsage`에 sonnet 하나만 있었습니다. 에이전트가 하나도 돌지 않았다는 뜻입니다.
- 플러그인은 다음 경우 리뷰하지 않고 멈춥니다: PR이 닫혔거나 draft일 때, 자동·사소한 변경일 때, Claude가 이미 댓글을 단 PR일 때. 그래서 같은 PR에 커밋을 더 올려도 두 번째 리뷰는 보통 없습니다.
- 워크플로 파일을 바꾸는 PR에서는 액션이 "Workflow validation failed"로 건너뜁니다. 그 PR의 초록 체크는 리뷰했다는 뜻이 아닙니다. 병합한 뒤 다른 PR에서 확인하세요.
- 제대로 돌았는지 보는 법: 실행 로그 끝의 결과 블록에서 `num_turns`가 수십, `duration_ms`가 분 단위이고 `modelUsage`에 모델이 여럿 있어야 합니다. PR에는 "No issues found" 요약이나 줄 단위 댓글이 달립니다.
