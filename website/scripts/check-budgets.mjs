// Size budgets for the built site (out/). Fails if JavaScript, CSS or images grow past their limits.
// Runs without a browser: `npm run test:budgets` after `npm run build`.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, extname } from "node:path";
import { gzipSync } from "node:zlib";
import { fileURLToPath } from "node:url";

const OUT = fileURLToPath(new URL("../out/", import.meta.url));
const KB = 1024;
const BUDGETS = {
  jsGzipTotal: 220 * KB, // all JavaScript, gzipped (React + the Next.js runtime are ~155 KB of this)
  cssGzipTotal: 30 * KB, // all CSS, gzipped
  imageEach: 120 * KB, // any single image
  imagesTotal: 3000 * KB, // every image together (lazy; the 2560 px clip posters load only on Retina screens)
  htmlGzip: 60 * KB, // each page's HTML, gzipped
  // Clips (website/clips) come in three versions; a visitor downloads one, and only for the clip on screen.
  videoEach: 4096 * KB, // any single clip file (the 2560 px versions are the big ones)
  videosTotal: 80 * 1024 * KB, // every version of every clip together; never downloaded all at once
};

function walk(dir) {
  return readdirSync(dir).flatMap((f) => {
    const p = join(dir, f);
    return statSync(p).isDirectory() ? walk(p) : [p];
  });
}

const files = walk(OUT);
const gz = (p) => gzipSync(readFileSync(p)).length;
const sum = (xs) => xs.reduce((a, b) => a + b, 0);
const fmt = (n) => `${(n / KB).toFixed(1)} KB`;
const failures = [];
const check = (name, value, limit) => {
  const ok = value <= limit;
  console.log(`${ok ? "✓" : "✗"} ${name}: ${fmt(value)} (budget ${fmt(limit)})`);
  if (!ok) failures.push(name);
};

const js = files.filter((f) => extname(f) === ".js");
const css = files.filter((f) => extname(f) === ".css");
const images = files.filter((f) => [".webp", ".png", ".jpg", ".jpeg", ".gif", ".svg", ".avif"].includes(extname(f)));
const videos = files.filter((f) => [".mp4", ".webm"].includes(extname(f)));
const html = files.filter((f) => extname(f) === ".html");

check("JavaScript (gzipped, total)", sum(js.map(gz)), BUDGETS.jsGzipTotal);
check("CSS (gzipped, total)", sum(css.map(gz)), BUDGETS.cssGzipTotal);
check("Images (total)", sum(images.map((f) => statSync(f).size)), BUDGETS.imagesTotal);
// Link-preview images: fetched by social sites (and icon.png by the web manifest), never by the page itself.
const PREVIEW_ONLY = ["icon.png", "og.png"];
for (const f of images) {
  if (PREVIEW_ONLY.includes(f.replace(OUT, ""))) continue;
  const size = statSync(f).size;
  if (size > BUDGETS.imageEach) {
    console.log(`✗ ${f.replace(OUT, "")}: ${fmt(size)} (budget ${fmt(BUDGETS.imageEach)} per image)`);
    failures.push(f);
  }
}
// Every clip ships as a full set (scripts/make-clips.sh); the browser picks one file, so a missing one breaks it.
const clipDir = join(OUT, "clips");
const clipFiles = new Set(files.filter((f) => f.startsWith(clipDir)).map((f) => f.slice(clipDir.length + 1)));
// A clip is any id with at least one of its files, so a set missing any file (even the base .mp4) is caught.
const clipIds = new Set([...clipFiles].map((f) => f.replace(/(-hd)?(\.av1)?\.(mp4|webp)$/, "")));
for (const id of clipIds) {
  const set = [`${id}.mp4`, `${id}-hd.av1.mp4`, `${id}-hd.mp4`, `${id}.webp`, `${id}-hd.webp`];
  const missing = set.filter((x) => !clipFiles.has(x));
  if (missing.length) {
    console.log(`✗ clip ${id} is missing ${missing.join(", ")} (re-run scripts/make-clips.sh ${id})`);
    failures.push(`clip ${id}`);
  }
}
check("Videos (total)", sum(videos.map((f) => statSync(f).size)), BUDGETS.videosTotal);
for (const f of videos) check(`Video ${f.replace(OUT, "")}`, statSync(f).size, BUDGETS.videoEach);
for (const f of html) check(`HTML ${f.replace(OUT, "")} (gzipped)`, gz(f), BUDGETS.htmlGzip);

if (failures.length) {
  console.error(`\n${failures.length} budget(s) exceeded.`);
  process.exit(1);
}
console.log("\nAll size budgets met.");
