# 사내 포크 운영

이 포크는 업스트림 `opf/openproject`의 안정 릴리스 태그를 기준으로 사내 패치를 얹어 운영합니다.
기준 브랜치는 `inhouse`이고, 첫 기준점은 `v18.0.0`입니다.

## 토큰 없이 여는 Enterprise 기능

`OPENPROJECT_UNLOCKED__FEATURES`에 기능 이름을 쉼표나 공백으로 나열합니다.
목록에 든 기능은 `EnterpriseToken.allows_to?`가 토큰 없이 `true`를 반환합니다.

```shell
OPENPROJECT_UNLOCKED__FEATURES="xwiki_integration,time_entry_time_restrictions,resource_management,calculated_values,baseline_comparison,team_planner_view,work_package_sharing"
```

- 이 설정은 환경변수나 `config/configuration.yml`로만 바꿀 수 있고 관리자 화면에서는 바꿀 수 없습니다.
- `/api/v3/configuration`의 `availableFeatures`에는 활성 토큰의 기능과 이 설정에 든 기능이 함께 들어갑니다. 프런트엔드도 이 목록으로 기능 사용 여부를 판단합니다.
- 사내 이슈에서 쓰는 기능 이름은 간트 기준선 비교(#10)의 `baseline_comparison`, 팀 플래너(#11)의 `team_planner_view`, 작업 패키지 공유(#12)의 `work_package_sharing`입니다.

## 기능별 사용 안내

- [간트 기준선 비교](features/baseline_comparison.md)는 간트 차트에서 현재 일정과 과거 일정을 비교합니다.
- [팀 플래너](features/team_planner_view.md)는 담당자별 작업 일정을 한 달력에서 보고 조정할 수 있습니다.
- [작업 패키지 공유](features/work_package_sharing.md)는 작업 패키지별로 보기, 댓글 또는 편집 권한을 줄 수 있습니다.

## 사내 패치를 지키는 spec 묶음

`script/inhouse/spec_bundle`이 spec 파일 목록을 출력합니다.
`.github/workflows/inhouse-specs.yml`이 `inhouse`로 가는 PR마다 이 목록을 GitHub 호스트 러너에서 실행합니다.
`baseline_comparison_spec.rb`를 비롯한 Feature(브라우저) spec은 묶음에 포함하지 않습니다.

```shell
bundle exec rspec $(script/inhouse/spec_bundle)
```

## 업스트림 자동 병합

`script/inhouse/upstream_sync`는 Codex 및 GitHub CLI에 로그인된 기존 호스트의 6시간 타이머가 실행합니다. `opf/openproject`의 공식 최신 안정 릴리스가 대상이며 새 메이저 버전도 포함합니다. `--dry-run`은 GitHub에 브랜치, PR 또는 태그를 쓰지 않습니다. 같은 조회 간격에 안정 릴리스가 여러 개 게시되면 최신 릴리스만 대상으로 삼습니다.

1. 새 릴리스를 `sync/<태그>-<기준 커밋>` 브랜치로 준비합니다. 충돌이 있으면 해결하거나 태그하지 않고 검토용 초안 PR을 엽니다.
2. 충돌 없는 후보는 업스트림 태그와 완전히 같은 파일의 기존 줄 끝 공백만 예외로 처리합니다. 코드·테스트 범위 리뷰는 기존 로컬 CLI 설정을 사용합니다.
3. 다음 실행에서 두 리뷰, `In-house spec bundle`, RuboCop, 마이그레이션과 적용 대상 프런트엔드·OSV 검사가 통과해야 머지합니다. 머지 커밋의 부모와 Git 트리를 확인한 뒤 해당 버전 태그를 붙입니다.

자동 머지를 활성화하기 전에 `inhouse` 클래식 브랜치 보호에서 GitHub Actions의 `In-house spec bundle`을 필수로 지정하고, 최신 기준 브랜치 검사와 관리자 우회 금지를 켭니다. 실제 타이머 계정에서 `gh api repos/Dong-Hyeon-Yu/openproject/branches/inhouse/protection`이 설정을 읽을 수 있고, 같은 계정으로 브랜치·워크플로 변경을 푸시하고 PR을 머지할 수 있는지 확인합니다. 보호 설정을 확인할 수 없으면 PR만 남깁니다.

기존 타이머가 새 `inhouse` 코드로 실행되는지 확인한 다음 `script/inhouse/upstream_sync --dry-run`으로 첫 후보를 점검합니다. 모델 소견은 로컬 Git 디렉터리의 `upstream-sync/run.*/summary.md`에서 확인할 수 있습니다.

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
