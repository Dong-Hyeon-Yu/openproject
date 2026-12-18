# 사내 포크 운영

이 포크는 업스트림 `opf/openproject`의 안정 릴리스 태그를 기준으로 사내 패치를 얹어 운영합니다.
기준 브랜치는 `inhouse`이고, 첫 기준점은 `v18.0.0`입니다.

## 토큰 없이 여는 Enterprise 기능

`OPENPROJECT_UNLOCKED__FEATURES`에 기능 이름을 쉼표나 공백으로 나열합니다.
목록에 든 기능은 `EnterpriseToken.allows_to?`가 토큰 없이 `true`를 반환합니다.

```shell
OPENPROJECT_UNLOCKED__FEATURES="xwiki_integration,time_entry_time_restrictions,resource_management,calculated_values,baseline_comparison,team_planner_view,work_package_sharing,internal_comments"
```

- 이 설정은 환경변수나 `config/configuration.yml`로만 바꿀 수 있고 관리자 화면에서는 바꿀 수 없습니다.
- `/api/v3/configuration`의 `availableFeatures`에는 활성 토큰의 기능과 이 설정에 든 기능이 함께 들어갑니다. 프런트엔드도 이 목록으로 기능 사용 여부를 판단합니다.
- 사내 이슈에서 쓰는 기능 이름은 간트 기준선 비교(#10)의 `baseline_comparison`, 팀 플래너(#11)의 `team_planner_view`, 작업 패키지 공유(#12)의 `work_package_sharing`입니다.

## 기능별 사용 안내

- [간트 기준선 비교](features/baseline_comparison.md)는 간트 차트에서 현재 일정과 과거 일정을 비교합니다.
- [팀 플래너](features/team_planner_view.md)는 담당자별 작업 일정을 한 달력에서 보고 조정할 수 있습니다.
- [작업 패키지 공유](features/work_package_sharing.md)는 작업 패키지별로 보기, 댓글 또는 편집 권한을 줄 수 있습니다.

### 작업 패키지 내부 코멘트

1. 배포 환경의 기존 `OPENPROJECT_UNLOCKED__FEATURES` 값 끝에 `internal_comments`를 추가하고 OpenProject를 재시작합니다. 기존 항목은 유지합니다.
2. 필요한 프로젝트에서만 **프로젝트 설정 → 작업 패키지 → 내부 코멘트**로 이동해 기능을 켭니다.
3. 내부 사용자 역할에만 **내부 코멘트 보기**(`view_internal_comments`)를 부여합니다. 내부 코멘트를 작성할 역할에는 **작업 패키지 코멘트 추가**(`add_work_package_comments`)와 **내부 코멘트 작성**(`add_internal_comments`)도 부여합니다. 외부 협업 역할에는 두 권한 모두 부여하지 않습니다.
4. 작업 패키지의 **활동**에서 테스트 내부 코멘트를 남깁니다. 권한이 있는 계정에는 나타나고, 같은 작업 패키지를 볼 수 있지만 내부 권한이 없는 계정에는 나타나지 않는지 확인합니다.

[OpenProject 내부 코멘트 안내](https://www.openproject.org/docs/user-guide/activity/#internal-comments-enterprise-add-on)

## 사내 패치를 지키는 spec 묶음

`script/inhouse/spec_bundle`이 spec 파일 목록을 출력합니다.
`.github/workflows/inhouse-specs.yml`이 `inhouse`로 가는 PR마다 이 목록을 GitHub 호스트 러너에서 실행합니다.
`baseline_comparison_spec.rb`를 비롯한 Feature(브라우저) spec은 묶음에 포함하지 않습니다.

```shell
bundle exec rspec $(script/inhouse/spec_bundle)
```

## 업스트림 자동 병합

`script/inhouse/upstream_sync`는 Codex와 GitHub CLI에 로그인된 호스트에서 실행합니다.
호스트의 사용자 타이머가 6시간마다 `opf/openproject`의 공식 최신 안정 릴리스를 조회합니다.
`script/inhouse/upstream_sync --dry-run`은 릴리스 조회와 로컬 Git 병합만 수행합니다.

1. 릴리스가 `inhouse`에 포함되어 있으면 종료합니다. 새 릴리스를 `sync/<태그>-<기준 커밋>` 후보로 병합합니다.
2. Codex가 텍스트 충돌을 해결합니다. 워크플로 파일, 바이너리, 삭제 충돌은 로그를 확인하고 수동 해결합니다.
3. Claude가 코드 회귀를 검토하고 Codex가 spec 묶음의 테스트 범위를 검토합니다. 일시적 오류는 한 번 재시도합니다. 구독 한도나 인증 오류로 공급자를 쓸 수 없으면 다른 CLI를 사용합니다.
4. GitHub에 초안 PR을 게시합니다. GitHub Actions에서 기존 in-house spec 검사가 성공하고 두 리뷰가 통과하면 다음 실행에서 PR을 리뷰 가능 상태로 바꿉니다. `inhouse`에 반영하려면 PR을 병합합니다.

Codex는 호스트에 저장된 ChatGPT 구독 로그인을 사용합니다. `codex login status`로 인증 상태를 확인합니다.
`gh`에 이 저장소의 브랜치와 워크플로 변경을 푸시하고 PR을 열 수 있는 계정으로 로그인합니다.
Claude는 기존 로컬 CLI 로그인을 사용합니다.

Codex는 CLI의 기본 모델을 사용합니다. 필요하면 `CODEX_MERGE_MODEL`, `CODEX_REVIEW_MODEL`, `CODEX_VERIFY_MODEL`로 바꿉니다.
Claude의 기본 모델은 `sonnet`이며 `CLAUDE_SYNC_MODEL`로 바꿉니다.
모델 소견은 로컬 Git 디렉터리의 `upstream-sync/run.*/summary.md`에서 확인합니다.

## 포크의 GitHub Actions

업스트림 검사를 통과한 릴리스라도 `inhouse`의 변경과 합친 결과는 별도로 검증합니다.
`In-house spec bundle`, 마이그레이션, RuboCop/ESLint 등 린트, 변경 경로에 해당하는 프런트엔드·BlockNote·Hocuspocus 테스트는 유지합니다.
업스트림 전체 Rails 테스트는 `opf`의 전용 러너를 사용하므로 사내 묶음으로 대체하며, 두 테스트 범위는 같지 않습니다.

- `ai-involvement-check.yml`, `cla.yml`, `label-contribution.yml`은 업스트림 기여 절차이고 이 공개 포크의 `pull_request_target` 정책에 맞지 않습니다. 파일을 지우거나 정책을 완화하지 않고 저장소의 Actions 설정에서 세 워크플로를 비활성화했습니다. 공식 업스트림 티켓을 검사하는 `work-package-check.yml`도 비활성화했습니다. `danger.yml`, 공식 릴리스·배포 작업은 기존 업스트림 전용 조건을 유지합니다.
- GitHub `Dependency review`는 업스트림에만 남깁니다. `In-house dependency review`는 의존성 잠금 파일이 바뀐 `inhouse` PR에서 OSV로 기존과 변경 후를 비교합니다. 새 발견 또는 스캔 실패는 실패로 표시합니다. 수동 실행으로 기존 취약점을 포함한 전체 스캔을 할 수 있습니다.
- 경로 필터가 있는 검사는 모든 PR에서 실행되지 않으므로 전역 필수 체크로 그대로 지정하지 않습니다. 필수 검증을 추가할 때는 변경 없는 PR에서도 결과를 내는 별도 체크를 사용합니다.
- Dependabot 버전 업데이트는 기존대로 꺼 둡니다. 버전 업데이트와 보안 알림·보안 업데이트는 별개입니다. 이전 Dependabot 브랜치에서 발생한 보안 경고와 테스트 실패는 CI 잡을 끄는 것으로 해결되지 않습니다.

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
