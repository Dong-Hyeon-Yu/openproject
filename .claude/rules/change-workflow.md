# Change workflow (every change, however small)

1. **Requirement analysis.** Restate the behaviour wanted, the business domains and the affected modules. Resolve ambiguity before going on.
2. **Impact analysis, graph first, then source.** Cover affected files, classes and methods, transitive callers and callees, API endpoints, frontend consumers, tables, `modules/*` that extend the code (`add_api_endpoint`, `extend_api_response`, `patches`), events and jobs, Docker services, and relevant specs.
3. **Cross-layer compatibility.** Check frontend ↔ API v3 (HAL payloads, `docs/api/apiv3/` spec), ORM ↔ migrations, authn/authz and Enterprise gates (`EnterpriseToken.allows_to?`, `OPENPROJECT_UNLOCKED__FEATURES`), events, env vars and settings, Docker networking.
4. **Plan, then wait for the owner's approval.** Present the requirement summary, the current architecture, affected services and files, call-chain evidence, API/DB/infra impact, regression risks, required tests and the implementation order. Do not implement before approval.
5. **Implement minimally.** Follow the existing architecture. No drive-by refactors. Keep backward compatibility. Change the schema only through migrations. Update docs and specs. Re-index after significant changes.
6. **Validate with the real commands.** Run the rspec files you touched (`bin/compose rspec <file>` in Docker), frontend lint, typecheck and tests, migrations, and `docker compose config`. Never report a test as passed unless it ran and passed.
7. **Final impact report.** List modified files, affected services, changed APIs and DB structures, infra changes, tests run with results, remaining risks and unverified dependencies.

Label every claimed relationship **Verified**, **Inferred** or **Unknown**. Never invent one to complete a diagram.
