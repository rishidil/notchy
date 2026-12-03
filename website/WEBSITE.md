# Updating the website without bloating it

The landing page is meant to be read in under a minute by someone who has never used a terminal. It has exactly
four sections, and every new feature has to fit into them:

| Section | File | What belongs there |
| --- | --- | --- |
| Hero | `components/site/hero.tsx` | Headline, one line, Download button, the hero clip. Nothing else. |
| Features | `components/site/showcase.tsx` + `lib/features.ts` | **Every** feature, once: a clip, a headline, one or two sentences, an optional note. |
| Download | `components/site/install.tsx` + `first-launch.tsx` | The button, three short steps, the "could not verify" guide. |
| FAQ | `components/site/faq.tsx` | Questions that aren't answered anywhere above: privacy, safety, pricing, setup. |

Developer detail (architecture, network connections, building) goes in the docs (`app/docs/page.tsx`), not on
the landing page.

## Every PR: does the website or docs need a change?

Each PR that changes what Notchy does must answer this in its description and make the change **in the same PR**:

1. **Is it a new feature?** Usually it's an improvement to an existing one: update that entry's `description` (and
   its clip if the screen changed). Only add a new entry when it's something people would look for by name. The
   showcase holds about 15; if you add one, consider merging two others.
2. **Did a screen shown in a clip change?** Re-render the clips (below). Stale clips are false claims.
3. **Did a claim become untrue or a requirement change?** Fix the description, `note`, FAQ and docs. Every claim must
   be true for the shipped version.
4. **New setting, permission or setup step?** Name it exactly as the app does, with its path
   (**Settings → Permissions → Allow All**), in the feature's `note`, the FAQ if people will ask, the README and the
   docs.
5. **Nothing visible changed?** Say "No website or docs change needed" in the PR description.

## Rules that keep it lean

- **One place per idea.** A feature lives in `lib/features.ts` and nowhere else on the page: no extra section,
  card grid, tile or screenshot for it. If the FAQ says the same thing as a feature, cut one of them.
- **No new sections.** If something doesn't fit the four above, it goes in the docs or the README.
- **Clips, not screenshots.** Every feature box is the same size (20:9) with a clip of the feature being used.
  Don't add static screenshots, mockups or illustrations to the landing page.
- **No decoration.** No icon badges, glows, gradients on cards, checkmark lists or emoji. Text is a headline (at most
  8 words, benefit first), one or two plain sentences, and an optional note.
- **Theme stays the same:** background #060608, white text, muted gray, one `text-brand` phrase per heading, the
  existing accent colors and the Geist font.
- **Budgets are enforced in CI** (`scripts/check-budgets.mjs`, Lighthouse 90+, 85+ mobile performance). If a change
  breaks a budget, make the change smaller; don't raise the budget without a reason in the PR.

## Adding or changing a feature

1. **Write its story** in `clips/stories.mjs`: which app frames it uses, where the cursor goes, what it clicks, and
   where the camera zooms. Zoom only into areas that fit whole (a card row, a button group, half a panel) so text is
   never cut off. Frames come from the app's demo mode; if a screen you need isn't there, add a demo state in
   `Sources/NotchIsland/DemoData.swift` and to the `--transparent` shot list in `App.swift`.
2. **Render it:** `./website/scripts/make-clips.sh <id>` (all clips without an id). It builds the app, renders demo
   frames with sample data, then the videos (2560 px AV1 and H.264, 1280 px H.264) and posters into `public/clips/`.
   Needs Node 22.19+, FFmpeg (with libsvtav1) and cwebp. Check the result frame by frame: every click must land on
   the real control.
3. **Add or edit the entry** in `lib/features.ts`: `name` (tab label), `category`, `tagline`, `description`, optional
   `note`, `clip`, and an `alt` that says what the clip shows.
4. **Check it:** `npm run dev`, then look at it at desktop and phone widths. Run `npm run lint && npm run test:perf`.

## Removing a feature

Delete its entry in `lib/features.ts`, its story in `clips/stories.mjs` and all its files in `public/clips/`
(`<id>.*` and `<id>-hd.*`), and remove any FAQ answer or docs section that only existed for it.
