# cipp-dev-tools workspace

bootstrap workspace for CIPP monorepo dev. `CIPP\` is the monorepo clone (origin = your fork of CyberDrain/CIPP, upstream = CyberDrain/CIPP), gitignored here. `Craft\` is the Craft runtime clone (the C# host that serves the CIPP api container; same fork/upstream pattern against CyberDrain/Craft), also gitignored.

## dev environment

- `dev.ps1` launches the full local stack (azurite + Craft api container + module watcher + yarn frontend + storybook on :6006), everything at http://localhost:5196; `-NoStorybook` / `--no-storybook` skips the storybook tab
- `stop.ps1` stops the stack (compose down with the same -f chain, module watcher, frontend on :3000, storybook on :6006; azurite volume kept)
- azurite's table db is paged: shell `__azurite_db_table__.json` + one file per page of rows (`CIPP\build\tools\azurite-table-partition.js`). `python tools\clear-azurite-reporting.py -y` empties the reporting tables in place (config/secrets kept), `--list` shows per-table row counts, don't nuke the volume
- azurite crash-looping with `Cannot create a string longer than 0x1fffffe8`: a legacy single-file table db over v8's ~512MB string cap, the same command clears it and azurite pages the db on its next save. the api never comes up meanwhile, so the frontend tab sits on `Compiling /`
- any backend `.ps1` save makes the module watcher restart `cipp-api` (~20s warm-up, craft builds its route table at startup only), so a new `Invoke-*` answers `Endpoint 'X' not found` and curl can get HTTP 000 meanwhile: probe with `curl --retry 15 --retry-connrefused --retry-all-errors --retry-delay 4`. deleting an endpoint file doesn't recompile (touch a neighbouring ps1), and craft caches 2xx GETs for 600s (vary a query param when re-calling)
- the module watcher regenerates `CIPP\backend\Config\openapi.json` as a background job after a recompile that touched CIPPHTTP (it lands a minute or so after the api is back up), from `$Request.Query.X` / `$Request.Body.X` accesses, the comment directly above one becomes that field's description. its diff is generated output of your endpoint edit: keep that comment short and user-facing, revert the file when the diff only holds a throwaway probe endpoint
- `python tools\clear-frontend-cache.py` deletes the frontend's generated next output (`CIPP\frontend\out` + `.next`, dev and build), `--all` adds the storybook + vite caches under `node_modules`. refuses while the dev server is listening
- `tools\sync-dev.ps1` fast-forwards `dev` and `main` of `CIPP\` and `Craft\` from upstream into your forks and the local clones (fast-forward only, never switches branch; on a feature branch it moves the `dev` / `main` refs and prints how far the branch is behind `dev`; a branch with no local copy is synced in the fork only). `-Repo` / `-Branch` narrow it. it does not refresh the graph
- personal tweaks: drop a gitignored `docker-compose.override.yml` at this root, dev.ps1 / dev.sh chain it (upstream's own launcher would ignore it, explicit -f disables auto-merge)
- `setup.ps1` is idempotent, re-run to repair prereqs/remotes
- macos equivalents: `setup.sh` / `dev.sh` / `stop.sh` / `test.sh` / `graph-tools\*.sh` (graphify in `.venv`, dev tabs via Terminal.app; dev.sh reimplements the upstream launcher flow, upstream ships windows-only)

## frontend tests

vitest + storybook suite lives in the monorepo (`CIPP\frontend\tests`), run from `CIPP\frontend`: `yarn test` (both projects), `yarn test:unit`, `yarn test:storybook`, `yarn test:coverage`. `.\test.ps1` at this root forwards to those (`--unit` / `--storybook` / `--browser` / `--coverage` / `--watch`, extra args reach vitest). chromium once via `npx playwright install chromium` (lifecycle scripts disabled repo-wide, no auto-download). docs: `docs/dev-documentation/cipp-dev-guide/frontend-testing.md` and `frontend/tests/Overview.mdx` in the repo, toolchain traps in `spec\toolchain-notes.md` here.

## knowledge graph

`graphify-out\graph.json` is a directed graph of the monorepo + craft runtime. AST nodes plus cross-repo link passes: `http_calls` edges (frontend `/api/X` -> backend `Invoke-X`, and frontend -> craft-served auth/setup routes), `bridge_calls` edges (backend ps1 `[Craft.Services.X]::Y()` -> craft C# bridge methods), and `external_api` nodes for the microsoft endpoints craft hits (graph.microsoft.com, login.microsoftonline.com, ...). check it before grepping. `graphify-out\GRAPH_REPORT.md` has the community map, `route-orphans.json` / `craft-orphans.json` the unresolved links.

- query it with `python graph-tools\query.py` (`find <text>` / `node <id|label>` / `path <from> <to>` / `trace <ApiEndpointName>`), don't hand-roll graph.json scripts. `trace` prints the frontend -> backend -> craft -> microsoft chain for an endpoint (macos: `.venv/bin/python graph-tools/query.py`)
- graph builds run with `CIPP\` checked out on `dev` only, never a feature/preview branch (the committed graph tracks dev; check out dev, build, switch back)
- after code changes: `graph-tools\update-graph.ps1` (~10s, no LLM). `--cluster` re-clusters + regenerates the report
- full rebuild: `graph-tools\rebuild-graph.ps1` (needed when update refuses with the shrink-guard error, after `.graphifyignore` changes, to drop deleted docs, or when update logs an ID collision against a deleted path: dir renames collide the new nodes with the old ones and the prune drops both)
- doc changes are not picked up by these scripts: run a /graphify session (only changed docs re-extract, content-hash cache in `graphify-out\cache\semantic\`), then rebuild to merge
- graph.json + sidecars + the semantic cache are committed here, commit the refreshed files after updating so other clones skip the LLM recompute
- `GRAPH_REPORT.md` is written by `rebuild.py` before the link passes run and with a hardcoded 0 token cost, so its edge count leaves out every link-pass edge. for sizes read `graph.json` (node-link format: edges under `links`, the edge kind under `relation`, not `type`)
- a graph-tools script dying with `OSError: [Errno 22]` on the `graph.json` write (windows, transient file lock): re-run it, every pass is idempotent

## rules

- never run the /graphify skill or `graphify extract` against `CIPP\` or `Craft\` directly, work from this root, outputs stay here
- detect scope: `.graphifyignore` at this root (committed, root-anchored, graphify's fnmatch `*` crosses `/`). new vendored modules under `CIPP\backend\Modules\` need an entry
- the `!CIPP` and `!Craft` lines in `.graphifyignore` are load-bearing (workspace .gitignore excludes both clones and detect merges gitignores), never remove them
- link-pass edges carry synthetic `source_file` values `graph-tools/route-links` / `graph-tools/craft-links` (real path in `source_location`), never retag with real paths (build_merge replace-on-re-extract would wipe those files' AST nodes)
- graphifyy is pinned ==0.9.12, `spec\graphify-internals.md` lists the internals the toolkit depends on, re-verify before any bump
- `spec\cipp-openapi-v2.json` is an auto-generated OpenAPI snapshot of the CIPP API (2026-03-02, ~80% endpoint coverage), useful for request/response shapes but the graph + code are authoritative
- contributions: branch on your fork of CyberDrain/CIPP, PR to CyberDrain/CIPP `dev` (never `main`, release-only). commit in `CIPP\` only when the user asks, suggest message and stop
- `Craft\` is upstream-tracking for reading/tracing; treat commits there the same way (user asks first), craft PRs target CyberDrain/Craft `dev` like CIPP
