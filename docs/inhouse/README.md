# 사내 포크 운영

이 포크는 업스트림 `opf/openproject`의 안정 릴리스 태그를 기준으로 사내 패치를 얹어 운영합니다.
기준 브랜치는 `inhouse`이고, 첫 기준점은 `v18.0.0`입니다.

## 토큰 없이 여는 Enterprise 기능

`OPENPROJECT_UNLOCKED__FEATURES`에 기능 이름을 쉼표나 공백으로 나열합니다.
목록에 든 기능은 `EnterpriseToken.allows_to?`가 토큰 없이 `true`를 반환합니다.

```shell
OPENPROJECT_UNLOCKED__FEATURES="xwiki_integration,time_entry_time_restrictions,resource_management,calculated_values,baseline_comparison,team_planner_view,work_package_sharing,placeholder_users,customize_life_cycle,custom_actions,work_package_subject_generation,project_creation_wizard,custom_field_hierarchies,internal_comments,portfolio_management,define_custom_style"
```

- 이 설정은 환경변수나 `config/configuration.yml`로만 바꿀 수 있고 관리자 화면에서는 바꿀 수 없습니다.
- `/api/v3/configuration`의 `availableFeatures`에는 활성 토큰의 기능과 이 설정에 든 기능이 함께 들어갑니다. 프런트엔드도 이 목록으로 기능 사용 여부를 판단합니다.
- 사내 이슈에서 쓰는 기능 이름은 간트 기준선 비교(#10)의 `baseline_comparison`, 팀 플래너(#11)의 `team_planner_view`, 작업 패키지 공유(#12)의 `work_package_sharing`입니다.

## 기능별 사용 안내

- [간트 기준선 비교](features/baseline_comparison.md)는 간트 차트에서 현재 일정과 과거 일정을 비교합니다.
- [팀 플래너](features/team_planner_view.md)는 담당자별 작업 일정을 한 달력에서 보고 조정할 수 있습니다.
- [작업 패키지 공유](features/work_package_sharing.md)는 작업 패키지별로 보기, 댓글 또는 편집 권한을 줄 수 있습니다.
- [플레이스홀더 사용자](features/placeholder_users.md)는 계정 없는 인원에게 작업과 프로젝트 역할을 배정합니다.
- [리소스 관리](features/resource_management.md)는 리소스 플래너에서 사람별 작업량을 계획하고 작업에 시간을 배정합니다.
- [수명 주기 사용자 지정](features/customize_life_cycle.md)은 프로젝트 단계와 게이트를 직접 정의합니다.
- [자동화](features/custom_actions.md)는 작업 패키지에 버튼을 추가해 상태·담당자 등 여러 값을 한 번에 바꿉니다. 기능 이름은 `custom_actions`입니다.
- [작업 패키지 제목 자동 생성](features/work_package_subject_generation.md)은 유형별 패턴으로 작업 패키지 제목을 만듭니다. 자동화(`custom_actions`)와 함께 쓰는 별도 키입니다.
- [프로젝트 시작 요청](features/project_creation_wizard.md)은 프로젝트 관리자가 단계별로 프로젝트 정보를 채워 제출하게 합니다.
- [사용자 정의 필드 계층](features/custom_field_hierarchies.md)은 부서·분류처럼 트리 구조 값을 갖는 사용자 정의 필드를 만듭니다.
- [포트폴리오 관리](features/portfolio_management.md)는 여러 프로젝트를 포트폴리오와 프로그램으로 묶어 관리합니다.
- [디자인](features/define_custom_style.md)은 테마, 색상, 로고, 파비콘, PDF 내보내기 스타일을 조직에 맞게 바꿉니다. 기능 이름은 `define_custom_style`입니다.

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

GitHub Actions의 `In-house upstream release sync`가 기본 브랜치 `inhouse`에서 매시 11분과 41분(UTC)에 실행되고, 동기화 PR의 `In-house spec bundle`·`In-house lint baseline`·프런트엔드·BlockNote·Hocuspocus·마이그레이션·OSV 워크플로가 끝날 때도 실행됩니다. 별도 서버나 시스템 타이머는 필요 없습니다. `opf/openproject`의 공식 최신 안정 릴리스가 대상이며 새 메이저도 포함합니다. 같은 조회 간격에 여러 안정 릴리스가 게시되면 최신 릴리스만 대상으로 삼습니다.

1. 새 릴리스를 `sync/<태그>` 브랜치 하나와 PR 하나로 준비합니다. `inhouse`가 바뀌면 봇이 만든 후보를 새 기준 커밋 위에 다시 만들어 같은 브랜치에 강제 푸시하고, 사람이 수정한 브랜치는 건드리지 않습니다. 다른 동기화 PR(이전 릴리스, 예전 `sync/<태그>-<기준 커밋>` 이름)은 동기화 앱(`dyu-openproject-release-sync`)이 연 PR이고 헤드가 손대지 않은 후보일 때만 "Superseded by #N" 댓글과 함께 닫습니다. 손대지 않은 후보는 릴리스 커밋 그대로인 충돌 placeholder이거나, 동기화 계정이 만든 깨끗한 병합 커밋(병합 결과 트리와 같음)입니다. 그 밖의 헤드는 수동 작업이 있을 수 있으므로 열어 둡니다. 같은 기준 커밋의 후보나 충돌로 닫힌 PR이 있으면 다시 열지 않습니다. 충돌이 있으면 해결하거나 태그하지 않고 검토용 초안 PR을 열고, `inhouse`가 바뀔 때마다 병합을 다시 시도해 충돌이 사라지면 같은 PR을 정상 후보로 바꿉니다.
2. 충돌 없는 후보는 업스트림 태그와 완전히 같은 파일의 기존 줄 끝 공백만 예외로 처리합니다. 호스팅 러너는 Claude CLI로 코드 리뷰와 테스트 범위 리뷰를 각각 수행합니다. 리뷰에는 포크와 업스트림이 함께 바꾼 파일의 포크 변경, 업스트림 변경, 병합 결과를 따로 보여 주고, 업스트림 변경은 그대로 받아들이는 것으로 판단하게 합니다. 포크 변경이 사라지거나 깨질 때만 변경을 요청합니다. 판정은 후보 커밋과 `upstream_agent.py` 내용별로 저장하므로 리뷰 스크립트가 바뀌면 다시 판정합니다. 두 결과가 모두 통과하지 않으면 자동 머지하지 않습니다.
3. 다음 실행에서 두 리뷰, `In-house spec bundle`, `In-house lint baseline`, 그리고 후보 변경으로 실행되는 마이그레이션·프런트엔드·BlockNote·Hocuspocus·OSV 워크플로가 모두 성공해야 머지합니다. 적용 여부는 후보에 있는 각 워크플로의 `pull_request` 경로 필터로 판단하고(`script/inhouse/workflow_triggers.py`), 적용 대상 실행이 없거나 대기 중이거나 실패하면 막습니다. 비밀값이 없는 별도 잡이 실패한 기능 테스트 잡을 한 번만 다시 실행하고, 다시 실패하면 머지하지 않습니다. 머지 커밋의 부모와 Git 트리를 확인한 뒤 해당 버전 태그를 붙입니다.
4. `In-house lint baseline`은 동기화 PR의 RuboCop·Typos·Yamllint 실행을 기다립니다. 모두 성공하면 통과합니다. 실패한 실행이 있으면 로그에서 모든 진단을 읽고, 진단이 있는 파일이 릴리스 태그의 blob과 같은지 확인한 뒤, 릴리스 태그의 워크플로가 쓰는 같은 도구와 버전(Gemfile.lock의 RuboCop과 확장, `typos-core.yml`의 typos 바이너리와 체크섬, `yamllint-core.yml`의 reviewdog 이미지)으로 태그를 다시 검사합니다. 같은 파일·규칙·위치·메시지가 모두 재현될 때만 통과합니다. 진단을 읽지 못하거나, 포크가 바꾼 파일에 진단이 있거나, 재현되지 않는 진단이 있거나, 도구 실행이 실패하면 막습니다. PR에 `lint-baseline-selftest` 라벨을 붙이면 PR #50의 v18.0.3 후보로 이 검사를 실제로 실행합니다.

자동 머지를 활성화하기 전에 `inhouse` 클래식 브랜치 보호에서 GitHub Actions의 `In-house spec bundle`을 필수로 지정하고, 최신 기준 브랜치 검사와 관리자 우회 금지를 켭니다. 보호 설정을 확인할 수 없으면 PR만 남깁니다.

- 포크 한 곳에만 설치한 GitHub App의 Client ID를 Actions 변수 `UPSTREAM_SYNC_APP_CLIENT_ID`, 개인 키를 Actions 시크릿 `UPSTREAM_SYNC_APP_PRIVATE_KEY`로 설정합니다. 최소 저장소 권한: Administration·Actions·Checks 읽기, Contents·Pull requests·Workflows 읽기/쓰기. 앱에 브랜치 보호 우회 권한을 주지 않습니다.
- 기존 `CLAUDE_CODE_OAUTH_TOKEN` 시크릿을 리뷰에 사용합니다. 자격 증명 중 하나라도 없으면 예약 실행은 최신 안정 버전만 표시하며 PR·머지·태그를 만들지 않습니다. 기본 `GITHUB_TOKEN`으로 PR을 만들면 후속 PR 검사가 수동 승인 상태가 될 수 있으므로 쓰기용으로 대체하지 않습니다.
- Actions에서 기본값 `dry_run: true`로 실행하면 원격 브랜치·PR·태그에 쓰지 않고 후보를 점검합니다. 비밀이 설정된 뒤에만 `dry_run: false`로 직접 실행합니다. 자동 머지 전에 후보와 태그 복구 기록을 Actions 캐시에 저장하고, 실제 저장을 확인합니다. 캐시에 시크릿이나 모델 입력은 저장하지 않습니다.

### 업스트림 릴리스로 바뀐 운영 동작

- v18.0.3(업스트림 보안 변경 8a5d60af, #27724): 세션 TTL이 기본으로 켜지고 15분입니다(`session_ttl_enabled: true`, `session_ttl: 15`). 이전 기본값은 꺼짐, 120분이었습니다. 필요하면 관리 화면이나 `OPENPROJECT_SESSION__TTL__ENABLED`, `OPENPROJECT_SESSION__TTL` 설정으로 조정합니다.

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
