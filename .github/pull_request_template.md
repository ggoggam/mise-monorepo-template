## Summary

<!-- What changed, and why? Keep this reviewer-focused. -->

-

## Affected Projects

<!-- Check every project touched by this PR. Keep the list in sync with .github/projects.json. -->

- [ ] `hello-go/`
- [ ] `hello-py/` (uv workspace member)
- [ ] `hello-rust/`
- [ ] `hello-web/` (pnpm workspace member)
- [ ] Workspace roots (`uv.lock`, `pnpm-lock.yaml`, and their manifests)
- [ ] Repository tooling or GitHub Actions
- [ ] Documentation only

## Validation

<!-- List the commands you ran and the result. If you skipped validation, explain why. -->

- [ ] Tests pass
- [ ] Lint/format pass
- [ ] Manual check completed
- [ ] Not applicable

```sh
mise run //...:check
```

## Risk

<!-- Call out behavior changes, migrations, compatibility concerns, or anything reviewers should inspect closely. -->

- Risk level: Low / Medium / High
- Notes:

## Release / Mirror Notes

<!-- Does this need an upstream mirror push, a release, or a deployment follow-up? -->

- [ ] No follow-up needed
- [ ] Needs subtree mirror/push
- [ ] Needs deployment
- [ ] Needs release notes
