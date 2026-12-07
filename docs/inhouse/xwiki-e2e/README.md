# XWiki 18.4.8 연동 E2E

Docker로 아래를 띄우고 OpenProject의 XWiki 연동을 처음부터 끝까지 확인합니다.

- XWiki 18.4.8, subwiki `teama`와 `teamb`
- OIDC Provider 확장 2.31.0과 패치한 `project-management-openproject-api`
- `inhouse` 코드의 OpenProject (`OPENPROJECT_UNLOCKED__FEATURES=xwiki_integration,...`, Enterprise 토큰 없음)

## 준비물

- Docker Compose v2, `curl`, `python3`, `openssl`
- 호스트 포트 8081(XWiki), 8082(OpenProject)
- 버전을 `1.5.2-inhouse.2`로 바꿔 빌드한 커넥터가 든 로컬 Maven 저장소.
  [빌드 문서](../xwiki-project-management.md)의 패치를 적용한 뒤 실행합니다.

  ```shell
  mvn versions:set -DnewVersion=1.5.2-inhouse.2 -DgenerateBackupPoms=false
  mvn -Dmaven.repo.local=$HOME/pm-m2 -pl project-management-openproject/project-management-openproject-api -am install \
    -Dmaven.test.skip=true -Dxwiki.spoon.skip=true -Dxwiki.revapi.skip=true \
    -Dxwiki.enforcer.skip=true -Dxwiki.enforcer.enforce-jaxb.skip=true \
    -Dxwiki.enforcer.enforce-jaxrs1.skip=true -Dxwiki.enforcer.enforce-open-json.skip=true
  ```

  버전을 바꾸는 이유: extensions.xwiki.org 스토어에 패치하지 않은 `1.5.2-SNAPSHOT`이 있습니다.
  같은 버전이면 Extension Manager가 그쪽을 고를 수 있습니다.

## 실행

```shell
cd docs/inhouse/xwiki-e2e
PM_MAVEN_REPO=$HOME/pm-m2 ./run-e2e.sh
```

- 처음 실행하면 `.env`(`PM_MAVEN_REPO`, 임의의 `SECRET_KEY_BASE`)를 만듭니다.
- XWiki와 OpenProject 첫 기동에 몇 분 걸립니다.
- 스크립트는 여러 번 돌려도 같은 상태로 수렴합니다.
  처음부터 다시 하려면 `docker compose down -v`를 먼저 실행합니다.
- 마지막에 `SUMMARY n/m passed`를 출력합니다. `FAIL`이 하나라도 있으면 종료 코드가 1입니다.

계정:

| 대상 | 계정 |
| --- | --- |
| OpenProject <http://localhost:8082> | `admin` / `admin-e2e-password` |
| XWiki <http://localhost:8081> | `alice` / `alice-e2e-password`, `superadmin` / `superadmin-e2e` |

## 단계

`run-e2e.sh`가 하는 일:

1. `docker compose up -d`로 서비스를 띄우고 두 서버의 응답을 기다립니다.
2. XWiki `Inhouse` 공간에 스크립트 페이지 3개를 REST로 올립니다. superadmin 권한으로 실행됩니다.
   - [install-page.xwiki](install-page.xwiki): Extension Manager로 확장을 farm 범위에 설치합니다.
   - [setup-page.xwiki](setup-page.xwiki): subwiki, 사용자 alice, OIDC 클라이언트를 만들고 Bearer 인증을 켭니다.
   - [backlink-page.xwiki](backlink-page.xwiki): 작업 패키지를 가리키는 `ProjectManagement.Code.RelationClass` 객체가 든 페이지를 만듭니다.
3. `oidc-provider` 2.31.0과 커넥터 `1.5.2-inhouse.2`을 설치합니다.
4. `teama:Alpha.WebHome`("Alpha design notes")와 `teamb:Runbook.WebHome`("Bravo operations runbook")을 만듭니다.
   짧은 ID로 조회될 때까지 기다립니다.
5. Playwright 컨테이너([oauth-connect.mjs](oauth-connect.mjs))가 브라우저로 OAuth 연결을 합니다.
   OpenProject 로그인, XWiki 로그인, 동의, OpenProject로 돌아오기 순서입니다. 화면은 `shots/`에 저장합니다.
6. `teamb`에 작업 패키지를 가리키는 역참조 페이지를 만듭니다.
7. OpenProject 컨테이너에서 [e2e-check.rb](e2e-check.rb)를 `rails runner`로 실행합니다.
   UI가 쓰는 서비스 객체를 admin 사용자로 호출합니다.

## 결과 (2026-12-03, 커넥터 1.5.2-inhouse.2)

| 흐름 | 결과 |
| --- | --- |
| 토큰 없이 `xwiki_integration` 열기 (`EnterpriseToken.active?` false, `allows_to?` true) | 성공 |
| 환경변수 `OPENPROJECT_WIKI__PROVIDERS`로 공급자 시드, XWiki instance id 조회 | 성공 |
| XWiki 18.4.8에 패치한 커넥터 설치, `/rest/openproject/*` 동작 | 성공 |
| 브라우저 OAuth 연결 (OpenProject → XWiki OIDC → OpenProject), 토큰 저장 | 성공 |
| 토큰의 사용자가 `xwiki:XWiki.alice`로 매핑 | 성공 |
| 탐색: `teama`, `teamb`와 그 아래 페이지 | 성공 |
| subwiki별 검색: "Alpha"는 `teama`, "Bravo"는 `teamb`에서 찾음 | 성공 |
| `teama`, `teamb`에 새 페이지 만들고 작업 패키지에 링크 | 성공 |
| 검색으로 찾은 기존 `teamb` 페이지 링크, 링크한 페이지 조회 | 성공 |
| 역참조: XWiki 페이지가 가리키는 작업 패키지를 OpenProject에서 보기 | 성공 (커넥터 패치 필요, 아래) |
| XWiki 쪽 OpenProject 매크로, XWiki → OpenProject OAuth | 확인 안 함 (`-ui` 필요) |

