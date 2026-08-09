#!/usr/bin/env bash
# Consistency check for the project catalog. Run by the root pre-commit hooks.
#
# Catches the ways the catalog drifts from reality:
#   1. a project directory that does not exist
#   2. a `lockfile` that does not exist — hashFiles() silently returns an empty
#      hash for a missing path, producing a cache key that never invalidates
#   3. an `extraPaths` entry that does not exist — the project would silently stop
#      rebuilding when its shared lockfile changes
#   4. a lockfile outside the project directory that is not also in `extraPaths` —
#      a workspace lock change would invalidate the cache key of a job that never runs
#   5. a project with no matching entry in .github/labeler.yml
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

catalog=.github/projects.json
labeler=.github/labeler.yml
status=0

while IFS=$'\t' read -r project path lockfile extra; do
  if [ ! -d "$path" ]; then
    echo "error: $catalog: '$project' points at missing directory '$path'" >&2
    status=1
  fi

  if [ -n "$lockfile" ] && [ ! -f "$lockfile" ]; then
    echo "error: $catalog: '$project' lockfile '$lockfile' does not exist (cache key would never invalidate)" >&2
    status=1
  fi

  for p in $extra; do
    if [ ! -e "$p" ]; then
      echo "error: $catalog: '$project' extraPaths entry '$p' does not exist" >&2
      status=1
    fi
  done

  # A workspace lockfile lives at the repo root, outside the project directory. It
  # is hashed into the cache key either way, but unless it is also an extraPaths
  # entry, changing it invalidates the cache of a job that change detection will
  # never schedule.
  case "$lockfile" in
    "$path"/*|"") ;;
    *)
      if ! printf '%s\n' $extra | grep -qxF "$lockfile"; then
        echo "error: $catalog: '$project' lockfile '$lockfile' is outside '$path' but missing from extraPaths (CI would not run when it changes)" >&2
        status=1
      fi
      ;;
  esac

  if ! grep -qE "^${project}:" "$labeler"; then
    echo "error: $labeler: no entry for project '$project'" >&2
    status=1
  fi

  if [ ! -f "$path/mise.toml" ]; then
    echo "error: '$path' has no mise.toml" >&2
    status=1
  fi

  if ! grep -q "\"$path\"" mise.toml; then
    echo "error: mise.toml: '$path' is not listed in [monorepo].config_roots" >&2
    status=1
  fi
done < <(jq -r '.[] | [.project, .path, (.lockfile // ""), ((.extraPaths // []) | join(" "))] | @tsv' "$catalog")

exit $status
