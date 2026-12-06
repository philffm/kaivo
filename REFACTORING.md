# Weekly refactoring

One round a week, about two hours. Its purpose: keep the project small enough to change. No new features in this round.

## 1. Look (10 min)

```sh
git fetch && npm run refactor:scan          # read-only, no network; SINCE=7 for the last week only
npm run knip                                # unused files, exports, packages
node plugin/scripts/css-unused.mjs          # unused CSS selectors
npm run size                                # what the builds weigh
npm run libs:check && npm outdated          # needs the network
```

## 2. Choose (10 min)

Pick **at most three** items, from different rows. Everything else waits.

| Question | Where the scan answers it | Typical move |
| --- | --- | --- |
| Scope creep: did something grow that nobody asked for? | Scope | Remove or hide a feature, merge two settings, drop a permission or package |
| What is hard to change? | Modularize | Split a file that is both large and changed often, along one seam |
| What is dead? | Dead code, knip, css-unused | Delete. Git keeps it |
| What is said twice? | Dead code, review | One source, the rest generated or imported |
| Which documents lie? | Documents | Fix, merge or delete; a finished audit becomes a few open items or goes |
| What is out of date? | Out of date | Delete merged branches and worktrees, update packages, release |
| What was left half done? | Loose ends | Finish it, write it down as an issue, or remove it |
| What got heavy or risky? | Weight and hygiene | Move media out of git, check anything that looks like a secret |

Also worth a look every few weeks (not measured by the script):

- Features per platform: does the extension, iOS, Android and KOReader each need the new thing?
- Settings: is there a default that would make a setting unnecessary?
- Tests: which ones are flaky or slow, and what has no test although it broke recently?
- Errors that are swallowed (`catch (_) {}`) around anything that writes data.
- Permissions, privacy text and store listings still match what the code does.
- A fresh clone still builds following `readme.md`.

## 3. Change

- One topic per commit, `refactor:`, `chore:` or `docs:`.
- Behaviour stays the same. A bug found on the way gets its own `fix:` commit.
- Split files by moving code without editing it; edit in a second commit.
- Before deleting a document or an export, search the whole repository for its name.
- Branches: delete only those merged into `main`; unmerged ones are listed for the owner to decide.

## 4. Prove

```sh
npm run test:all && npm run tokens:check && node scripts/feed-i18n.mjs check
```

For KOReader changes also `koreader/tests/run.lua` and `koreader/tests/interop.sh`; for iOS `mobile/ios/scripts/unit-tests.sh`.
Build the extension and open the screens you touched.

## 5. Note

Add a line below: what went, what was split, what was left for next time.

| Date | Done | Next |
| --- | --- | --- |
| 2026-12-04 | First round: routine and scan script; 25 unused exports removed | Merged branches; old audits and `changelog.txt`; split `feedManager.js` |
| 2026-12-06 | Dead apps-screen CSS removed (`.tool-card`, `.discover-button`, `#appsScreen`, −85 lines). Checked and left: 24 "unused" exports are used by tests; the 3 `console.log` are log hooks; the 3 "missing" document paths are in another repository or on the Kindle | `koreader/aish.koplugin/main.lua` (2352 lines, 11 commits): move the home model out; 86 more unused CSS selectors, check dynamic class names first; scan could skip paths in other repositories |
