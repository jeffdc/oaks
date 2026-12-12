---
version: 1
slug: "lib-oaks-web-live-workbench-layouts-ex"
primary_target: "lib/oaks_web/live/workbench/layouts.ex"
related_targets: ["lib/oaks_web/live/workbench/components.ex","lib/oaks_web/live/workbench/species_live.ex","lib/oaks_web/live/workbench/shell.ex"]
---

# Workbench

Mode: Operate. Jeff's editor-only research tool (lib/oaks_web/live/workbench/), behind login, at a desk on a big screen, used daily for hours. Main screens now: species traits & claims, then the writing view; index, sources and taxa rarely. Exempt from the public component library and OaksWeb.Conformance; assets/css/app.css may not grow, so styling lives in Tailwind utilities inside the workbench's own components.

## Jeff's constraints (2026-12-11)

- Away from: inconsistencies, no colour, the newspaper/print feel. Not a generic AI/SaaS UI.
- Keep today's density (13px, tight rows); no larger text or roomier spacing.
- Square corners everywhere, no shadows, no gradients, no pills.
- Aligned with the public site (ink, paper, ochre, pencil; Archivo; Source Serif italic for scientific names), not identical; palette expansion allowed.
- Colour goes to the frame and wayfinding only; states (○ ◐ ●, checked, unchecked) stay drawn marks in ink.
- Small layout fixes allowed; the section editor stays monospace.

## Direction contract

THESIS: A species is a sheet filed in its coloured genus folder, and every source's claim is a determination slip pinned to it. It refuses the newspaper (rules, underlines, tracked caps on cream) and the grey SaaS panel with one blue accent.

OWN-WORLD: Ink top bar, current page on a 3px ochre underline. Species head is the folder cover: slate #2f4f6b field, paper text, the name on a typed paper label in a 1px ink border. Navigator on kraft #e6dcc3, work pane paper #fbfbf7, side pane #efeadb, panes split by 1px #b9a77c. Slips: paper, 1px #b9a77c border, Archivo 500 11px "det." head, 13px value, 2px apart. Ochre marks the current item (3px left bar); pencil links without underline. One square button (1px ink-3), one input (paper, 1px #b9a77c). Headings sentence-case Archivo 700 13px; no tracked caps.

STORY: Jeff opens a species, sees its folder cover and where it is filed, walks traits down the kraft navigator, reads each source's slip for the character, and writes the conclusion in the middle pane.

FIRST VIEWPORT: Ink bar; slate cover with taxon path, label, on-the-site line, external links; three panes: kraft navigator (270px, current trait on paper with an ochre bar), the conclusion pane, the slips pane.

FORM: Herbarium Folder (Impeccable's pick, 1 of 7 on the grounded list; chosen by Jeff over the roll). seed:b29581141385157c

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
