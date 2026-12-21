## What & why

<!-- What does this change, and why? Link the issue if there is one (Fixes #123). -->

## How it was tested

- [ ] `./scripts/test.sh` passes
- [ ] Bug fix: a regression test named for the symptom fails before the fix and passes after it
- [ ] Window, motion or focus change: `./scripts/motion-check.sh` result attached below (PASS/FAIL lines + contact sheet)
- [ ] Tried it in the app (`./build.sh run`), including the affected tabs/live activities
- [ ] Website changes: `cd website && npm run lint && npm run test:perf`

## Screenshots

<!-- UI changes: before/after. Use `--demo` for screenshots without personal data. -->

## Checklist

- [ ] No new work runs at idle (timers, polling, observers): Notchy must stay near 0% CPU
- [ ] Untrusted input (model output, files, web results, `notchy://` links, notifications) can't trigger actions without confirmation
- [ ] Secrets stay in the Keychain and aren't logged
- [ ] Website & docs: updated in this PR (`website/lib/features.ts`, clips, FAQ, docs, README, CHANGELOG) following `website/WEBSITE.md`, or "No website or docs change needed" because: <!-- reason -->
