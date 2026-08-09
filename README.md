# mise-monorepo-template

A polyglot monorepo that runs on [mise](https://mise.jdx.dev) and GitHub Actions —
**intentionally without Bazel**, Nx, Turborepo, or any other build system that
wants to own your builds.

Each project keeps its native build tool (`go build`, `cargo`, `gradle`, `bun`).
mise supplies the toolchains and a common task vocabulary; a small change-detection
action makes CI run only the projects a commit actually touched; `git subtree`
mirrors each project to its own public repo. That is the whole system.

```
.
├── .github/
│   ├── actions/project-matrix/   # changed files + catalog -> CI matrix
│   ├── scripts/check-catalog.sh  # keeps the catalog honest
│   ├── workflows/ci.yml          # tooling + pre-commit + test, per changed project
│   ├── workflows/mirror-upstream.yml
│   ├── workflows/labeler.yml
│   ├── labeler.yml
│   ├── projects.json             # the project catalog: one entry per project
│   └── pull_request_template.md
├── hello-go/                     # self-contained: go.mod is its own manifest
├── hello-rust/                   # self-contained: Cargo.lock is its own
├── hello-py/                     # uv workspace member — locked at the root
├── hello-web/                    # pnpm workspace member — locked at the root
├── pyproject.toml + uv.lock      # uv workspace root (one lock, one .venv)
├── package.json + pnpm-lock.yaml # pnpm workspace root (one lock, one store)
├── pnpm-workspace.yaml
├── docs/
├── .pre-commit-config.yaml       # hooks for the repo's own tooling only
├── mise.dev.toml                 # local-only tools (MISE_ENV=dev)
└── mise.toml                     # monorepo root: shared tools, subtree tasks
```

Every project carries its own `mise.toml` and `.pre-commit-config.yaml`; the two
workspace members add a `mise.ci.toml` holding CI-only policy.

## Quick start

```sh
git clone https://github.com/your-github-username/mise-monorepo-template.git
cd mise-monorepo-template
mise trust --all           # mise refuses to load untrusted configs
mise install               # installs the shared root toolchain
mise run //...:test        # installs each project's toolchain, then tests it
```

Everything is addressed by selector — `//<project>:<task>` — and works from any
directory in the repo. There is no `cd` step, which is what lets a workspace member
resolve against a lockfile that lives at the root:

```sh
mise run //hello-go:test         # one project's task
mise run //hello-web:check       # fmt:check + lint + typecheck + test
mise run //...:test              # every project that defines a `test` task
mise run --affected //...:test   # only projects touched since HEAD~1
mise run projects                # print the catalog
mise run pre-commit              # the repo's own tooling hooks (not the projects')
```

Projects that do not define the task are skipped rather than failing. CI runs the
identical commands — `mise run "//hello-web:test"` — so a red job reproduces locally
by copy-paste.

## How it works

**One toolchain declaration per project.** The root `mise.toml` sets
`monorepo_root = true` and lists each project in `[monorepo].config_roots`. Every
project's `mise.toml` inherits the root's `[tools]`, so the root holds only what
*everything* needs (here: `prek`, `jq`) and each project pins its own compiler.
Nobody installs Rust to work on the Go service. `mise.lock` files pin exact
versions and checksums per platform; CI keys its caches off them.

**Tools are split by environment, not just by project.** mise loads
`mise.<MISE_ENV>.toml` alongside each config, so a runner and a laptop get different
sets: `mise.ci.toml` (CI sets `MISE_ENV=ci`) carries what only a runner needs plus
CI-only policy — frozen lockfile installs, no interpreter downloads — while
`mise.dev.toml` (opt in with `export MISE_ENV=dev`) carries watchers and other local
conveniences that CI can never load. See
[docs/tool-environments.md](docs/tool-environments.md).

**Dependencies can be locked per project or per workspace.** `hello-go` and
`hello-rust` own their manifests. `hello-py` and `hello-web` are members of a uv and
a pnpm workspace whose single lockfile lives at the repo root — one resolution for
every member, one `node_modules`, one `.venv`. That costs something real, and
[docs/workspaces.md](docs/workspaces.md) is honest about it: change detection stops
working until the root lock is declared in the project's `extraPaths`, and a member
can no longer be mirrored out as a standalone repo.

**One task vocabulary.** Every project defines `test`, `fmt`, `lint`, `check`, and
`pre-commit` — implemented with its own native tooling. CI never learns what a
project is written in; it runs `mise run "//<project>:pre-commit"` and
`mise run "//<project>:test"` for whatever changed. Adding a Kotlin project changes
no workflow YAML.

**One catalog.** `.github/projects.json` lists each project, the CI modes it opts
into, its lockfile, any shared paths it depends on, and the paths to cache. The
`project-matrix` composite action intersects that catalog with the files a push or PR
touched and emits a `strategy.matrix.include` array per mode. Untouched projects
produce no jobs at all.

**One place to break.** The catalog is the thing that silently rots — a `lockfile`
pointing at a file that no longer exists produces a cache key that never invalidates,
and nothing fails. `.github/scripts/check-catalog.sh` runs on every PR and rejects
a catalog entry whose directory, `mise.toml`, lockfile, labeler entry, or
`config_roots` registration is missing.

**One review surface, many repos.** `git subtree` mirrors each project directory
to its own upstream repo whenever `main` changes, so consumers can clone a single
project while all development, review, and CI happen in one place.

- [docs/architecture.md](docs/architecture.md) — how the four pieces fit together
- [docs/adding-a-project.md](docs/adding-a-project.md) — the checklist
- [docs/workspaces.md](docs/workspaces.md) — root-managed lockfiles and their cost
- [docs/tool-environments.md](docs/tool-environments.md) — CI vs. dev vs. local tools

## Why not Bazel

Bazel (and Pants, Buck2, Nx, Turborepo) trade a large, permanent cost for benefits
that only pay off past a certain scale:

- **You rewrite every build.** Each project's native build must be re-expressed in
  Starlark, and every third-party dependency needs a rule. Gradle, `cargo`, Xcode,
  and Vite all have escape hatches, and each one is a bespoke project.
- **The ecosystem fights you.** `rules_go` and `rules_rust` lag their toolchains;
  IDE integration is second-class; a new dependency can mean writing a rule instead
  of adding a line to a manifest.
- **You maintain a build system, not a product.** Remote cache and executor
  infrastructure, toolchain registries, and hermeticity failures become someone's
  job.
- **The payoff is bounded by your repo.** Fine-grained caching and remote execution
  are transformative for thousands of interdependent targets. For a handful of
  loosely coupled projects, path-based change detection captures most of the win
  for a fraction of the cost.

What this template gives up, honestly: no cross-language dependency graph, so
change detection is directory-based, not import-based — touch a shared library and
you must decide (via `projects.json`) who rebuilds. No content-addressed remote
cache; CI relies on `actions/cache` keyed on lockfiles. No hermeticity guarantee —
mise pins tool *versions*, not the whole environment.

If you have hundreds of interdependent targets, a shared code layer every project
imports, or a build long enough that remote execution changes your day, adopt
Bazel. Below that, this setup gets you reproducible toolchains, per-project CI,
and a single review surface without a build-system migration.

## Making it yours

1. Rename or delete the `hello-*` projects. Dropping the last member of a workspace
   means deleting its root files too (`pnpm-workspace.yaml` + `package.json` +
   `pnpm-lock.yaml`, or `pyproject.toml` + `uv.lock`).
2. Update `[monorepo].config_roots` and `[vars].owner` in `mise.toml`.
3. Rewrite `.github/projects.json`, `.github/labeler.yml`, and the PR template's
   project list.
4. Create the labels the labeler references (it does not create them).
5. For subtree mirroring: add `"mirror"` to a project's `modes` and set the
   `MIRROR_PAT` secret. Not using it? Delete `.github/workflows/mirror-upstream.yml`
   and the subtree tasks in `mise.toml`.
6. Require the `ci-required` check in branch protection (not the per-project jobs —
   those are skipped when a project is untouched, and a skipped required check
   blocks merges forever).

## License

MIT
