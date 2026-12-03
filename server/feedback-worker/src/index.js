// Notchy feedback server: a Cloudflare Worker (free plan) with a D1 database.
//
//   POST /v1/stats    one day of anonymous stats from a Developer mode member (upserted per member and day)
//   POST /v1/report   a bug report or feature idea → an issue in the private feedback repo
//   GET  /dashboard   charts and recent reports, behind the admin password (HTTP Basic, any user name)
//
// Free-plan friendly: no R2 (screenshots go into the feedback repo), a few D1 rows per request, and every request
// does little CPU work (screenshots are passed through as base64, never decoded). Nothing logs request contents.
// IP addresses are never stored: rate limits use a salted hash that changes every day.

import { Invalid, LIMITS, validateReport, validateStats } from "./validate.js";
import { createIssue, uploadScreenshot } from "./github.js";
import { renderDashboard } from "./dashboard.js";

const RATE = {
  report: { perIP: 6, perMember: 10, window: 3600 }, // per hour
  stats: { perIP: 40, perMember: 4, window: 86400 }, // per day
  admin: { perIP: 10, window: 3600 }, // failed dashboard logins per hour
};

function json(status, body) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

async function sha256(s) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Constant-time string comparison (compares hashes, so lengths don't leak). */
export async function safeEqual(a, b) {
  const [x, y] = await Promise.all([sha256(`cmp:${a}`), sha256(`cmp:${b}`)]);
  let diff = 0;
  for (let i = 0; i < x.length; i++) diff |= x.charCodeAt(i) ^ y.charCodeAt(i);
  return diff === 0;
}

async function ipKey(request, env) {
  const ip = request.headers.get("CF-Connecting-IP") ?? "unknown";
  const day = new Date().toISOString().slice(0, 10);
  return (await sha256(`${env.RATE_SALT ?? "notchy"}:${day}:${ip}`)).slice(0, 32);
}

/** Counts one hit against `key`; false once it's over `max` in the current window. */
async function allow(env, key, max, windowSeconds) {
  const now = Math.floor(Date.now() / 1000);
  const row = await env.DB.prepare(
    `INSERT INTO limits (key, count, reset) VALUES (?1, 1, ?2)
     ON CONFLICT(key) DO UPDATE SET
       count = CASE WHEN reset <= ?3 THEN 1 ELSE count + 1 END,
       reset = CASE WHEN reset <= ?3 THEN ?2 ELSE reset END
     RETURNING count`,
  )
    .bind(key, now + windowSeconds, now)
    .first();
  return (row?.count ?? 1) <= max;
}

/** True if `key` already used up `max` hits in its current window (doesn't count a hit). */
async function blocked(env, key, max) {
  const row = await env.DB.prepare("SELECT count FROM limits WHERE key = ?1 AND reset > ?2")
    .bind(key, Math.floor(Date.now() / 1000))
    .first();
  return (row?.count ?? 0) >= max;
}

/** Reads a JSON body, refusing anything too big or not JSON (browsers can't send this without a preflight). */
async function readJSON(request) {
  if (!(request.headers.get("Content-Type") ?? "").startsWith("application/json")) return { error: json(415, { error: "Send JSON." }) };
  const length = Number(request.headers.get("Content-Length") ?? "0");
  if (length > LIMITS.bodyBytes) return { error: json(413, { error: "That's too big to send." }) };
  const raw = await request.text();
  if (raw.length > LIMITS.bodyBytes) return { error: json(413, { error: "That's too big to send." }) };
  try {
    return { body: JSON.parse(raw) };
  } catch {
    return { error: json(400, { error: "That wasn't valid JSON." }) };
  }
}

async function handleStats(request, env) {
  const { body, error } = await readJSON(request);
  if (error) return error;
  let s;
  try {
    s = validateStats(body);
  } catch (e) {
    if (e instanceof Invalid) return json(400, { error: e.message });
    throw e;
  }
  const ip = await ipKey(request, env);
  if (!(await allow(env, `stats:ip:${ip}`, RATE.stats.perIP, RATE.stats.window)) ||
      !(await allow(env, `stats:m:${s.member}`, RATE.stats.perMember, RATE.stats.window))) {
    return json(429, { error: "Too many uploads today. Notchy will try again tomorrow." });
  }
  await env.DB.prepare(
    `INSERT INTO stats (member, day, app, beta, macos, model, chip, cpu_avg, cpu_idle, cpu_max, mem_mb, launch_ms,
                        efficiency_min, usage, errors, received)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16)
     ON CONFLICT(member, day) DO UPDATE SET
       app = excluded.app, beta = excluded.beta, macos = excluded.macos, model = excluded.model, chip = excluded.chip,
       cpu_avg = excluded.cpu_avg, cpu_idle = excluded.cpu_idle, cpu_max = excluded.cpu_max, mem_mb = excluded.mem_mb,
       launch_ms = excluded.launch_ms, efficiency_min = excluded.efficiency_min, usage = excluded.usage,
       errors = excluded.errors, received = excluded.received`,
  )
    .bind(s.member, s.day, s.app, s.beta ? 1 : 0, s.macos, s.model, s.chip, s.perf.cpuAvg, s.perf.cpuIdle,
      s.perf.cpuMax, s.perf.memMB, s.perf.launchMs, s.perf.efficiencyMinutes, JSON.stringify(s.usage),
      JSON.stringify(s.errors), Date.now())
    .run();
  return json(200, { ok: true });
}

async function handleReport(request, env) {
  const { body, error } = await readJSON(request);
  if (error) return error;
  let r;
  try {
    r = validateReport(body);
  } catch (e) {
    if (e instanceof Invalid) return json(400, { error: e.message });
    throw e;
  }
  const ip = await ipKey(request, env);
  if (!(await allow(env, `report:ip:${ip}`, RATE.report.perIP, RATE.report.window)) ||
      !(await allow(env, `report:m:${r.member}`, RATE.report.perMember, 86400))) {
    return json(429, { error: "You've sent a lot of reports. Try again in an hour." });
  }
  const id = crypto.randomUUID().slice(0, 8);
  // Saved first, so a GitHub outage never loses a report (the dashboard lists it without an issue link).
  await env.DB.prepare(
    `INSERT INTO reports (id, member, kind, title, details, app, macos, model, chip, has_log, has_screenshot, created)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12)`,
  )
    .bind(id, r.member, r.kind, r.title, r.details, r.app, r.macos, r.model, r.chip, r.log ? 1 : 0,
      r.screenshot ? 1 : 0, Date.now())
    .run();

  let filed = false;
  try {
    const shotURL = r.screenshot ? await uploadScreenshot(env, id, r.screenshot) : null;
    const issue = await createIssue(env, r, id, shotURL);
    await env.DB.prepare("UPDATE reports SET issue_number = ?1, issue_url = ?2 WHERE id = ?3")
      .bind(issue.number, issue.url, id)
      .run();
    filed = true;
  } catch (e) {
    console.error(`report ${id}: couldn't file on GitHub (${e.message})`);
  }
  return json(200, { ok: true, id, filed });
}

async function handleDashboard(request, env) {
  const ip = await ipKey(request, env);
  const auth = request.headers.get("Authorization") ?? "";
  let password = "";
  if (auth.startsWith("Basic ")) {
    try {
      password = atob(auth.slice(6)).split(":").slice(1).join(":");
    } catch {
      password = "";
    }
  }
  // Checked before the password, so once an address is locked out even a right guess doesn't get in.
  if (password && (await blocked(env, `admin:ip:${ip}`, RATE.admin.perIP))) {
    return new Response("Too many wrong passwords. Wait an hour, then try again.", { status: 429 });
  }
  const ok = env.ADMIN_PASSWORD && password && (await safeEqual(password, env.ADMIN_PASSWORD));
  if (!ok) {
    if (password) await allow(env, `admin:ip:${ip}`, RATE.admin.perIP, RATE.admin.window);
    return new Response("Sign in with the admin password.", {
      status: 401,
      headers: { "WWW-Authenticate": 'Basic realm="Notchy feedback", charset="UTF-8"', "Cache-Control": "no-store" },
    });
  }
  return new Response(await renderDashboard(env), {
    headers: {
      "Content-Type": "text/html; charset=utf-8",
      "Cache-Control": "no-store",
      "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'",
      "X-Content-Type-Options": "nosniff",
      "Referrer-Policy": "no-referrer",
    },
  });
}

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);
    try {
      if (pathname === "/v1/stats" || pathname === "/v1/report") {
        if (request.method !== "POST") return json(405, { error: "Use POST." });
        return pathname === "/v1/stats" ? await handleStats(request, env) : await handleReport(request, env);
      }
      if (pathname === "/dashboard") {
        if (request.method !== "GET") return new Response("Use GET.", { status: 405 });
        return await handleDashboard(request, env);
      }
      if (pathname === "/") return new Response("Notchy feedback server. Nothing to see here.", { status: 200 });
      return json(404, { error: "Not found." });
    } catch (e) {
      console.error(`${pathname}: ${e.message}`);
      return json(500, { error: "Something went wrong on our side. Try again later." });
    }
  },

  // Daily (wrangler.toml → triggers.crons): drop expired rate-limit rows.
  async scheduled(_event, env) {
    await env.DB.prepare("DELETE FROM limits WHERE reset < ?1").bind(Math.floor(Date.now() / 1000)).run();
  },
};
