# AGENTS.md

Instructions for AI coding agents (and humans) working on Notchy live in **[CLAUDE.md](CLAUDE.md)**. Read it first.

The short version:

- **Who it's for:** everyday Mac users, not engineers. Keep every screen and word simple.
- **Priorities:** security & privacy → performance (near 0% CPU at idle) → simplicity → consistency.
- **Design:** black, calm, glanceable notch; the website keeps its dark theme and accent palette, shows the real
  product with readable screenshots, and never leaves a grid row hanging off-center.
- **Untrusted input never acts on its own:** model output, files, web results, notifications, T3 data and
  `notchy://` links can't trigger actions without the user's confirmation.
- **Before a PR:** `./scripts/test.sh`, `cd website && npm run lint && npm run test:perf`, update README / CHANGELOG
  / website docs, try it in the app (`./build.sh run`). CI and CodeRabbit review every PR.

Website-specific Next.js notes: [website/AGENTS.md](website/AGENTS.md).
