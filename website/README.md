# Notchy website

Next.js (App Router) + Tailwind CSS v4 + shadcn/ui, exported as a static site for GitHub Pages at
https://rishidil.github.io/notchy/.

```bash
npm install
npm run dev     # http://localhost:3000/notchy/
npm run build   # static export to out/
npm run test:perf   # performance tests: size budgets + Lighthouse desktop/mobile (needs Chrome)
```

- Screenshots live in `public/screenshots/` (WebP, 1560 px wide). Regenerate them from the app with
  `build/Notchy.app/Contents/MacOS/Notchy --demo --snapshots <folder>`, then convert with `cwebp -q 84`.
- Looping clips live in `public/clips/` (MP4 + WebP poster), made with HyperFrames from `clips/`. Re-render them
  with `./website/scripts/make-clips.sh` (see `clips/README.md`); `components/site/clip.tsx` plays them.
- **Performance is tested in CI** (`.github/workflows/ci.yml`): `scripts/check-budgets.mjs` caps JavaScript, CSS,
  image, video and HTML sizes, and Lighthouse CI (`lighthouserc.json` desktop, `lighthouserc.mobile.json` slow-4G phone)
  requires scores of 90+ (85+ for mobile performance) plus limits on LCP, CLS and blocking time.
- Everything is served under the `/notchy` base path (set in `next.config.ts`). Reference files in
  `public/` with `asset("/path")` from `lib/site.ts`, never a bare `/path`.
