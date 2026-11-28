// Post the Stet report as one comment on the pull request, or update the one Stet posted before.
// Uses the workflow token (needs pull-requests: write). On PRs from forks the token is read-only:
// the report stays in the job summary and the job is not failed for it.
const fs = require('fs');

const MARK = '<!-- stet-report -->';
const token = process.env.STET_TOKEN || process.env.GITHUB_TOKEN;
const api = process.env.GITHUB_API_URL || 'https://api.github.com';
const repo = process.env.GITHUB_REPOSITORY;
const note = (msg) => console.log(`::notice title=Stet comment::${msg}`);

async function gh(method, url, body) {
  const res = await fetch(url, {
    method,
    headers: { authorization: `Bearer ${token}`, accept: 'application/vnd.github+json', 'x-github-api-version': '2022-11-28', 'content-type': 'application/json', 'user-agent': 'stet-action' },
    body: body ? JSON.stringify(body) : undefined,
  });
  const json = res.status === 204 ? null : await res.json().catch(() => null);
  return { status: res.status, json };
}

(async () => {
  let event = {};
  try { event = JSON.parse(fs.readFileSync(process.env.GITHUB_EVENT_PATH, 'utf8')); } catch {}
  const pr = event.pull_request || (event.issue && event.issue.pull_request ? event.issue : null);
  if (!pr) return note('Not a pull request: the report is in the job summary.');
  if (!token || !repo) return note('No token: the report is in the job summary.');
  let body = fs.readFileSync(process.argv[2], 'utf8');
  if (!body.includes(MARK)) body = MARK + '\n' + body;
  if (body.length > 65000) body = body.slice(0, 64000) + '\n\n… (truncated: the full report is in the job summary)';

  // Find our earlier comment (newest first, up to 300 comments).
  let existing = null;
  for (let page = 1; page <= 3 && !existing; page++) {
    const r = await gh('GET', `${api}/repos/${repo}/issues/${pr.number}/comments?per_page=100&page=${page}`);
    if (r.status !== 200 || !Array.isArray(r.json)) break;
    existing = r.json.find((c) => typeof c.body === 'string' && c.body.includes(MARK)) || null;
    if (r.json.length < 100) break;
  }
  const r = existing
    ? await gh('PATCH', `${api}/repos/${repo}/issues/comments/${existing.id}`, { body })
    : await gh('POST', `${api}/repos/${repo}/issues/${pr.number}/comments`, { body });
  if (r.status === 200 || r.status === 201) return console.log(`Stet comment ${existing ? 'updated' : 'posted'}: ${r.json && r.json.html_url}`);
  if (r.status === 403 || r.status === 404) return note('Could not comment (a PR from a fork, or the workflow needs "permissions: pull-requests: write"). The report is in the job summary.');
  note(`GitHub answered ${r.status} when posting the comment. The report is in the job summary.`);
})().catch((e) => note(`Comment failed: ${e.message}. The report is in the job summary.`));
