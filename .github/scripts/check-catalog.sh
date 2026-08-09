#!/usr/bin/env bash
# Consistency check for the project catalog. Run by the root pre-commit hooks.
#
# Catches the three ways the catalog drifts from reality:
#   1. a project directory that does not exist
#   2. a `lockfile` that does not exist — hashFiles() silently returns an empty
#      hash for a missing path, producing a cache key that never invalidates
#   3. a project with no matching entry in .github/labeler.yml
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

catalog=.github/projects.json
labeler=.github/labeler.yml
status=0

while IFS=$'\t' read -r project path lockfile; do
  if [ ! -d "$path" ]; then
    echo "error: $catalog: '$project' points at missing directory '$path'" >&2
    status=1
  fi

  if [ -n "$lockfile" ] && [ ! -f "$lockfile" ]; then
    echo "error: $catalog: '$project' lockfile '$lockfile' does not exist (cache key would never invalidate)" >&2
    status=1
  fi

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
done < <(jq -r '.[] | [.project, .path, (.lockfile // "")] | @tsv' "$catalog")

exit $status
