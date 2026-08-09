# Architecture

Four pieces, each independent enough to delete: the mise config tree, the project
catalog, the CI matrix, and the subtree mirrors. A fifth concern cuts across them —
whether a project locks its own dependencies or shares a workspace lock at the repo
root — which [workspaces.md](workspaces.md) covers on its own.

## 1. The mise config tree

The root `mise.toml` declares `monorepo_root = true` and lists projects in
`[monorepo].config_roots`. Each listed directory has its own `mise.toml` that
inherits the root's settings and tools.

The rule that keeps CI fast: **the root `[tools]` table is in scope for every
project**, so anything listed there is installed by every job. Put a tool at the
root only when every project genuinely uses it. Everything else goes in the project
that needs it.

Config layering, in load order:

| File | Loaded when | Use for |
|---|---|---|
| `mise.toml` (root) | always | tools every project uses; repo-wide tasks |
| `<project>/mise.toml` | in that project | that project's toolchain and tasks |
| `<project>/mise.ci.toml` | `MISE_ENV=ci` | CI-runner-only tools; CI-only policy |
| `mise.dev.toml` | `MISE_ENV=dev` | local conveniences (watchers, REPLs) |
| `<project>/mise.local.toml` | always, gitignored | personal overrides |

`mise.ci.toml` matters more than it looks: tools needed only by a CI job stay out
of local installs *and* out of production image builds. `mise.local.toml` is loaded
unconditionally — including under `MISE_ENV=ci` — so never commit one.
[docs/tool-environments.md](tool-environments.md) covers the full split, including
why `MISE_ENV` cannot be set from inside a config.

### Tasks are addressed, not entered

`mise run "//<path>:<task>"` runs a task in its own config root from anywhere in the
repo. CI uses this instead of `cd`-ing into the project, which matters for the
workspace-based projects: pnpm and uv resolve against a lockfile at the repo root, so
a job pinned to a subdirectory would be working against half a workspace.

`//...` selects every config root; a project that does not define the task is skipped
rather than failing.

### Lockfiles

`[settings].lockfile = true` writes a `mise.lock` next to each `mise.toml`, pinning
exact versions plus per-platform URLs and checksums. Commit them. Refresh with:

```sh
mise lock -p linux-x64,macos-arm64
```

`jdx/mise-action` hashes `**/mise*.lock` into its tool cache key and runs
`mise install --locked` when a lock exists — so CI caches invalidate exactly when
locked versions change, and never otherwise. The catch: `--locked` fails for a tool
with no lock entry for the runner's platform, and the root config is in scope for
every job. Keep the root lock and every project lock complete for all platforms you
build on.

## 2. The catalog

`.github/projects.json` is the one place that knows a project exists:

```json
{
  "project": "hello-go",
  "path": "hello-go",
  "repo": "hello-go",
  "lockfile": "hello-go/go.mod",
  "modes": ["pre-commit", "test", "mirror"],
  "runner": "ubuntu-latest",
  "cachePaths": {
    "pre-commit": ["~/.cache/prek", "~/go/pkg/mod", "~/.cache/go-build"],
    "test": ["~/go/pkg/mod", "~/.cache/go-build"]
  }
}
```

| Field | Meaning |
|---|---|
| `project` | matrix name; appears in job titles and cache keys |
| `path` | directory, relative to the repo root. Doubles as the change-detection prefix and the mise selector (`//<path>:test`) |
| `repo` | upstream repo name for subtree mirroring |
| `lockfile` | hashed into the cache key — point at the real dependency lock (`go.sum`, `Cargo.lock`, or a workspace lock at the root such as `uv.lock`) |
| `extraPaths` | optional; shared files outside the project that belong to its build. Required when `lockfile` sits outside `path` |
| `modes` | which workflows this project opts into |
| `runner` | optional; pins the project to a runner (e.g. `macos-latest` for an iOS build) |
| `cachePaths` | per-mode cache paths |

`extraPaths` is what makes a root-managed workspace lockfile safe: a dependency bump
touches no file inside `hello-web/`, so without it the project whose dependencies
just changed would build nothing. `check-catalog.sh` rejects a `lockfile` outside
`path` that is missing from `extraPaths`.

A mode is just a string the workflows agree on. Adding a `deploy` mode means adding
it to a project's `modes` and reading `matrices.deploy` in a new workflow — the
action needs no change.

