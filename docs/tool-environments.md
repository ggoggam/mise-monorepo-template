# Separating tools by environment

A CI runner and a developer machine do not need the same tools, and pretending they
do costs both sides: the runner installs watchers and REPLs it will never use, and
the developer installs deploy CLIs to run a unit test.

mise splits this with `MISE_ENV`. Whatever that variable holds, mise also loads
`mise.<value>.toml` next to each `mise.toml` in scope.

| Layer | Loaded when | Committed | Holds |
|---|---|---|---|
| `mise.toml` | always | yes | what building and testing needs **anywhere** |
| `mise.ci.toml` | `MISE_ENV=ci` | yes | what only a runner needs; CI-only policy |
| `mise.dev.toml` | `MISE_ENV=dev` | yes | local conveniences — watchers, REPLs, seeders |
| `mise.local.toml` | always | **no** (gitignored) | one machine's personal overrides |

`.github/workflows/ci.yml` sets `MISE_ENV: ci` at the workflow level, so every job
gets the `ci` layer and can never get the `dev` one. Developers opt in:

```sh
export MISE_ENV=dev      # in your shell profile, or per-shell when you want it
```

Skipping that costs nothing — every build, test, and lint task works without the dev
layer. It only adds conveniences.

## MISE_ENV must come from the environment

Setting it inside a config does nothing:

```toml
# Neither of these works. By the time mise reads this file it has already
# decided which files to load.
[env]
MISE_ENV = "dev"

[settings]
env = ["dev"]
```

There is no way to make `dev` the default from inside the repo. An `export` in your
shell profile, a direnv `.envrc`, or nothing at all — those are the options.

## What goes where

The test: **which environments break without it?**

`mise.toml` — the compiler, the runtime, the package manager, anything a task in that
project shells out to. If `mise run test` fails without it, it belongs here.

`mise.ci.toml` — tools a runner needs and a developer gets elsewhere (a JDK a
developer already has from their IDE, a browser for e2e tests, a deploy CLI), plus
policy that should apply only to automated builds. This template uses it for the
frozen-lockfile guarantee:

```toml
# hello-py/mise.ci.toml
[env]
UV_LOCKED = "1"                  # a stale lock is a red build, not a silent update
UV_PYTHON_DOWNLOADS = "never"    # never fetch a python behind mise's back
```

Verify a policy like this by making it fail on purpose — edit a dependency without
updating the lock and run the task under `MISE_ENV=ci`. `UV_FROZEN` looks like the
right variable here and is not: it suppresses the lock update but still syncs a stale
lock, so the build stays green and the guarantee is imaginary.

Locally the same tasks stay mutable, so adding a dependency updates the lock the way
it should.

`mise.dev.toml` — a file watcher, a REPL, a fixture seeder, a local proxy. This
template ships `watchexec` and a `watch` task:

```sh
export MISE_ENV=dev
mise install
mise run watch -- hello-go     # re-runs //hello-go:test on every change
```

`mise.local.toml` — your machine's quirks: a locally built toolchain, a path only you
have. Gitignored, and note that it loads **even under `MISE_ENV=ci`**, which is
exactly why committing one is a mistake — it would follow you onto the runner.

## Layers apply per config root

Each project gets its own `mise.ci.toml`, so the CI layer is scoped the same way the
base toolchain is. A root `mise.ci.toml` would be in scope for every project's job —
the same trap as putting a project-specific tool in the root `[tools]` table.

The `dev` layer at the root is different, and safe: CI pins `MISE_ENV=ci`, so a root
`mise.dev.toml` can never reach a runner no matter how broad its scope.

## Verifying the split

```sh
mise ls --current                    # what a developer gets
MISE_ENV=ci mise ls --current        # what CI gets
MISE_ENV=dev mise ls --current       # what the dev layer adds
```

Run these from a project directory — tool scope depends on where you stand.
