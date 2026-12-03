# XWiki 18.4.8용 project-management-openproject-api 빌드

대상: [xwikisas/project-management](https://github.com/xwikisas/project-management) `main` (`40c35230`, 버전 1.5.2-SNAPSHOT).
이 저장소의 최소 지원 버전은 XWiki 15.10이고, 부모 POM은 `xwikisas-parent-platform` 15.10-6입니다.

## 결론

- `project-management-openproject-api`와 의존 모듈(compat, api, livedata, presets-api, macro, relations-api)은
  XWiki 18.4.8을 대상으로 빌드됩니다. 단, 소스 패치와 빌드 옵션이 필요합니다.
- 단위 테스트는 그대로 통과하지 않습니다. 원인은 테스트 classpath이고, 제품 코드의 실패는 아닙니다(아래 "테스트" 참고).
- XWiki 18.4.8에 설치해 OpenProject와 연동되는 것을 확인했습니다. 역참조를 포함해 `-ui` 없이 동작합니다([E2E 결과](xwiki-e2e/README.md)).

## 준비물

- JDK 21 (XWiki 18.4.8의 `xwiki.java.version`)
- Maven 3.9
- 저장소: `https://nexus.xwiki.org/nexus/content/groups/public`와 Maven Central

## 소스 패치

[xwiki-project-management-18.4.8.patch](xwiki-project-management-18.4.8.patch)를 적용합니다.

1. 루트 `pom.xml`에 `platform.version`, `commons.version`, `rendering.version`을 18.4.8로 고정합니다.
   `-Dplatform.version=18.4.8`처럼 명령행으로만 넘기면, 설치된 모듈 POM을 의존성으로 읽을 때 부모의 15.10이 다시 쓰입니다.
   그러면 `xwiki-platform-livedata-api`가 15.10으로 섞이고 `project-management-macro`가 컴파일되지 않습니다.
2. `BaseOpenProjectWikiSearchResource`: XWiki 18.4.8에는 Solr 서버 클래스 `org.apache.solr.search.SolrQueryParser`가 없습니다.
   SolrJ의 `ClientUtils.escapeQueryChars`로 바꿉니다. 이 함수는 공백과 `;`도 이스케이프하는데, `*값*` 와일드카드 안에서는 이 편이 안전합니다.
3. `StyleSetupJobSchedulerListener`: XWiki 18.4.8의 스케줄러 API는 Quartz `SchedulerException`을 던지지 않습니다.
   `catch`에서 그 예외를 뺍니다.
4. `BaseOpenProjectWikiSearchResource.maybeAddInstanceFilter`: `instance` 필터 값마다 와일드카드에 구문 검색을 더합니다.
   `-ui`가 없으면 OpenProject의 installation UUID로 직접 검색하는데, 하이픈이 든 UUID는 와일드카드로 찾을 수 없습니다.
   이 패치가 없으면 OpenProject에서 역참조(XWiki 페이지가 가리키는 작업 패키지)가 비어 보입니다.
   자세한 원인은 [E2E 문서](xwiki-e2e/README.md#역참조에-커넥터-패치가-필요한-이유)에 있습니다.

## 빌드

```shell
git clone https://github.com/xwikisas/project-management.git
cd project-management
git apply /path/to/openproject/docs/inhouse/xwiki-project-management-18.4.8.patch
mvn versions:set -DnewVersion=1.5.2-inhouse.2 -DgenerateBackupPoms=false

mvn -pl project-management-openproject/project-management-openproject-api -am install \
  -Dmaven.test.skip=true -Dxwiki.spoon.skip=true -Dxwiki.revapi.skip=true \
  -Dxwiki.enforcer.skip=true -Dxwiki.enforcer.enforce-jaxb.skip=true \
  -Dxwiki.enforcer.enforce-jaxrs1.skip=true -Dxwiki.enforcer.enforce-open-json.skip=true
```

결과물: `project-management-openproject/project-management-openproject-api/target/project-management-openproject-api-1.5.2-inhouse.2.jar`.

버전을 바꾸는 이유: extensions.xwiki.org 스토어에 패치하지 않은 `1.5.2-SNAPSHOT`이 있어, 같은 버전이면 Extension Manager가 그쪽을 고를 수 있습니다.
패치를 바꾸면 끝자리(`inhouse.N`)를 올립니다. 같은 버전을 다시 설치하면 XWiki가 이미 설치된 JAR을 그대로 씁니다.

옵션이 필요한 이유:

- enforcer: 15.10 부모의 규칙이 XWiki 18.4.8 자체의 의존성을 금지합니다.
  `javax.xml.bind:jaxb-api`, `javax.ws.rs:javax.ws.rs-api` 2.1(JAX-RS 1만 허용하는 규칙), `org.json:json`이 걸립니다.
  `xwiki.enforcer.enforce-jaxb.skip`은 `xwiki.enforcer.skip`을 따르지 않으므로 따로 넘겨야 합니다.
- spoon, 테스트: `project-management-macro`의 테스트 소스가 XWiki 18.4.8에서 사라진 `RenderingTests`를 씁니다.
- revapi: 15.10 기준 API 호환성 검사라서 의미가 없습니다.

부모를 `xwikisas-parent-platform` 17.10으로 올리는 방법도 시도했지만, 그 부모는 `javax.ws.rs:jsr311-api`(JAX-RS 1)의 버전을 관리하지 않습니다.
`project-management-api`와 `-livedata`가 이 의존성을 선언하므로 POM 단계에서 실패합니다.
제대로 18.x를 대상으로 하려면 업스트림이 JAX-RS 2.1로 옮겨야 합니다.

## 테스트

`project-management-openproject-api` 단위 테스트는 885개 중 363개가 통과합니다.
나머지 522개는 테스트 클래스가 통째로 오류입니다.
520개는 `NoClassDefFoundError: jakarta/annotation/Priority`(XWiki 18 컴포넌트 매니저가 쓰는 jakarta annotation API가 15.10 부모의 테스트 classpath에 없음),
2개는 JAX-RS 1 `com.sun.ws.rs.ext.RuntimeDelegateImpl` 누락입니다.
테스트 의존성에 `jakarta.annotation:jakarta.annotation-api`를 추가하면 대부분 풀릴 것으로 보지만(추정), 확인하지 않았습니다.

## 라이선스 검사 위치

- `-api` 모듈에는 라이선스 검사가 없습니다.
- `-ui` XAR은 `xwiki.extension.licensing.excludedDocuments`를 선언한 유료 확장입니다.
  라이선스 앱은 라이선스가 없으면 이 확장의 페이지 전체(`OpenProject.Code.OpenProjectConfiguration` 제외)를 막습니다.
  Velocity의 `$services.licensing.licensor.hasLicensureForEntity` 호출은 4개 페이지에 5곳 있습니다.
  `OpenProjectConfiguration`에 2곳, `OpenProjectSheet`, `CreateWorkPackagesExtensionPoint`, `EditWorkPackageExtensionPoint`에 1곳씩입니다.
- `-macro` 모듈에도 Java `LicenseChecker`가 있습니다. OpenProject, 차트, 캘린더, 작업 생성 매크로에서 씁니다.
  즉 "검사는 `-ui` Velocity 페이지 6곳뿐"이라는 전제는 맞지 않습니다.

## OpenProject가 XWiki에 요구하는 것

`modules/wikis`의 XWiki 공급자는 다음을 호출합니다.

- OAuth: XWiki OIDC Provider 확장의 `/oidc/authorization`, `/oidc/token`, `/oidc/userinfo` (scope `openid`)
- 표준 REST: `/rest/wikis`, `/rest/wikis/query`, `/rest/wikis/{wiki}/.../children`
- 이 확장의 REST(`-api` JAR): `/rest/openproject/metadata`, `/rest/openproject/documents`(조회·생성·ancestors),
  `/rest/openproject/links/workPackages/{id}`, `/rest/openproject/mentions`

subwiki별 검색·링크·생성은 `/rest/wikis`와 `docRef`의 wiki 부분으로 구분됩니다.

## 런타임 확인

[xwiki-e2e](xwiki-e2e/README.md)에 재현 가능한 compose 파일과 절차, 결과가 있습니다.
앞서 꼽은 위험은 이렇게 확인됐습니다.

- `-api` JAR만 설치해도 `/rest/openproject/*`의 메타데이터, 문서 조회·생성, ancestors, 링크 조회가 동작합니다.
  역참조 조회의 `instance` 필터만 `-ui`의 `OpenProject.Code.OpenProjectConfiguration`에 기대고, 소스 패치 4번으로 `-ui` 없이도 찾습니다.
- `jsr311-api`(JAX-RS 1) 의존성은 Extension Manager 설치를 막지 않았고, REST 리소스도 XWiki 18의 JAX-RS 2.1에서 동작합니다.
