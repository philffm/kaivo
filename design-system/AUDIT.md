# Design system audit, 4 December 2026

Scope: the extension's tokens (`design-system/tokens`, `plugin/src/*.css`), with a short look at iOS and Android.
Delete this file once its list is worked off.

## Verdict

The architecture is sound and above what a project of this size usually has: three tiers, one source in DTCG, generated
regions, a gate in CI (1043 tokens, 5 brands, 2280 contrast pairs at WCAG AA, 13 known debts), no colour literals and no
primitives in component CSS. The weak spots are the **vocabulary** (no single bg / fg / accent grammar), **non-colour
values**, and **what the contrast gate cannot see**.

| Area | State |
| --- | --- |
| Tiers (primitive 407, app semantic 184, app component 79) | good: direction of references is enforced |
| Component tokens are aliases, themes only in semantic | good: 3 marked exceptions |
| Colour literals in component CSS | none |
| Naming: bg / fg / accent language | inconsistent |
| Spacing, weight, layering, radius | mostly literals |
| Contrast coverage | solid for declared pairs, blind to overlays |
| Native apps | iOS reads the tokens (a few raw colours left), Android and KOReader do not |

## Findings, most important first

1. **See-through surfaces over content are not checked.** The gate composites a translucent background over `bg-page`,
   never over text. That is how the reader's "Dismiss" became unreadable (`--glass-card` in a floating menu). Fixed there.
   Rule to add: anything floating over content uses an opaque `surface-*` token; lint `glass-*` out of popovers, menus,
   toasts and in-page controls.
2. **Few pair declarations.** The pairs in `config.json` are hand-written; a new component is only checked when someone
   adds it. Derive pairs from the grammar below (`x-bg` with `x-fg`), so naming alone puts a pair under test.
3. **Four ways to say foreground and background.** `--text-primary`, `--annotation-ai-fg`, `--on-accent`, `--mark-text`;
   `--bg-page`, `--surface-sheet`, `--glass-card`, `--tone-new-bg`. `--danger`, `--danger-text`, `--danger-light`,
   `--danger-strong` do not say which is a fill and which is text.
4. **Accent has 14 semantic tokens**, six of them opacity steps (`accent-a05` … `a30`) that describe a value, not a role.
5. **Synonyms**: groups with identical light and dark values, e.g. `surface-selected` / `surface-control` / `control-knob`,
   `control-grip` / `control-off`, `glass-card` / `glass-border` / `outline-soft`. Some are intentional roles; check each.
6. **Unused**: `--danger-light`, `--surface-selected`, `--saved-note-note-bar`, `--duration-reveal`, `--spacing-s-0`, `--spacing-s-05`.
7. **Non-colour literals** in component CSS (literal / through a token):
   spacing `padding` 432 / 35 and `gap` 477 / 42 · `font-weight` 319 / 0 · `font-size` 83 / 643 ·
   `border-radius` 134 / 287 (45 different values, `999px` next to `--radius-full`) · `z-index` 49 / 30 (35 different values).
8. **Override pressure**: 53 `!important`, 87 inline `color-mix`, 57 `backdrop-filter`; `styles.css` has about 6600 lines.
9. **Two vocabularies** for extension and website (ADR 0003, still open).

**Also found:** `.button-primary` is a gradient from `--accent` to `--accent-light`; in the dark theme the light end carries its
text at only 3.4:1 (light theme 4.7:1). The gate does not look at gradients. The reader's menu uses the flat accent now; the
other primary buttons still need a decision (darker second stop, or no gradient).

## Grammar (accepted, ADR 0006): category, role, property, state

`--color-{role}-{bg|fg|border}[-{variant}][-{state}]`

| Today | Proposed |
| --- | --- |
| `bg-page` | `color-bg-page` |
| `surface-sheet`, `surface-bar`, `surface-field` | `color-bg-sheet`, `color-bg-bar`, `color-bg-field` |
| `glass-card`, `glass-input` | `color-bg-glass-card`, `color-bg-glass-field` (never floating) |
| `text-primary`, `text-secondary`, `text-muted` | `color-fg-default`, `color-fg-secondary`, `color-fg-muted` |
| `text-link`, `text-inverse` | `color-fg-link`, `color-fg-inverse` |
| `accent`, `on-accent` | `color-accent-bg`, `color-accent-fg` (text on it) |
| accent used as text colour | `color-fg-accent` |
| `accent-soft`, `accent-subtle`, `accent-aNN` | `color-accent-bg-subtle`, `-bg-soft`, `-bg-hover` |
| `outline`, `outline-soft`, `outline-strong` | `color-border-default`, `-subtle`, `-strong` |
| `danger`, `danger-text` | `color-danger-bg`, `color-danger-fg` |
| `ok`, `warn`, `caution-*` | `color-success-*`, `color-warning-*` |
| `annotation-ai-{bg,fg,bar}`, `tone-*-{bg,fg}` | already in the grammar: add the `color-` prefix |

Usages in CSS and JS today: text 607, surfaces and backgrounds 299, accent 484, outline 224, status 125. A codemod does the
renaming; the old names stay as generated aliases for one release.

## Order of work

1. Overlay rule and lint (finding 1). Small.
2. New names as aliases, contrast pairs derived from them. Medium, no visible change.
3. Codemod of the component CSS, then drop aliases, synonyms and unused tokens. Medium.
4. Tokens for weight, layer and spacing; radius literals to the scale. One kind per week (`REFACTORING.md`).
5. Android and KOReader read the generated files; one vocabulary with the website.
