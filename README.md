# Stet GitHub Action: a report on every PR for AI-written code

[![guarded by stet](https://img.shields.io/badge/guarded%20by-stet-FFF01F?labelColor=0E1116)](https://getstet.dev/add)

AI agents (Claude Code, Cursor, Codex, Copilot…) write a lot of your code now. Stet posts **one comment on every pull request** that tells the reviewer what actually matters:

- **Did this PR break something that works on main?** Stet runs your tests and type checks on the PR, re-runs anything that fails on the base branch, and labels each failure *broken by this PR* or *already failing on main*.
- **Did the AI quietly weaken the safety net?** Tests deleted, assertions removed, tests skipped or `.only`, `@ts-ignore` / `as any` / `eslint-disable` / `# type: ignore` added, lockfile, CI, migration or env changes.
- **Did it stay inside the task?** With a Stet setup (`npx stet-cli init`), files outside the agreed scope and in protected paths.

It also shows up where reviewers already look: each red flag is marked **on its exact line** in *Files changed*, and a **Stet** check in the PR's checks list gives the result in one line (*0 broken by this PR · 2 red flags*).

No AI in the check, no account, no server, no API key. It runs in your own CI and sends nothing anywhere: the only thing it writes is the PR comment, through the workflow's own token. MIT licensed, free for every repo.

```markdown
## 🛡️ Stet: ⚠️ 2 things to look at
Compared with `main @ 4f2a91c` · 7 files changed

### Tests and type checks
- ✅ Test suite passes (apps/web/)
- ✅ TypeScript compiles (apps/web/)
- ⚠️ Test suite passes (backend/): already failing on the base, not this PR

### AI red flags
- ⚠️ `apps/web/src/cart.test.ts`: 3 assertions removed (7 → 4)
- ⚠️ `backend/tests/test_orders.py`: test skipped
```

## Install in two clicks

Open **[getstet.dev/add](https://getstet.dev/add)**, type your repo, click **Add to GitHub**, then **Commit changes**. That's it: the next PR gets a Stet comment.

Or add `.github/workflows/stet.yml` yourself:

```yaml
name: Stet
on:
  pull_request:
    types: [opened, synchronize, reopened]
permissions:
  contents: read
  pull-requests: write   # to post the Stet comment
  checks: write          # to add the "Stet" check (optional)
jobs:
  stet:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with: { fetch-depth: 0 }   # Stet compares with the merge base
      - uses: stet-dev/stet-action@v2
```

Zero config: with no `.stet/` folder, Stet detects your test and type-check commands (npm/pnpm/yarn scripts, `tsc --noEmit`, pytest, venv-aware) and installs dependencies from your lockfiles. Run `npx stet-cli init` later to lock specific behaviours and set a scope per AI task; the same workflow picks it up.

## Inputs

| Input | Default | |
|---|---|---|
| `comment` | `true` | Post the report as one PR comment, updated on every push. |
| `annotate` | `true` | Mark each red flag on its exact line in *Files changed*. Needs stet-cli 0.10.0+. |
| `status-check` | `true` | Add a **Stet** check with a one-line result. Needs `checks: write` and stet-cli 0.10.0+; skipped with a note without them. Failure only when the job would fail (`fail-on`); otherwise neutral. |
| `install` | `auto` | Install dependencies from lockfiles (npm, pnpm, yarn, pip, poetry). Use `none` if an earlier step installs them. |
| `fail-on` | `breaks` | `breaks`: fail when the PR breaks a test or lock, or changes files outside the task scope. `any`: also on red flags. `never`: report only. |
| `pr-format` | `false` | Also fail when the PR description doesn't follow the `stet pr` format. |
| `base` | merge base | Commit or branch to compare against. |
| `version` | `latest` | `stet-cli` version (0.9.0+). |
| `node-version` | `20` | Node.js 18+. |
| `python-version` | `3.12` | Used when the repo has Python projects. |
| `working-directory` | `.` | Folder to run in (monorepos). |
| `github-token` | `github.token` | Token for the comment and check. Needs `pull-requests: write` (and `checks: write` for the check). |

Outputs: `result` (`pass`, `warnings`, `problems`, `format-failed`) and `report` (path to the Markdown file).

## Notes

- **PRs from forks** get a read-only token from GitHub, so Stet can't comment there; the report is in the job summary instead. Stet never uses `pull_request_target`, which would run untrusted code with write access.
- **Annotations:** GitHub shows up to 10 warnings per step on the diff; the full list is always in the comment.
- **Unusual builds:** set `install: none` and add your own install step before Stet.
- **Upgrading from v1:** v1 workflows keep working on `@v1`. On `@v2`, add `pull-requests: write` to get the comment; `warn-only: true` maps to `fail-on: never`.

## Links

- [Stet CLI](https://github.com/stet-dev/stet) · [npm](https://www.npmjs.com/package/stet-cli) · [getstet.dev](https://getstet.dev)
