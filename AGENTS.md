# AGENTS.md

Instructions for AI coding agents (and humans) working on Notchy live in **[CLAUDE.md](CLAUDE.md)**. Read it first.

The short version:

- **Who it's for:** everyday Mac users, not engineers. Keep every screen and word simple.
- **Priorities:** security & privacy → performance (near 0% CPU at idle) → simplicity → consistency.
- **Design:** black, calm, glanceable notch; the website keeps its dark theme and accent palette, and shows each
  feature once, as a clip of the real app in the features showcase.
- **Every PR checks the website and docs:** if what Notchy does changed, update `website/lib/features.ts`, the FAQ,
  the docs, README and CHANGELOG in the same PR, following [website/WEBSITE.md](website/WEBSITE.md), without
  adding new sections.
- **Untrusted input never acts on its own:** model output, files, web results, notifications, T3 data and
  `notchy://` links can't trigger actions without the user's confirmation.
- **One change per PR** (and one app version per app change). Approving and merging a PR deploys it: the website
  publishes, and a new app version (a merge that changes `Resources/Info.plist`) is built, signed, checked against
  the pinned release certificate and released automatically. If a release fails, re-run **Release app** by hand on
  `main`.
- **Before a PR:** `./scripts/test.sh`, `cd website && npm run lint && npm run test:perf`, update README / CHANGELOG
  / website docs, try it in the app (`./build.sh run`). CI and CodeRabbit review every PR.

Website-specific Next.js notes: [website/AGENTS.md](website/AGENTS.md).
