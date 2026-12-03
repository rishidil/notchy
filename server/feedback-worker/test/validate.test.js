import { test } from "node:test";
import assert from "node:assert/strict";
import { validateReport, validateStats, clean, Invalid } from "../src/validate.js";

const member = "3f2b8c1e-9a4d-4e2f-8b1c-0d9e8f7a6b5c";
const today = new Date().toISOString().slice(0, 10);
const device = { app: "1.10.0", macos: "26.1", model: "Mac15,3", chip: "Apple M3 Pro" };
const png = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3, 4]).toString("base64");

const stats = (extra = {}) => ({
  schema: 1, member, day: today, ...device, beta: false,
  perf: { cpuAvg: 0.4, cpuIdle: 0.1, cpuMax: 12, memMB: 90, launchMs: 400, efficiencyMinutes: 0 },
  usage: { "tab.claude": 4, "voice.uses": 2 },
  errors: [{ kind: "error", code: "t3.connect", count: 3, message: "Connection refused" }],
  ...extra,
});
const report = (extra = {}) => ({ schema: 1, member, kind: "bug", title: "Timer froze", details: "It stopped at 3:00", ...device, ...extra });

test("valid stats pass and are normalized", () => {
  const s = validateStats(stats({ usage: { "tab.claude": 4.6 } }));
  assert.equal(s.member, member);
  assert.equal(s.usage["tab.claude"], 5);
  assert.equal(s.perf.cpuIdle, 0.1);
  assert.equal(s.errors[0].code, "t3.connect");
});

test("stats reject anything unexpected", () => {
  const bad = [
    stats({ schema: 2 }),
    stats({ member: "not-a-uuid" }),
    stats({ day: "2020-01-01" }),
    stats({ extra: "x" }),
    stats({ app: "1.10.0; DROP TABLE" }),
    stats({ model: "<script>" }),
    stats({ perf: { cpuAvg: -1 } }),
    stats({ perf: { cpuAvg: Number.NaN } }),
    stats({ perf: { gpu: 1 } }),
    stats({ usage: { "Bad Key": 1 } }),
    stats({ usage: { "tab.claude": "4" } }),
    stats({ usage: Object.fromEntries(Array.from({ length: 61 }, (_, i) => [`k${i}`, 1])) }),
    stats({ errors: [{ kind: "panic", code: "x", count: 1 }] }),
    stats({ errors: [{ kind: "error", code: "x", count: 1, stack: "..." }] }),
    stats({ errors: Array.from({ length: 21 }, () => ({ kind: "error", code: "x", count: 1 })) }),
    null, [], "x",
  ];
  for (const b of bad) assert.throws(() => validateStats(b), Invalid, JSON.stringify(b)?.slice(0, 80));
});

test("valid reports pass, with log and screenshot", () => {
  const r = validateReport(report({ log: "line 1\nline 2", screenshot: { type: "png", base64: png } }));
  assert.equal(r.kind, "bug");
  assert.equal(r.screenshot.type, "png");
  assert.equal(r.log, "line 1\nline 2");
  assert.equal(validateReport(report({ kind: "idea", details: undefined })).details, "");
});

test("reports reject bad fields and fake images", () => {
  const bad = [
    report({ kind: "spam" }),
    report({ title: "hi" }),
    report({ title: "x".repeat(121) }),
    report({ details: "x".repeat(5001) }),
    report({ log: "x".repeat(30_001) }),
    report({ screenshot: { type: "gif", base64: png } }),
    report({ screenshot: { type: "png", base64: Buffer.from("GIF89a-not-png").toString("base64") } }),
    report({ screenshot: { type: "png", base64: "not base64!" } }),
    report({ screenshot: { type: "png", base64: png, name: "x" } }),
    report({ email: "a@b.c" }),
  ];
  for (const b of bad) assert.throws(() => validateReport(b), Invalid);
});

test("titles are one line and control characters are removed", () => {
  assert.equal(validateReport(report({ title: "Timer\n\nfroze\u0007 ‮again" })).title, "Timer froze again");
  assert.equal(clean(" a\tb\nc\u0000 "), "a\tb\nc");
});
