import { test } from "node:test";
import assert from "node:assert/strict";
import worker, { safeEqual } from "../src/index.js";
import { neutralize, fenceFor, issueBody, issueTitle } from "../src/github.js";
import { dashboardHTML, esc } from "../src/dashboard.js";

const member = "3f2b8c1e-9a4d-4e2f-8b1c-0d9e8f7a6b5c";
const device = { app: "1.10.0", macos: "26.1", model: "Mac15,3" };

/** A tiny stand-in for D1: rate-limit counters in memory, records other writes. */
function fakeDB() {
  const limits = new Map();
  const writes = [];
  return {
    writes,
    prepare(sql) {
      let args = [];
      const stmt = {
        bind: (...a) => ((args = a), stmt),
        async first() {
          if (sql.includes("INSERT INTO limits")) {
            const [key, reset, now] = args;
            const cur = limits.get(key);
            const next = !cur || cur.reset <= now ? { count: 1, reset } : { count: cur.count + 1, reset: cur.reset };
            limits.set(key, next);
            return { count: next.count };
          }
          if (sql.includes("SELECT count FROM limits")) {
            const cur = limits.get(args[0]);
            return cur && cur.reset > args[1] ? { count: cur.count } : null;
          }
          return null;
        },
        async run() { writes.push({ sql, args }); return {}; },
      };
      return stmt;
    },
  };
}

const env = (extra = {}) => ({ DB: fakeDB(), FEEDBACK_REPO: "owner/feedback", GITHUB_TOKEN: "t", ADMIN_PASSWORD: "open sesame please", ...extra });
const post = (path, body, headers = {}) =>
  new Request(`https://x.workers.dev${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/json", "CF-Connecting-IP": "203.0.113.9", ...headers },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });

test("stats are stored and rate limited per member", async () => {
  const e = env();
  const body = { schema: 1, member, day: new Date().toISOString().slice(0, 10), ...device, usage: { "tab.home": 3 } };
  for (let i = 0; i < 4; i++) assert.equal((await worker.fetch(post("/v1/stats", body), e)).status, 200);
  assert.equal((await worker.fetch(post("/v1/stats", body), e)).status, 429);
  const insert = e.DB.writes.find((w) => w.sql.includes("INSERT INTO stats"));
  assert.equal(insert.args[0], member);
  assert.equal(insert.args[13], JSON.stringify({ "tab.home": 3 }));
});

test("bad requests are refused before touching the database", async () => {
  const e = env();
  assert.equal((await worker.fetch(post("/v1/stats", "{nope"), e)).status, 400);
  assert.equal((await worker.fetch(post("/v1/stats", {}, { "Content-Type": "text/plain" }), e)).status, 415);
  assert.equal((await worker.fetch(post("/v1/report", { schema: 1 }), e)).status, 400);
  assert.equal((await worker.fetch(new Request("https://x.workers.dev/v1/report"), e)).status, 405);
  assert.equal((await worker.fetch(new Request("https://x.workers.dev/nope"), e)).status, 404);
  const big = post("/v1/report", "x".repeat(10), { "Content-Length": "4000000" });
  assert.equal((await worker.fetch(big, e)).status, 413);
  assert.equal(e.DB.writes.length, 0);
});

test("a report is saved even when GitHub is down", async () => {
  const e = env();
  const realFetch = globalThis.fetch;
  globalThis.fetch = async () => new Response("down", { status: 503 });
  const errors = console.error;
  console.error = () => {};
  try {
    const res = await worker.fetch(post("/v1/report", { schema: 1, member, kind: "bug", title: "Crash on open", ...device }), e);
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.equal(body.filed, false);
    assert.ok(e.DB.writes.some((w) => w.sql.includes("INSERT INTO reports")));
  } finally {
    globalThis.fetch = realFetch;
    console.error = errors;
  }
});

test("a report becomes an issue with the screenshot committed first", async () => {
  const e = env();
  const calls = [];
  const realFetch = globalThis.fetch;
  globalThis.fetch = async (url, init) => {
    calls.push({ url, init });
    return url.endsWith("/issues")
      ? Response.json({ number: 7, html_url: "https://github.com/owner/feedback/issues/7" })
      : Response.json({});
  };
  try {
    const png = Buffer.from([0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4]).toString("base64");
    const res = await worker.fetch(post("/v1/report", { schema: 1, member, kind: "idea", title: "Dark calendar", ...device, screenshot: { type: "png", base64: png } }), e);
    const body = await res.json();
    assert.equal(body.ok, true);
    assert.equal(body.filed, true);
    assert.match(body.id, /^[0-9a-f]{8}$/);
  } finally {
    globalThis.fetch = realFetch;
  }
  assert.match(calls[0].url, /\/contents\/screenshots\/\d{4}-\d{2}\/[0-9a-f]{8}\.png$/);
  assert.equal(calls[0].init.method, "PUT");
  assert.match(calls[1].url, /\/repos\/owner\/feedback\/issues$/);
  assert.equal(calls[1].init.headers.Authorization, "Bearer t");
  const issue = JSON.parse(calls[1].init.body);
  assert.equal(issue.title, "Idea: Dark calendar");
  assert.deepEqual(issue.labels, ["enhancement", "from-notchy"]);
  assert.match(issue.body, /raw\/HEAD\/screenshots\//);
  assert.ok(e.DB.writes.some((w) => w.sql.startsWith("UPDATE reports") && w.args[0] === 7));
});

test("report text can't ping people, link issues or break out of its code block", () => {
  assert.equal(neutralize("@rishidil see #12"), "@​rishidil see #​12");
  assert.equal(fenceFor("a ``` b"), "````");
  assert.equal(fenceFor("plain"), "```");
  const body = issueBody(
    { kind: "bug", member, title: "t", details: "```\n<img src=x onerror=alert(1)>\n```", log: "@here", ...device, chip: null },
    { id: "abcd1234", screenshotURL: null },
  );
  assert.ok(body.includes("````text\n```\n<img src=x onerror=alert(1)>\n```\n````"));
  assert.ok(body.includes("@​here"));
  assert.ok(!body.includes(member), "only a short member prefix is shown");
  assert.equal(issueTitle({ kind: "bug", title: "cc @someone" }), "Bug: cc @​someone");
});