새 위키 페이지의 부모 트리에서 이름에 공백이 있는 페이지도 펼칠 수 있습니다.
XWiki가 하위 페이지를 빈 목록으로 응답하면 트리에 빈 상태가 표시되고, 조회가 실패하면 오류가 표시됩니다.

### 역참조에 커넥터 패치가 필요한 이유

OpenProject는 `/rest/openproject/links/workPackages/{id}?instance=<installation_uuid>`를 부릅니다.
커넥터의 `BaseOpenProjectWikiSearchResource.maybeAddInstanceFilter`는 이 UUID를 XWiki에 등록된 OpenProject 연결 이름으로 바꿔 검색합니다.
연결은 `OpenProject.Code.OpenProjectConfiguration`의 `OpenProjectConnectionClass` 객체에 들어 있고, 이 클래스는 유료 `-ui` XAR에 있습니다.
사내에서는 `-ui`를 설치하지 않습니다.

연결이 없으면 커넥터는 UUID 그대로 `clientParams:(*<escape된 UUID>*)` 와일드카드로 검색합니다.
Solr가 `clientParams`를 토큰으로 나눠 색인하므로 하이픈이 든 UUID 와일드카드는 아무것도 찾지 못합니다.
패치 전 XWiki Solr에 직접 확인한 결과:

| 조건 | 결과 |
| --- | --- |
| `instance` 없이 `links/workPackages/1` | `teamb:Backlinks.WebHome` 찾음 |
| `clientParams:(*7b7c766f\-4971\-...*)` (원래 커넥터 검색) | 0건 |
| `clientParams:"7b7c766f-4971-..."` (구문 검색) | 1건 |

18.4.8 패치(`ClientUtils.escapeQueryChars`)는 원인이 아닙니다. 하이픈은 원래의 `SolrQueryParser.escape`에서도 똑같이 이스케이프됩니다.

[패치](../xwiki-project-management-18.4.8.patch)는 값마다 원래 와일드카드에 구문 검색을 OR로 더합니다(`*<escape된 값>* "<값>"`).
연결 이름에 하이픈이 든 경우도 같이 풀립니다. 원래 와일드카드는 그대로 두므로 전에 찾던 것은 계속 찾습니다.
같은 함수를 쓰는 `/rest/openproject/mentions`의 `instance` 필터에도 적용됩니다.

## 구성에서 짚을 점

- **Secure Context**: OpenProject는 HTTPS나 loopback이 아닌 위키 URL을 거부합니다. `http://xwiki:8080`로 시드하면 실패합니다.
  그래서 두 앱이 서로를 `localhost`로 보게 했습니다.
  socat 사이드카가 앱 컨테이너의 네트워크 네임스페이스(`network_mode: service:...`)에 들어가 포트를 전달합니다.
  OpenProject 안의 `localhost:8081`은 XWiki로, XWiki 안의 `localhost:8082`는 OpenProject로 갑니다.
  앱 컨테이너를 다시 만들면 사이드카도 다시 만들어야 합니다(`docker compose up -d --force-recreate <사이드카>`).
- **SSRF 차단**: OpenProject는 loopback과 사설망으로 가는 요청을 막습니다.
  여기서는 `OPENPROJECT_SSRF__PROTECTION__IP__ALLOWLIST="127.0.0.1 ::1"`로 풀었습니다.
  사내 운영에서 XWiki가 사설 IP에 있으면 그 IP를 이 목록에 넣어야 OAuth 콜백과 API 호출이 됩니다. 증상은 콜백의 `connection_error`입니다.
- **XWiki Bearer 인증**: OIDC Provider를 설치해도 XWiki REST는 Bearer 토큰을 받지 않습니다.
  `$services.security.authService.setAuthService('oidc-provider-bridge')`로 인증 서비스를 바꿔야 합니다.
  `xwiki.properties`에 적는 것으로는 바뀌지 않았습니다.
  안 하면 OAuth 콜백이 `unauthorized`로 끝나고 XWiki 로그에 `Authentication failure with login [null]`이 남습니다.
- **색인 지연**: 페이지를 만든 직후에는 짧은 ID 조회와 검색 계층 조회가 `not_found`를 돌려줍니다. Solr 색인이 비동기이기 때문이고, 몇 초 뒤 풀립니다.
  OpenProject에서 페이지를 만들고 바로 링크 목록을 열면 잠깐 "조회 안 됨"으로 보일 수 있습니다.
- **OpenProject 코드**: `openproject/openproject:18.0.0` 이미지에 사내 패치 파일 두 개를 마운트합니다.
  이미지 안의 원래 파일이 `v18.0.0`과 같은 것을 확인했으므로 `inhouse` 브랜치 코드와 같습니다.
- XWiki 기본 flavor는 설치하지 않습니다. 이 흐름에는 필요 없습니다.
