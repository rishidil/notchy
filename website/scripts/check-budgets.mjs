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
  imagesTotal: 1500 * KB, // every image together (lazy-loaded below the fold)
  htmlGzip: 60 * KB, // each page's HTML, gzipped
  videoEach: 800 * KB, // any single clip (website/clips). Only the clip on screen downloads.
  videosTotal: 7000 * KB, // every clip together (one per feature + the hero); never downloaded all at once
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
// Link-preview image: fetched by social sites, never by browsers visiting the page.
const PREVIEW_ONLY = ["icon.png"];
for (const f of images) {
  if (PREVIEW_ONLY.includes(f.replace(OUT, ""))) continue;
  const size = statSync(f).size;
  if (size > BUDGETS.imageEach) {
    console.log(`✗ ${f.replace(OUT, "")}: ${fmt(size)} (budget ${fmt(BUDGETS.imageEach)} per image)`);
    failures.push(f);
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
