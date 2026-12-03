# Safety: ask the owner first

Never do these without the owner's explicit approval in this conversation:

- Run `docker compose down -v` or `bin/compose reset` (it deletes every volume with this directory's prefix), or remove Docker volumes or database files.
- Drop databases, run destructive migrations, or change production settings.
- Start, stop, recreate or remove existing containers while analysing.
- Overwrite uncommitted changes, or replace a config file without reading it first. Preserve existing settings and make the smallest edit.
- Commit or push.
- Print or index secrets. Never show `.env` values, tokens or passwords. `.cbmignore` keeps env files out of the code graph; keep it that way.
- Use `sudo` or overwrite global configuration. Stop and report what is needed instead.
