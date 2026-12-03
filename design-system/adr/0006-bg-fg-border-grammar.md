# ADR 0006: One colour grammar, `color-{role}-{bg|fg|border}`

Status: accepted · 2026-12-04 · replaces the grammar sketched in ADR 0003 ("Later", point 1)

## Context
Foreground and background are named four ways (`text-*`, `*-fg`, `on-*`, `surface-*` / `glass-*`), and the status colours do
not say whether they are a fill or text (see `../AUDIT.md`).

## Decision
- Semantic colours are named `--color-{role}-{bg|fg|border}[-{variant}]`; the neutral roles drop the role: `--color-bg-*`,
  `--color-fg-*`, `--color-border-*`.
- Step one (done): the new names exist in `tokens/app/base.json` as 1:1 aliases of the old ones. Nothing looks different.
  Only names whose meaning maps one to one are in; opacity steps and synonyms are decided in step two.
- Step two: contrast pairs follow the names; a codemod moves the component CSS over; then the old names and unused tokens go.
- Until step two, component CSS may use either name. New code uses the new one.
