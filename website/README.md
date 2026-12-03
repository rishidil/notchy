# Notchy website

Next.js (App Router) + Tailwind CSS v4 + shadcn/ui, exported as a static site for GitHub Pages at
https://rishidil.github.io/notchy/.

```bash
npm install
npm run dev     # http://localhost:3000/notchy/
npm run build   # static export to out/
npm run test:perf   # performance tests: size budgets + Lighthouse desktop/mobile (needs Chrome)
```

- **Read [WEBSITE.md](WEBSITE.md) before changing the site.** The landing page is four sections (hero, features,
  download, FAQ); every feature is one entry in `lib/features.ts` with a clip in `public/clips/`.
- Clips are made with HyperFrames from the app's demo mode: stories in `clips/stories.mjs`, rendered by
  `./website/scripts/make-clips.sh` (see `clips/README.md`), played by `components/site/clip.tsx`.
- **Performance is tested in CI** (`.github/workflows/ci.yml`): `scripts/check-budgets.mjs` caps JavaScript, CSS,
  image, video and HTML sizes, and Lighthouse CI (`lighthouserc.json` desktop, `lighthouserc.mobile.json` slow-4G phone)
  requires scores of 90+ (85+ for mobile performance) plus limits on LCP, CLS and blocking time.
- Everything is served under the `/notchy` base path (set in `next.config.ts`). Reference files in
  `public/` with `asset("/path")` from `lib/site.ts`, never a bare `/path`.
