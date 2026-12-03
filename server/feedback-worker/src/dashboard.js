// The admin dashboard: one server-rendered page, no scripts (its CSP blocks them), bars drawn with plain CSS.

export function esc(v) {
  return String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
}

const fmt = (n, digits = 1) => (n === null || n === undefined ? "–" : Number(n).toFixed(digits));

function bars(rows, label, value, { unit = "", digits = 0 } = {}) {
  if (!rows.length) return `<p class="empty">Nothing yet.</p>`;
  const max = Math.max(...rows.map((r) => Number(r[value]) || 0), 1);
  return `<div class="bars">${rows
    .map((r) => {
      const v = Number(r[value]) || 0;
      return `<div class="bar"><span class="label">${esc(r[label])}</span><span class="track"><span class="fill" style="width:${((v / max) * 100).toFixed(1)}%"></span></span><span class="value">${esc(fmt(v, digits))}${unit}</span></div>`;
    })
    .join("")}</div>`;
}

function table(head, rows) {
  if (!rows.length) return `<p class="empty">Nothing yet.</p>`;
  return `<table><thead><tr>${head.map((h) => `<th>${esc(h)}</th>`).join("")}</tr></thead><tbody>${rows
    .map((r) => `<tr>${r.map((c) => `<td>${c}</td>`).join("")}</tr>`)
    .join("")}</tbody></table>`;
}

const SINCE = (days) => `day >= date('now', '-${days - 1} days')`;

export async function loadDashboard(db) {
  const q = (sql) => db.prepare(sql);
  const [members7, members30, daily, versions, macos, perf, usage, errors, reports] = await db.batch([
    q(`SELECT COUNT(DISTINCT member) AS n FROM stats WHERE ${SINCE(7)}`),
    q(`SELECT COUNT(DISTINCT member) AS n FROM stats WHERE ${SINCE(30)}`),
    q(`SELECT day, COUNT(DISTINCT member) AS n FROM stats WHERE ${SINCE(30)} GROUP BY day ORDER BY day`),
    q(`SELECT app, COUNT(DISTINCT member) AS n FROM stats WHERE ${SINCE(7)} GROUP BY app ORDER BY n DESC LIMIT 10`),
    q(`SELECT macos, COUNT(DISTINCT member) AS n FROM stats WHERE ${SINCE(7)} GROUP BY macos ORDER BY n DESC LIMIT 10`),
    q(`SELECT app, COUNT(*) AS days, AVG(cpu_idle) AS idle, AVG(cpu_avg) AS avg, MAX(cpu_max) AS max,
              AVG(mem_mb) AS mem, AVG(launch_ms) AS launch, SUM(efficiency_min) AS eff
       FROM stats WHERE ${SINCE(30)} GROUP BY app ORDER BY app DESC LIMIT 8`),
    q(`SELECT j.key AS k, SUM(j.value) AS n FROM stats, json_each(stats.usage) AS j
       WHERE ${SINCE(30)} GROUP BY j.key ORDER BY n DESC LIMIT 25`),
    q(`SELECT json_extract(j.value, '$.kind') AS kind, json_extract(j.value, '$.code') AS code,
              SUM(json_extract(j.value, '$.count')) AS n, COUNT(DISTINCT member) AS members,
              MAX(json_extract(j.value, '$.message')) AS message
       FROM stats, json_each(stats.errors) AS j WHERE ${SINCE(7)} GROUP BY kind, code ORDER BY n DESC LIMIT 20`),
    q(`SELECT id, kind, title, app, issue_number, issue_url, created FROM reports ORDER BY created DESC LIMIT 25`),
  ]);
  return {
    members7: members7.results[0]?.n ?? 0,
    members30: members30.results[0]?.n ?? 0,
    daily: daily.results,
    versions: versions.results,
    macos: macos.results,
    perf: perf.results,
    usage: usage.results,
    errors: errors.results,
    reports: reports.results,
  };
}

