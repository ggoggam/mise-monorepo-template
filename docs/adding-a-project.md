# Adding a project

Say you are adding `notes-api`, a Python service.

This walks through a project that owns its dependencies. If it should instead join
the uv or pnpm workspace and share the lockfile at the repo root, read
[workspaces.md](workspaces.md) first — steps 1, 4, and 5 differ.

## 1. Create the directory and its mise config

```sh
mkdir notes-api
```

`notes-api/mise.toml` — pin only what this project needs; the root config already
supplies the shared tools:

```toml
[tools]
python = "3.13"
uv = "latest"

[tasks.test]
description = "Run the test suite"
run = "uv run pytest"

[tasks.lint]
run = "uv run ruff check ."

[tasks.fmt]
run = "uv run ruff format ."

[tasks."fmt:check"]
run = "uv run ruff format --check ."

[tasks.check]
depends = ["fmt:check", "lint", "test"]

[tasks."pre-commit"]
description = "Run pre-commit checks via prek"
run = "prek run --show-diff-on-failure --color=always --all-files --hook-stage=manual"
```

The task **names** are the contract. CI runs `mise run "//notes-api:pre-commit"` and
`mise run "//notes-api:test"`, and `mise run //...:check` fans out across every
project. Implement them however the language wants, but keep the names.

Note this example owns its own `uv.lock`, unlike `hello-py`, which shares the one at
the repo root. Both are supported; [workspaces.md](workspaces.md) explains when to
prefer which.

## 2. Register it as a config root

In the root `mise.toml`:

```toml
[monorepo]
config_roots = ["hello-go", "hello-py", "hello-rust", "hello-web", "notes-api"]
```

## 3. Add its pre-commit config

`notes-api/.pre-commit-config.yaml`. Have language hooks shell out to mise tasks
(`entry: mise run lint`) so the hook and CI run the identical command against the
mise-pinned toolchain.

## 4. Add it to the catalog

`.github/projects.json`:

```json
{
  "project": "notes-api",
  "path": "notes-api",
  "repo": "notes-api",
  "lockfile": "notes-api/uv.lock",
  "modes": ["pre-commit", "test", "mirror"],
  "cachePaths": {
    "pre-commit": ["~/.cache/prek", "~/.cache/uv"],
    "test": ["~/.cache/uv"]
  }
}
```

- `lockfile` must be a file that actually exists — it is hashed into the cache key.
  A missing path silently produces an empty hash and a cache that never invalidates.
- If the lockfile lives outside the project (a workspace root), it must also appear
  in `extraPaths`, or CI will never run when it changes. `check:catalog` enforces this.
- Drop `"mirror"` from `modes` if the project has no standalone upstream repo.
- Add `"runner": "macos-latest"` if it needs a specific runner.

## 5. Generate lockfiles

```sh
cd notes-api
mise install
mise lock -p linux-x64,macos-arm64   # add every platform you build on
```

Commit `notes-api/mise.lock`. CI runs `mise install --locked`, which fails on a tool
with no entry for the runner's platform.

A toolchain is more than a compiler, and the difference only shows up on a clean
runner. mise installs Rust through rustup with the **minimal** profile, so `cargo fmt`
and `cargo clippy` are missing in CI while working fine on a machine that already had
rustup. Declare the extra pieces as tool options rather than patching CI:

```toml
[tools]
rust = { version = "latest", components = ["rustfmt", "clippy"] }
```

The same rule applies elsewhere — a JDK for a Gradle build, a `node` for the
node-shebang binaries a `bun run` script hands off to. If a task needs it, some
config in that project must declare it. The workflow must stay language-agnostic.

## 6. Wire up the trimmings

- `.github/labeler.yml`: add a `notes-api` entry, then **create the label in the
  repo** — labeler does not create missing labels. The PR that adds the entry will
  not carry the new label itself: the workflow runs on `pull_request_target`, which
  reads the config from the base branch. Every PR after the merge labels correctly.
- `.github/pull_request_template.md`: add it to the Affected Projects list.
- If mirroring: create the upstream repo, then

  ```sh
  mise run remotes
  git subtree push --prefix=notes-api notes-api main
  ```

  The first push seeds upstream history; after that, `mirror-upstream.yml` handles it.

## 7. Verify

```sh
mise run check:catalog        # directory, mise.toml, lockfile, labeler, config_roots
mise run //notes-api:check
git switch -c add-notes-api && git add . && git commit -m "feat: add notes-api"
```

Open the PR and confirm CI ran `pre-commit (notes-api)` and `test (notes-api)` —
and nothing for the other projects.

## Importing an existing repo

To pull an existing repo in with its history intact:

```sh
git remote add notes-api git@github.com:you/notes-api.git
git fetch notes-api
git subtree add --prefix=notes-api notes-api main --squash
```

Drop `--squash` to keep the full upstream history in the monorepo. Then follow
steps 1–6 (the project probably needs a `mise.toml` written for it).

## Shared code between projects

Directory-based change detection is the tradeoff this template accepts for not
running Bazel: touching a shared library does not automatically rebuild its
consumers. Options, in increasing order of effort:

1. **Publish it.** Version the shared library as a real package; consumers pick it
   up through their own lockfile, and lockfile changes trigger their CI normally.
   This is the option that stays honest as the repo grows.
2. **Make consumers watch it.** List the shared directory in each consumer's
   `extraPaths` and a change to it selects them exactly as a change inside their own
   directory would. This is what the workspace members do with the root lockfile. It
   scales to a handful of consumers; past that, the list becomes the thing that goes
   stale.
3. **Reach for a real build graph.** If shared code is the norm rather than the
   exception, this template is the wrong shape. See the "Why not Bazel" section in
   the README for where the line sits.
