# ADR 0006: One token grammar

Status: accepted · 2026-12-04 (Phil's grammar) · replaces the grammar sketched in ADR 0003 ("Later", point 1)

## Semantic colours: `color.{element}.{role}[.{strength}][.{state}]`

In CSS: `--color-bg-accent-strong-hover`. In this order, nothing else.

| Segment | Words |
| --- | --- |
| element (required) | `fg`, `bg`, `border` |
| role (required) | `default`, `muted`, `accent`, `on-accent`, `accent-2`, `on-accent-2`, `interactive` (links only), `inverse`, `on-inverse`, `on-media`, `positive`, `warning`, `danger`, `info`, and `on-` the other coloured backgrounds |
| strength | `subtle`, `strong`, `muted`, `normal` |
| state, always last | `hover`, `active`, `focus`, `disabled`, `selected`, `visited` |

- The role says what it is for: no colour name, value or brand. Not used: `primary` / `secondary` / `tertiary` (they are
  component variants), `surface` / `background`, `text`, `error`.
- `on-X` only on coloured backgrounds; every coloured `bg.X` has its `fg.on-X`. On neutral ones: `fg.default`, `fg.muted`, `fg.accent`.
- Light / dark and brand are modes, never part of a name.
- A new word comes by proposal and approval into this list.

## Component tokens: `{component}[.{variant}].{part}.{property}[.{state}]`

Properties by their CSS role: `bg`, `color`, `border-color`, `radius`, `font-family`, `font-size`, `font-weight`, `space.*`.
A token carries only the variants its value depends on; a state only where the value changes, then for all states.

## Other categories

`space.inset.*` (padding: xs 4, sm 8, md 16, lg 24), `space.stack.*` (vertically between elements: sm 4, md 8, lg 16),
`space.inline.*` (side by side: sm 8, md 16); a component token reads only from its own group; page grid is not part of it.
`type.{attribute}.{role}`, `radius.{step}`.

## State

- Done: the colour names exist in `tokens/app/base.json` with the values of the old ones; the gate checks word list, order and
  `on-` pairs, and the new pairs for contrast. Nothing looks different.
- Left out on purpose: `surface-sheet` / `-bar` / `-field` and `glass-*` name a component, so they become component tokens
  (`sheet.bg`, `field.bg` …); opacity steps and synonyms are decided with them.
- Next: component names to the grammar, `space.*`, codemod of the CSS, then the old names go.
