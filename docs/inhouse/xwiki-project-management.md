# XWiki 18.4.8용 project-management-openproject-api 빌드

대상: [xwikisas/project-management](https://github.com/xwikisas/project-management) `main` (`40c35230`, 버전 1.5.2-SNAPSHOT).
이 저장소의 최소 지원 버전은 XWiki 15.10이고, 부모 POM은 `xwikisas-parent-platform` 15.10-6입니다.

## 결론

- `project-management-openproject-api`와 의존 모듈(compat, api, livedata, presets-api, macro, relations-api)은
  XWiki 18.4.8을 대상으로 빌드됩니다. 단, 소스 패치 3줄과 빌드 옵션이 필요합니다.
- 단위 테스트는 그대로 통과하지 않습니다. 원인은 테스트 classpath이고, 제품 코드의 실패는 아닙니다(아래 "테스트" 참고).
- 실제 XWiki 18.4.8 위에서 설치하고 동작을 확인하지는 못했습니다(아래 "검증하지 못한 것" 참고).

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

## 빌드

```shell
git clone https://github.com/xwikisas/project-management.git
cd project-management
git apply /path/to/openproject/docs/inhouse/xwiki-project-management-18.4.8.patch

mvn -pl project-management-openproject/project-management-openproject-api -am install \
  -Dmaven.test.skip=true -Dxwiki.spoon.skip=true -Dxwiki.revapi.skip=true \
  -Dxwiki.enforcer.skip=true -Dxwiki.enforcer.enforce-jaxb.skip=true \
  -Dxwiki.enforcer.enforce-jaxrs1.skip=true -Dxwiki.enforcer.enforce-open-json.skip=true
```

결과물: `project-management-openproject/project-management-openproject-api/target/project-management-openproject-api-1.5.2-SNAPSHOT.jar`.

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

## 검증하지 못한 것

Docker로 XWiki 18.4.8, subwiki 2개, 이 OpenProject를 띄워 OAuth 연결과 subwiki별 검색·링크·생성을 확인하는 단계는 하지 못했습니다.
작업 환경의 사용자가 `docker` 그룹에 없어 Docker 소켓에 접근할 수 없었습니다.
확인이 필요한 위험은 다음과 같습니다.

- `-api` JAR만 설치했을 때 `/rest/openproject/*`가 동작하는지. 일부 코드가 `-ui` XAR에 있는 `OpenProject.Code.*` 클래스 문서를 읽습니다.
- `project-management-api`가 선언한 `jsr311-api`(JAX-RS 1)가 Extension Manager 설치 때 XWiki 18의 JAX-RS 2.1과 충돌하는지.

업스트림 저장소의 `project-management-test-docker`에 XWiki와 OpenProject를 함께 띄우는 기능 테스트가 있습니다.
런타임 확인은 이것을 18.4.8로 돌리는 것부터 시작하는 편이 빠릅니다.
