// Strict validation for everything Notchy sends. Anything unexpected is rejected, never stored.
// This is the contract the app follows (Settings → Developer). Keep it in sync with the app and README.md.

export const LIMITS = {
  bodyBytes: 3_000_000, // a report with a screenshot
  titleChars: 120,
  detailsChars: 5_000,
  logChars: 30_000,
  screenshotBase64Chars: 2_000_000, // ~1.5 MB image
  usageKeys: 60,
  errors: 20,
  messageChars: 200,
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const DAY = /^\d{4}-\d{2}-\d{2}$/;
const VERSION = /^\d{1,4}(\.\d{1,4}){0,3}$/;
const MACOS = /^\d{1,3}(\.\d{1,3}){0,2}$/;
const MODEL = /^[A-Za-z0-9,]{1,32}$/; // "Mac15,3"
const CHIP = /^[A-Za-z0-9 ()-]{1,40}$/; // "Apple M3 Pro"
const KEY = /^[a-z][a-zA-Z0-9.]{0,39}$/; // "tab.claude", "voice.uses"
const BASE64 = /^[A-Za-z0-9+/]+={0,2}$/;

export class Invalid extends Error {}

function fail(msg) {
  throw new Invalid(msg);
}

function object(v, name) {
  if (typeof v !== "object" || v === null || Array.isArray(v)) fail(`${name} must be an object`);
  return v;
}

function onlyKeys(obj, allowed, name) {
  for (const k of Object.keys(obj)) if (!allowed.includes(k)) fail(`${name}: unknown field ${k}`);
}

function match(v, re, name) {
  if (typeof v !== "string" || !re.test(v)) fail(`${name} is invalid`);
  return v;
}

function num(v, name, min, max) {
  if (typeof v !== "number" || !Number.isFinite(v) || v < min || v > max) fail(`${name} is out of range`);
  return v;
}

/** Removes control characters (keeps newlines and tabs) and trims. */
export function clean(s) {
  // eslint-disable-next-line no-control-regex
  return s.replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F‪-‮⁦-⁩]/g, "").trim();
}

function text(v, name, min, max) {
  if (typeof v !== "string") fail(`${name} must be text`);
  const s = clean(v);
  if (s.length < min || s.length > max) fail(`${name} must be ${min}–${max} characters`);
  return s;
}

function device(body) {
  return {
    app: match(body.app, VERSION, "app"),
    macos: match(body.macos, MACOS, "macos"),
    model: match(body.model, MODEL, "model"),
    chip: body.chip === undefined ? null : match(body.chip, CHIP, "chip"),
  };
}

/** A day of anonymous stats: performance, feature-use counts, error counts, device. No content. */
export function validateStats(input) {
  const body = object(input, "body");
  onlyKeys(body, ["schema", "member", "day", "app", "beta", "macos", "model", "chip", "perf", "usage", "errors"], "stats");
  if (body.schema !== 1) fail("schema must be 1");
  const day = match(body.day, DAY, "day");
  const t = Date.parse(`${day}T00:00:00Z`);
  if (Number.isNaN(t) || Math.abs(Date.now() - t) > 3 * 86_400_000) fail("day must be within 3 days of today");

  const perf = object(body.perf ?? {}, "perf");
  onlyKeys(perf, ["cpuAvg", "cpuIdle", "cpuMax", "memMB", "launchMs", "efficiencyMinutes"], "perf");
  const p = (k, max) => (perf[k] === undefined ? null : num(perf[k], `perf.${k}`, 0, max));

  const usage = object(body.usage ?? {}, "usage");
  const usageKeys = Object.keys(usage);
  if (usageKeys.length > LIMITS.usageKeys) fail("too many usage counters");
  const cleanUsage = {};
  for (const k of usageKeys) {
    match(k, KEY, "usage key");
    cleanUsage[k] = Math.round(num(usage[k], `usage.${k}`, 0, 100_000));
  }

  const errors = body.errors ?? [];
  if (!Array.isArray(errors) || errors.length > LIMITS.errors) fail("errors must be a short list");
  const cleanErrors = errors.map((e, i) => {
    object(e, `errors[${i}]`);
    onlyKeys(e, ["kind", "code", "count", "message"], `errors[${i}]`);
    if (e.kind !== "error" && e.kind !== "crash") fail(`errors[${i}].kind must be error or crash`);
    return {
      kind: e.kind,
      code: match(e.code, KEY, `errors[${i}].code`),
      count: Math.round(num(e.count, `errors[${i}].count`, 1, 100_000)),
      message: e.message === undefined ? null : text(e.message, `errors[${i}].message`, 0, LIMITS.messageChars),
    };
  });

  return {
    member: match(body.member, UUID, "member"),
    day,
    beta: body.beta === true,
    ...device(body),
    perf: {
      cpuAvg: p("cpuAvg", 800),
      cpuIdle: p("cpuIdle", 800),
      cpuMax: p("cpuMax", 800),
      memMB: p("memMB", 65_536),
      launchMs: p("launchMs", 600_000),
      efficiencyMinutes: p("efficiencyMinutes", 1_440),
    },
    usage: cleanUsage,
    errors: cleanErrors,
  };
}

const IMAGE_MAGIC = {
  png: [0x89, 0x50, 0x4e, 0x47],
  jpeg: [0xff, 0xd8, 0xff],
  webp: [0x52, 0x49, 0x46, 0x46], // "RIFF"
};

/** A bug report or feature idea, with an optional Notchy log and notch screenshot. */
export function validateReport(input) {
  const body = object(input, "body");
  onlyKeys(body, ["schema", "member", "kind", "title", "details", "app", "macos", "model", "chip", "log", "screenshot"], "report");
  if (body.schema !== 1) fail("schema must be 1");
  if (body.kind !== "bug" && body.kind !== "idea") fail("kind must be bug or idea");

  let screenshot = null;
  if (body.screenshot !== undefined) {
    const s = object(body.screenshot, "screenshot");
    onlyKeys(s, ["type", "base64"], "screenshot");
    if (!(s.type in IMAGE_MAGIC)) fail("screenshot.type must be png, jpeg or webp");
    if (typeof s.base64 !== "string" || s.base64.length > LIMITS.screenshotBase64Chars || !BASE64.test(s.base64)) {
      fail("screenshot must be base64, up to about 1.5 MB");
    }
    // Check the file really is that kind of image (decode only the first bytes).
    const head = atob(s.base64.slice(0, 16));
    if (!IMAGE_MAGIC[s.type].every((b, i) => head.charCodeAt(i) === b)) fail("screenshot isn't a valid image");
    screenshot = { type: s.type, base64: s.base64 };
  }

  return {
    member: match(body.member, UUID, "member"),
    kind: body.kind,
    title: text(body.title, "title", 3, LIMITS.titleChars).replace(/\s+/g, " "),
    details: body.details === undefined ? "" : text(body.details, "details", 0, LIMITS.detailsChars),
    ...device(body),
    log: body.log === undefined ? null : text(body.log, "log", 0, LIMITS.logChars),
    screenshot,
  };
}
