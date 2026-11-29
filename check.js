// Add a "Stet" check to the commit with a one-line result, e.g. "0 broken by this PR · 2 red flags".
// Uses the workflow token (needs checks: write). Without that permission it says so once and carries on.
const fs = require('fs');

const token = process.env.STET_TOKEN || process.env.GITHUB_TOKEN;
const api = process.env.GITHUB_API_URL || 'https://api.github.com';
const repo = process.env.GITHUB_REPOSITORY;
const failOn = process.env.STET_FAIL_ON || 'breaks';
const note = (msg) => console.log(`::notice title=Stet check::${msg}`);

function conclusion(c) {
  if (c === 'problems') return failOn === 'never' ? 'neutral' : 'failure';
  if (c === 'warnings') return failOn === 'any' ? 'failure' : 'neutral';
  return 'success';
}

(async () => {
  const [summaryFile, reportFile] = process.argv.slice(2);
  let s;
  try { s = JSON.parse(fs.readFileSync(summaryFile, 'utf8')); } catch { return; } // stet-cli older than 0.10.0
  if (!token || !repo) return;
  let event = {};
  try { event = JSON.parse(fs.readFileSync(process.env.GITHUB_EVENT_PATH, 'utf8')); } catch {}
  const sha = (event.pull_request && event.pull_request.head && event.pull_request.head.sha) || process.env.GITHUB_SHA;
  if (!sha) return;
  let summary = '';
  try { summary = fs.readFileSync(reportFile, 'utf8').replace('<!-- stet-report -->\n', ''); } catch {}
  if (summary.length > 65000) summary = summary.slice(0, 64000) + '\n\n… (truncated)';
  const icon = s.conclusion === 'problems' ? '❌' : s.conclusion === 'warnings' ? '⚠️' : '✅';
  const res = await fetch(`${api}/repos/${repo}/check-runs`, {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, accept: 'application/vnd.github+json', 'x-github-api-version': '2022-11-28', 'content-type': 'application/json', 'user-agent': 'stet-action' },
    body: JSON.stringify({
      name: 'Stet', head_sha: sha, status: 'completed', conclusion: conclusion(s.conclusion),
      details_url: process.env.GITHUB_SERVER_URL && process.env.GITHUB_RUN_ID ? `${process.env.GITHUB_SERVER_URL}/${repo}/actions/runs/${process.env.GITHUB_RUN_ID}` : undefined,
      output: { title: `${icon} ${s.title}`, summary: summary || s.title },
    }),
  });
  if (res.status === 201) return console.log(`Stet check added: ${s.title}`);
  if (res.status === 403 || res.status === 404) return note('To add the "Stet" check to the PR, give the workflow "permissions: checks: write". The comment and job result work without it.');
  note(`GitHub answered ${res.status} when adding the Stet check.`);
})().catch((e) => note(`Check not added: ${e.message}`));
