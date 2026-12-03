# 데이터 모델 (사내 포크)

기준: `inhouse` 브랜치, 2026-12-03. 표시: **[V]** 확인, **[I]** 추론, **[U]** 미확인.
이 문서는 마이그레이션 소스와 모델 소스를 읽고 썼습니다. 실제 DB(`db/structure.sql`이나 `\d`)와 대조하지는 못했습니다.
ORM 선언과 실제 스키마가 다를 수 있으니, 스키마 질문은 마이그레이션이나 실제 DB에서 확인하세요.

## 저장소

| 저장소 | 용도 | 근거 |
| --- | --- | --- |
| PostgreSQL(개발 `openproject/postgres:18`) | 모든 도메인 데이터, 세션, 잡 큐(GoodJob) | [V] `docker-compose.yml`, `Gemfile`(`pg`, `good_job`) |
| PostgreSQL 확장 | `btree_gist`, `pg_trgm`, `unaccent`, 버전 이름 콜레이션 | [V] `db/migrate/1000016_aggregated_migrations.rb` |
| memcached | Rails 캐시(개발은 `file_store`) | [V] `docker-compose.yml` env |
| 파일 저장소 | 첨부: 로컬(`opdata` 볼륨, `/var/openproject/assets`) 또는 S3(fog-aws) | [V] `docker-compose.yml`, `Gemfile` |
| Redis | 프로덕션 ActionCable 어댑터로만 선언. 실행 중인 all-in-one 컨테이너에는 없음 | [V] `config/cable.yml`, `docker top` |

## 마이그레이션 규칙

- 스키마는 마이그레이션으로만 바꿉니다. `config.active_record.schema_format = :sql`이고 `db/structure.sql`은 `.gitignore` 대상입니다 [V].
- 메이저 버전마다 이전 마이그레이션을 합칩니다(squash). 합친 결과가 `db/migrate/1000016_aggregated_migrations.rb`와 테이블 정의 `db/migrate/tables/*.rb`(테이블당 한 파일)입니다 [V] `docs/development/migrations/README.md`.
- 그 뒤의 마이그레이션은 날짜 접두사 파일(`db/migrate/2024...rb` 등, 코어 약 200개)입니다 [V].
- 모듈 마이그레이션은 `modules/<모듈>/db/migrate/`(합계 214개, `meeting` 42, `backlogs` 31, `costs` 13 등) [V].
- 도우미: `db/migrate/migration_utils/`(`permission_adder`, `setting_renamer`, `module_renamer`, `squashed_migration`, `typed_dag` 등) [V].
- 실행: Docker 개발 환경에서는 `bin/compose exec backend bundle exec rails db:migrate` [V] `docker/dev/AGENTS.md`.
- 사내 패치는 DB 스키마를 바꾸지 않습니다 [V] `git diff origin/dev...origin/inhouse`에 마이그레이션 없음.

## 핵심 엔터티

```mermaid
erDiagram
  projects ||--o{ work_packages : "project_id"
  types ||--o{ work_packages : "type_id"
  statuses ||--o{ work_packages : "status_id"
  users ||--o{ work_packages : "author_id / assigned_to_id / responsible_id"
  enumerations ||--o{ work_packages : "priority_id (IssuePriority)"
  work_packages ||--o{ work_packages : "parent_id"
  work_packages ||--o{ relations : "from_id / to_id"
  work_packages ||--o{ work_package_hierarchies : "ancestor/descendant"
  projects ||--o{ members : "project_id"
  users ||--o{ members : "user_id (Principal)"
  members ||--o{ member_roles : ""
  roles ||--o{ member_roles : ""
  roles ||--o{ role_permissions : ""
  projects ||--o{ versions : ""
  journals }o--|| users : "user_id"
  journals }o--|| work_package_journals : "data (polymorphic)"
  custom_fields ||--o{ custom_values : ""
  attachments }o--o| work_packages : "container (polymorphic)"
  users ||--o{ notifications : "recipient_id"
  journals ||--o{ notifications : "journal_id"
```

FK와 컬럼은 [V] `db/migrate/tables/*.rb`, 연관은 [V] `app/models/*.rb`입니다. `relations.from_id/to_id`는 DB FK가 없는 integer 컬럼이고(테이블 파일의 TODO), `attachments.container_*`와 `notifications.resource_*`는 다형 컬럼입니다 [V].

| 테이블 | 모델 | 메모 |
| --- | --- | --- |
| `projects` | `Project` | 작업공간. 포트폴리오·프로그램도 같은 테이블 [I] (`lib/api/v3/portfolios`, `programs`) |
| `work_packages` | `WorkPackage` | `type_id`, `project_id`, `status_id` FK(cascade), `parent_id`, `lock_version`(낙관적 잠금), 날짜·공수 필드 [V] |
| `users` | `Principal` STI: `User`, `Group`, `PlaceholderUser`, 그 아래 `SystemUser`, `ServiceAccount`, `Users::InexistentUser` | `type` 컬럼 [V] |
| `enumerations` | `Enumeration` STI: `IssuePriority` 등 | `type` 컬럼 [V] |
| `members`, `member_roles`, `roles`, `role_permissions` | 권한 모델 | `Member`는 `entity` 다형 연관도 가짐 [V] |
| `journals` + `*_journals` | `Journal`, `Journal::*Journal` | 변경 이력. `journable`(다형)과 `data`(다형, 스냅숏). `validity_period` 배제 제약 [V] |
| `custom_fields`, `custom_values`, `custom_options` | 사용자 정의 필드 | `custom_values.customized_type` 다형 [V] |
| `attachments` | `Attachment` | `container_type`/`container_id` 다형 [V] |
| `notifications`, `notification_settings`, `reminders` | 알림 | |
| `queries`, `views` | 저장된 조회 | |
| `oauth_applications`, `oauth_access_tokens`, `oauth_access_grants` | Doorkeeper(OAuth 서버) | [V] |
| `oauth_clients`, `oauth_client_tokens`, `remote_identities` | 외부 서비스용 OAuth 클라이언트 | 스토리지·위키 연동 |
| `enterprise_tokens` | `EnterpriseToken` | 사내 패치가 동작을 바꾸지만 스키마는 그대로 [V] |
| `good_jobs`, `good_job_executions`, `good_job_processes`, `good_job_batches`, `good_job_settings` | GoodJob | 잡 큐 [V] |
| `sessions` | DB 세션 저장 | [V] `config/initializers/session_store.rb`(`active_record_store`) |
| `settings` | `Setting` | 관리자 설정. 일부 설정은 env/`config/configuration.yml`로만 바뀜 [V] `config/constants/settings/definition.rb` |

모듈 테이블(예: `meetings`, `storages_*`, `webhooks_*`, `wikis_*`, `cost_entries`, `time_entries`)은 각 모듈의 `db/migrate`를 보세요.

## 데이터 소유권

모놀리스이므로 모든 테이블을 같은 Rails 앱이 소유합니다.
쓰기 경로 원칙: 컨트롤러·API 엔드포인트 → 서비스(`app/services/**`) → 계약(`app/contracts/**`) → 모델. 서비스 밖에서 모델을 직접 저장하는 코드도 있으니 영향 분석 때 `WRITES`/`CALLS`를 함께 확인하세요.
hocuspocus는 DB에 직접 접근하지 않고 OpenProject HTTP API를 거칩니다 [V] `extensions/op-blocknote-hocuspocus/src/services/resourceService.ts`.
