# In-house fork (Dong-Hyeon-Yu/openproject)

<!-- Kept in .claude/rules/ instead of AGENTS.md/CLAUDE.md so weekly upstream merges never conflict. -->

- This fork builds on upstream release tags on the `inhouse` branch. In-house patches, the spec bundle (`script/inhouse/spec_bundle`) and the upstream-sync workflow are described in `docs/inhouse/README.md`. Read it before touching anything it lists.
- Upstream `docs/` is the public docs-site source. Put in-house docs only under `docs/inhouse/` (Korean, like the existing files).
- System docs: `docs/inhouse/architecture.md`, `docs/inhouse/dependency-map.md`, `docs/inhouse/data-model.md`, `docs/inhouse/api-contracts.md`. Update them in the same change when you change what they describe.

## Code intelligence: codebase-memory-mcp

- `.mcp.json` registers `codebase-memory-mcp` (pinned v0.12.1, user-local binary). Setup, tool list and limits: `docs/inhouse/ai-development.md`.
- Start impact analysis with the graph (`search_graph`, `trace_path`, `detect_changes`, `query_graph`), then confirm every claim in source.
- Known gaps in this repo: Grape API v3 endpoints have no handler edges (`HANDLES` = 0), DB tables are not graph nodes, and outbound Ruby `CALLS` often point to unrelated methods with the same name. Use `search_code` and source reading for these.
- No result in the graph is not proof of absence. Run `check_index_coverage` on the paths first.
- Re-run `index_repository` after significant changes.

## Docker in this checkout

- The account reaches Docker through the `docker` group. If `docker` reports permission denied, run it via `sg docker -c "<command>"`.
- Other worktrees run their own stacks (for example the `inhouse-xwiki-e2e` project from the `vodyanoy` worktree). Never start, stop, recreate or remove containers you did not start in this task.
- The root `docker-compose.yml` needs `LOCAL_DEV_CHECK` set, and worktrees share the default ports 3000 and 4200.