## 3. The CI matrix

`.github/actions/project-matrix` is a composite action that:

1. computes the changed files (PR: `base..head`; push: `before..after`; a branch's
   first push reports an all-zero `before`, so it falls back to every tracked file;
   `workflow_dispatch`: everything),
2. keeps catalog entries that list the requested mode **and** own at least one
   changed path — inside `path`, or matching an `extraPaths` entry,
3. emits one `strategy.matrix.include` array per mode.

`ci.yml` then runs two matrix jobs — `pre-commit` and `test` — each of which checks
out, installs mise scoped to that project's directory, restores the project's caches,
and runs `mise run "//<path>:<task>"` from the repo root. Nothing in the workflow
knows any project's language.

A third job, `tooling`, runs unconditionally and covers what belongs to no project:
workflow YAML (via actionlint), the catalog, the root config, docs. Its hooks live
in the root `.pre-commit-config.yaml`, scoped with a `files:` allowlist so they
never touch project directories. The root `pre-commit` task passes `--config` to
prek deliberately — prek is workspace-aware and would otherwise discover and run
every project's hooks, which fails in a job that installs no project toolchain.
actionlint is invoked as `mise x actionlint@latest --` rather than declared in the
root `[tools]`, because that table is in scope for every project's job.

Two details worth keeping:

**Pin mise-action to the root `min_version`.** A step parses `min_version` out of
`mise.toml` and feeds it to `jdx/mise-action`. One source of truth, and it defends
against a runner image that preinstalls an older mise — the action reuses the
preinstalled binary, which then rejects the config.

**Require `ci-required`, not the per-project jobs.** Per-project jobs are skipped
when their project is untouched, and a *skipped required check* blocks a merge
forever. `ci-required` always runs and passes only when every upstream job
succeeded or was legitimately skipped.

### Scaling up

If you outgrow GitHub-hosted runners, the two extensions that fit here without
changing the model:

- **Self-hosted runners.** Route with a repo variable —
  `runs-on: ${{ matrix.runner || vars.LINUX_RUNNER || 'ubuntu-latest' }}` — so you
  can flip between hosted and self-hosted by setting or deleting one variable.
- **A bucket-backed cache.** `runs-on/cache` is a drop-in for `actions/cache` that
  writes to S3-compatible storage. One trap: it treats `RUNS_ON_S3_BUCKET_CACHE` as
  "S3 mode on" whenever the variable is merely *defined*, and a workflow-level
  `env: X: ${{ … || '' }}` still defines it (as `""`). Export those variables to
  `$GITHUB_ENV` from a step guarded by `if: runner.environment == 'self-hosted'`
  instead, so they are genuinely absent elsewhere.

Also note: cached build artifacts link against system libraries, so include the OS
release in cache keys (`ci.yml` does) or a runner image upgrade will hand you
poisoned caches. And cargo target directories embed absolute paths — on ephemeral
self-hosted runners with a random work directory, a restored `target/` points at a
dead path; drop it and keep only `~/.cargo`.

## 4. Subtree mirrors

Opt a project in by adding `"mirror"` to its `modes` in the catalog. The example
projects are not opted in — they have no upstream repos — so the workflow selects
nothing out of the box.

Once opted in, each project lives in a subdirectory and is mirrored to a standalone
repo:

```sh
mise run remotes                        # add a git remote per mirrored project
mise run pull -- PROJECT=hello-go       # upstream -> monorepo
mise run push -- PROJECT=hello-go       # monorepo -> upstream
mise run pull:all
mise run push:all
```

`mirror-upstream.yml` does the push automatically on every `main` commit that
touches a project, using the same catalog and the `mirror` mode. It needs a PAT
with `Contents: Write` on the upstream repos, stored as the `MIRROR_PAT` secret.

The workflow fetches the downstream `main` before pushing so `git subtree split`
can resolve `git-subtree-split` footers and graft onto the downstream head instead
of rewriting its history.

Subtree, not submodule: the monorepo checkout is complete and buildable with no
extra commands, and contributors never learn submodule mechanics.

A workspace member cannot be mirrored as-is. `git subtree push` carries `hello-web/`
and leaves `pnpm-lock.yaml` at the root behind, so the mirror would not build — which
is why neither workspace member opts into `mirror` mode. Give the project its own
lockfile, or publish it to a registry instead.
