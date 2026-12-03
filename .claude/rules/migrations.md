---
paths:
  - "db/migrate/**"
  - "modules/*/db/migrate/**"
  - "app/models/**"
---

# Schema and model changes

- Change the schema only with a new migration. `schema_format` is `:sql` and `db/structure.sql` is not committed, so read `db/migrate/tables/*.rb` plus later migrations to learn the current schema.
- Some relations have no DB foreign key (for example `relations.from_id/to_id`). Check model `dependent:` options and services, not only FKs, before deleting or moving data.
- Destructive migrations (dropping tables or columns, data rewrites) need the owner's approval first.
- Run migrations in Docker: `bin/compose exec backend bundle exec rails db:migrate`.
- Schema overview and ownership: `docs/inhouse/data-model.md`.
