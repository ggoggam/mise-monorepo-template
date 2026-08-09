# Root-managed workspace lockfiles

`hello-go` and `hello-rust` each own their dependency manifest. `hello-py` and
`hello-web` do not: they are members of a workspace whose lockfile lives at the repo
root.

```
.
├── package.json           # pnpm workspace root (private, no source)
├── pnpm-workspace.yaml    # members + install-script allowlist
├── pnpm-lock.yaml         # ONE lock for every JS member
├── pyproject.toml         # uv workspace root (virtual: no [project])
├── uv.lock                # ONE lock for every Python member
├── hello-web/package.json      # member manifest — declares deps, does not lock them
└── hello-py/pyproject.toml     # member manifest — declares deps, does not lock them
```

## Why

One resolution for the whole repo. Two JS members cannot end up on different minor
versions of the same transitive dependency, a security bump is one changed file
rather than one per project, and pnpm links every member into a single root
`node_modules` backed by a content-addressed store instead of duplicating installs.
uv is the same idea: one `uv.lock`, one `.venv` at the root, members installed into
it in editable mode.

It also makes cross-member dependencies real. `hello-web` could depend on a sibling
package with `"workspace:*"`, and `hello-py` on a sibling with
`[tool.uv.sources] sibling = { workspace = true }` — resolved from the repo, never
from a registry.

## What it costs, and how the repo pays

**Change detection stops working by default.** A dependency bump edits
`pnpm-lock.yaml` at the root and nothing inside `hello-web/`, so a path-based matrix
would run no jobs at all for the project whose dependencies just changed. That is
the failure this repo's `extraPaths` field exists for:

```json
{
  "project": "hello-web",
  "path": "hello-web",
  "lockfile": "pnpm-lock.yaml",
  "extraPaths": ["pnpm-lock.yaml", "pnpm-workspace.yaml", "package.json"]
}
```

A change to any `extraPaths` entry selects the project exactly as a change inside its
directory would. `.github/scripts/check-catalog.sh` enforces the pairing: a `lockfile`
outside the project directory that is missing from `extraPaths` is an error, because
it would invalidate the cache key of a job that never runs.

**The blast radius is wider.** Touching the root lock rebuilds every member of that
workspace, not just the one you changed. With a handful of members that is the right
trade; with fifty it is the reason people reach for a real build graph.

**Mirroring a member to a standalone repo does not work as-is.** `git subtree push`
carries `hello-web/` and leaves `pnpm-lock.yaml` behind, so the mirror is unbuildable.
That is why neither workspace member opts into `mirror` mode. If you need a member
mirrored, either give it its own lockfile (leaving the workspace) or publish it to a
registry instead.

**Tasks run from the member, resolve at the root.** Both tools walk up to find the
workspace root, so `mise run //hello-web:test` works from anywhere — but mise's
`sources`/`outputs` must name the real paths, which are partly outside the project:

```toml
[tasks.install]
run = "pnpm install"
sources = ["package.json", "../pnpm-lock.yaml", "../pnpm-workspace.yaml"]
outputs = ["../node_modules/.modules.yaml"]
```

Get this wrong and mise either re-installs on every task or skips an install it
needed.

## Frozen in CI, mutable locally

A developer adding a dependency should be able to update the lock. A CI runner never
should — if `pnpm-lock.yaml` and `package.json` disagree, the honest outcome is a red
build, not a silent re-resolution that tests a dependency set existing on no other
machine. The tasks themselves stay mutable, and the CI-only mise layer supplies the
policy:

```toml
# hello-py/mise.ci.toml — loaded only when MISE_ENV=ci
[env]
UV_LOCKED = "1"
UV_PYTHON_DOWNLOADS = "never"
```

```toml
# hello-web/mise.ci.toml — loaded only when MISE_ENV=ci
[env]
CI = "true"
```

Both were chosen by testing that they actually fail a stale lock, which is less
obvious than it sounds:

- **`UV_LOCKED`, not `UV_FROZEN`.** `UV_FROZEN` only means "do not update the lock";
  uv then syncs a stale one without complaint, so the exact mistake the setting is
  meant to catch passes silently. `UV_LOCKED` asserts the lock is already current.
- **`CI`, not `NPM_CONFIG_FROZEN_LOCKFILE`.** pnpm 11 ignores the `npm_config_*`
  environment variables for this setting. It enables `--frozen-lockfile` when `CI` is
  set, and GitHub's runners already export it — but setting it in the layer is what
  makes `MISE_ENV=ci mise run "//hello-web:test"` reproduce a red CI job locally, and
  covers a self-hosted runner that does not.

## Adding a member

1. Create the directory with its own manifest (`package.json` / `pyproject.toml`)
   and `mise.toml`.
2. Add it to `pnpm-workspace.yaml` `packages:` or `[tool.uv.workspace] members`.
3. Run `pnpm install` / `uv sync` once to update the root lock, and commit it.
4. Add a catalog entry with `lockfile` pointing at the ROOT lock and the same
   `extraPaths` as its siblings.
5. Add it to `config_roots`, `.github/labeler.yml`, and the PR template.

`mise run check:catalog` verifies steps 4 and 5.