test("the dashboard needs the admin password and locks out guessers", async () => {
  const e = env();
  const get = (pw) =>
    worker.fetch(new Request("https://x.workers.dev/dashboard", {
      headers: { "CF-Connecting-IP": "198.51.100.1", ...(pw ? { Authorization: `Basic ${btoa(`admin:${pw}`)}` } : {}) },
    }), e);
  assert.equal((await get()).status, 401);
  for (let i = 0; i < 10; i++) assert.equal((await get("wrong")).status, 401);
  assert.equal((await get("wrong")).status, 429);
  assert.equal((await get("open sesame please")).status, 429, "a right guess after the lockout still waits");
  const noPassword = env({ ADMIN_PASSWORD: undefined });
  assert.equal((await worker.fetch(new Request("https://x.workers.dev/dashboard", { headers: { Authorization: `Basic ${btoa("a:")}` } }), noPassword)).status, 401);
});

test("passwords compare safely", async () => {
  assert.equal(await safeEqual("abc", "abc"), true);
  assert.equal(await safeEqual("abc", "abd"), false);
  assert.equal(await safeEqual("abc", "abcd"), false);
});

test("the dashboard escapes everything it shows", () => {
  assert.equal(esc(`<b a="1">'&`), "&lt;b a=&quot;1&quot;&gt;&#39;&amp;");
  const html = dashboardHTML({
    members7: 1, members30: 2, daily: [], versions: [{ app: "<x>", n: 1 }], macos: [], perf: [], usage: [],
    errors: [{ kind: "error", code: "a", n: 1, members: 1, message: "<script>alert(1)</script>" }],
    reports: [{ id: "1", kind: "bug", title: "<img>", app: "1", issue_number: 1, issue_url: "javascript:alert(1)", created: 0 }],
  });
  assert.ok(!html.includes("<script>alert"));
  assert.ok(!html.includes("<img>"));
  assert.ok(!html.includes("javascript:"));
  assert.ok(html.includes("not filed"));
});