export function dashboardHTML(d) {
  const issueLink = (r) =>
    r.issue_url && String(r.issue_url).startsWith("https://github.com/")
      ? `<a href="${esc(r.issue_url)}">#${esc(r.issue_number)}</a>`
      : `<span class="muted">not filed</span>`;
  return `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Notchy feedback</title>
<style>
:root { color-scheme: dark; --bg:#060608; --card:rgba(255,255,255,.04); --line:rgba(255,255,255,.08); --text:#fff; --muted:rgba(255,255,255,.55); --accent:#59d9ff; --orange:#ffa84d; }
* { box-sizing: border-box; }
body { margin:0; background:var(--bg); color:var(--text); font:14px/1.45 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
main { max-width:1100px; margin:0 auto; padding:32px 16px 64px; }
h1 { font-size:24px; margin:0 0 4px; } h2 { font-size:15px; margin:0 0 12px; }
.sub, .muted, .empty { color:var(--muted); }
.grid { display:grid; grid-template-columns:repeat(auto-fit, minmax(320px, 1fr)); gap:16px; margin-top:24px; }
.card { background:var(--card); border:1px solid var(--line); border-radius:16px; padding:16px; overflow-x:auto; }
.wide { grid-column:1 / -1; }
@media (min-width: 1000px) { .span2 { grid-column:span 2; } }
.kpis { display:flex; gap:32px; } .kpi b { display:block; font-size:28px; }
.bars { display:grid; gap:6px; }
.bar { display:grid; grid-template-columns:minmax(80px, 34%) 1fr 64px; gap:8px; align-items:center; font-size:12.5px; }
.label { overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
.track { height:8px; background:var(--line); border-radius:4px; overflow:hidden; } .fill { display:block; height:100%; background:var(--accent); border-radius:4px; }
.value { text-align:right; font-variant-numeric:tabular-nums; }
table { width:100%; border-collapse:collapse; font-size:12.5px; } th, td { text-align:left; padding:6px 8px; border-bottom:1px solid var(--line); vertical-align:top; }
th { color:var(--muted); font-weight:500; } td { font-variant-numeric:tabular-nums; }
.tag { font-size:11px; padding:1px 6px; border-radius:999px; background:var(--line); } .crash, .bug { color:var(--orange); }
a { color:var(--accent); }
</style></head><body><main>
<h1>Notchy feedback</h1>
<p class="sub">Anonymous stats and reports from Developer mode members. No names, no content.</p>
<div class="grid">
  <section class="card"><h2>Members sending stats</h2><div class="kpis"><div class="kpi"><b>${esc(d.members7)}</b>last 7 days</div><div class="kpi"><b>${esc(d.members30)}</b>last 30 days</div></div></section>
  <section class="card"><h2>Notchy versions (7 days)</h2>${bars(d.versions, "app", "n")}</section>
  <section class="card"><h2>macOS versions (7 days)</h2>${bars(d.macos, "macos", "n")}</section>
  <section class="card span2"><h2>Active members per day (30 days)</h2>${bars(d.daily, "day", "n")}</section>
  <section class="card"><h2>Feature use (30 days)</h2>${bars(d.usage, "k", "n")}</section>
  <section class="card wide"><h2>Performance by version (30 days)</h2>${table(
    ["Version", "Days", "Idle CPU", "Average CPU", "Peak CPU", "Memory", "Launch", "Efficiency mode"],
    d.perf.map((r) => [esc(r.app), esc(r.days), `${fmt(r.idle, 2)}%`, `${fmt(r.avg, 2)}%`, `${fmt(r.max)}%`, `${fmt(r.mem, 0)} MB`, `${fmt(r.launch, 0)} ms`, `${fmt(r.eff, 0)} min`]),
  )}</section>
  <section class="card wide"><h2>Errors and crashes (7 days)</h2>${table(
    ["Kind", "Code", "Count", "Members", "Example"],
    d.errors.map((r) => [`<span class="tag ${esc(r.kind)}">${esc(r.kind)}</span>`, esc(r.code), esc(r.n), esc(r.members), `<span class="muted">${esc(r.message)}</span>`]),
  )}</section>
  <section class="card wide"><h2>Recent reports</h2>${table(
    ["When", "Kind", "Title", "Version", "Issue"],
    d.reports.map((r) => [esc(new Date(r.created).toISOString().slice(0, 16).replace("T", " ")), `<span class="tag ${esc(r.kind)}">${esc(r.kind)}</span>`, esc(r.title), esc(r.app), issueLink(r)]),
  )}</section>
</div></main></body></html>`;
}

export async function renderDashboard(env) {
  return dashboardHTML(await loadDashboard(env.DB));
}
