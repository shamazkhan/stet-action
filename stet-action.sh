#!/usr/bin/env bash
# Stet GitHub Action v2: build the Stet report for this PR, post it as one comment, and set the job result.
# Inputs arrive as STET_* env vars (see action.yml).
set -uo pipefail
STET="${STET_BIN:-npx -y stet-cli@${STET_VERSION:-latest}}"   # STET_BIN: for testing the action locally
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
OUTPUT="${GITHUB_OUTPUT:-/dev/null}"
REPORT="${RUNNER_TEMP:-/tmp}/stet-report.md"
SUMMARY_JSON="${RUNNER_TEMP:-/tmp}/stet-summary.json"
rm -f "$SUMMARY_JSON"
export NO_COLOR=1 STET_NO_UPDATE_CHECK=1 STET_TELEMETRY=0

# 1. What to compare against: explicit input, the PR's merge base, or the previous commit on push.
BASE="${STET_BASE:-}"
if [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = "true" ]; then git fetch --quiet --unshallow --no-tags origin 2>/dev/null || true; fi
if [ -z "$BASE" ]; then
  if [ -n "${GITHUB_BASE_REF:-}" ]; then
    git fetch --quiet --no-tags origin "$GITHUB_BASE_REF" 2>/dev/null || true
    BASE="$(git merge-base HEAD "origin/$GITHUB_BASE_REF" 2>/dev/null || echo "origin/$GITHUB_BASE_REF")"
  elif [ -n "${STET_PUSH_BEFORE:-}" ] && ! [[ "$STET_PUSH_BEFORE" =~ ^0+$ ]] && git cat-file -e "$STET_PUSH_BEFORE^{commit}" 2>/dev/null; then
    BASE="$STET_PUSH_BEFORE"
  else
    BASE="HEAD~1"
  fi
fi

# 2. Install dependencies so tests and type checks can run (best effort; a failure is reported, not fatal).
install_notes=()
if [ "${STET_INSTALL:-auto}" = "auto" ]; then
  echo "::group::Install dependencies"
  while IFS= read -r dir; do
    [ -z "$dir" ] && continue
    (
      cd "$dir" || exit 0
      if [ -f package.json ]; then
        if [ -f pnpm-lock.yaml ]; then corepack enable >/dev/null 2>&1; pnpm install --frozen-lockfile || pnpm install
        elif [ -f yarn.lock ]; then corepack enable >/dev/null 2>&1; yarn install --frozen-lockfile || yarn install --immutable || yarn install
        elif [ -f package-lock.json ] || [ -f npm-shrinkwrap.json ]; then npm ci || npm install
        else npm install; fi
      fi
      if [ -f poetry.lock ]; then
        python -m pip install -q poetry && poetry config virtualenvs.in-project true && poetry install --no-interaction && (.venv/bin/python -m pytest --version >/dev/null 2>&1 || .venv/bin/pip install -q pytest)
      elif [ -f requirements.txt ] || [ -f pyproject.toml ] || [ -f Pipfile ]; then
        [ -d .venv ] || python -m venv .venv
        if [ -f requirements.txt ]; then .venv/bin/pip install -q -r requirements.txt; fi
        if [ -f requirements-dev.txt ]; then .venv/bin/pip install -q -r requirements-dev.txt; fi
        if [ ! -f requirements.txt ] && [ -f pyproject.toml ]; then .venv/bin/pip install -q -e ".[dev]" 2>/dev/null || .venv/bin/pip install -q -e . ; fi
        .venv/bin/python -m pytest --version >/dev/null 2>&1 || .venv/bin/pip install -q pytest
      fi
    ) || install_notes+=("$dir")
  done < <(find . -maxdepth 3 \( -name node_modules -o -name .git -o -name .venv -o -name venv -o -name dist -o -name build \) -prune -o \( -name package.json -o -name requirements.txt -o -name pyproject.toml -o -name Pipfile \) -print 2>/dev/null | xargs -r -n1 dirname | sort -u)
  echo "::endgroup::"
fi

# 3. The report.
args=(report --base "$BASE" --out "$REPORT" --summary-json "$SUMMARY_JSON")
[ "${STET_ANNOTATE:-true}" = "true" ] && args+=(--annotate)
[ "${STET_FAIL_ON:-breaks}" = "any" ] && args+=(--strict)
echo "::group::stet report (compared with ${BASE:0:12})"
$STET "${args[@]}"; report_rc=$?
echo "::endgroup::"
if [ ! -s "$REPORT" ]; then
  printf '<!-- stet-report -->\n## 🛡️ Stet could not build a report\n\nSee the job log. Needs stet-cli 0.9.0 or newer.\n' > "$REPORT"
  report_rc=2
fi
if [ ${#install_notes[@]} -gt 0 ]; then
  printf '\n<sub>Dependencies didn'"'"'t install cleanly in: %s. Set `install: none` and add your own install step if tests show "couldn'"'"'t run".</sub>\n' "${install_notes[*]}" >> "$REPORT"
fi

# 4. Optional: PR description format (v1 behaviour).
format_rc=0
if [ "${STET_PR_FORMAT:-false}" = "true" ] && [ -n "${GITHUB_EVENT_PATH:-}" ] && [ -n "${GITHUB_BASE_REF:-}" ]; then
  echo "::group::stet pr lint (PR description format)"
  f_out="$(node -e "const e=require(process.env.GITHUB_EVENT_PATH);process.stdout.write((e.pull_request&&e.pull_request.body)||'')" | $STET pr lint - 2>&1)"; format_rc=$?
  echo "$f_out"; echo "::endgroup::"
  if [ $format_rc -ne 0 ]; then
    { echo ""; echo "### PR description format"; echo '```'; echo "$f_out"; echo '```'; } >> "$REPORT"
    echo "::error title=Stet PR format::The PR description doesn't follow this repo's format. Regenerate it with: stet pr --what \"<why>\""
  fi
fi

# 5. Job summary, PR comment and the "Stet" check.
cat "$REPORT" >> "$SUMMARY"
echo "report=$REPORT" >> "$OUTPUT"
if [ "${STET_COMMENT:-true}" = "true" ]; then
  node "$GITHUB_ACTION_PATH/comment.js" "$REPORT" || true
fi
if [ "${STET_STATUS_CHECK:-true}" = "true" ]; then
  node "$GITHUB_ACTION_PATH/check.js" "$SUMMARY_JSON" "$REPORT" || true
fi

# 6. Result.
if [ $report_rc -eq 1 ] || [ $report_rc -eq 2 ]; then result=problems
elif [ $format_rc -ne 0 ]; then result=format-failed
elif grep -q '⚠️' "$REPORT"; then result=warnings
else result=pass; fi
echo "result=$result" >> "$OUTPUT"
[ $report_rc -eq 1 ] && echo "::error title=Stet::This PR broke something or changed files outside the task. See the Stet comment."
case "${STET_FAIL_ON:-breaks}" in
  never) exit 0 ;;
  *) if [ $report_rc -ne 0 ] || [ $format_rc -ne 0 ]; then exit 1; fi ;;
esac
exit 0
