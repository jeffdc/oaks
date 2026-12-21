---
name: Oak Compendium
description: A field reference for telling oaks and their hybrids apart, in one identifier's own words.
colors:
  ink: "#161616"
  ink-2: "#3d3d3a"
  ink-3: "#5c5c57"
  paper: "#fbfbf7"
  paper-2: "#f1f0e8"
  ochre: "#d9a21b"
  pencil: "#2f5fb3"
  rule: "#16161626"
  rule-strong: "#161616"
  iucn-ew: "#542344"
  iucn-cr: "#d81e05"
  iucn-en: "#fc7f3f"
  iucn-vu: "#f9e814"
  iucn-nt: "#cce226"
  iucn-lc: "#60c659"
  iucn-dd: "#d1d1c6"
  wb-cover: "#2f4f6b"
  wb-kraft: "#e6dcc3"
  wb-stock: "#efeadb"
  wb-seam: "#b9a77c"
  wb-cover-link: "#d2e0ee"
  wb-cover-quiet: "#b7c7d6"
typography:
  display:
    fontFamily: "Source Serif 4, Georgia, Times New Roman, serif"
    fontSize: "clamp(34px, 4vw, 50px)"
    fontWeight: 600
    lineHeight: 1.05
    letterSpacing: "-0.01em"
  headline:
    fontFamily: "Source Serif 4, Georgia, Times New Roman, serif"
    fontSize: "26px"
    fontWeight: 600
    lineHeight: 1.1
  title:
    fontFamily: "Source Serif 4, Georgia, Times New Roman, serif"
    fontSize: "18px"
    fontWeight: 600
    lineHeight: 1.25
  body:
    fontFamily: "Source Serif 4, Georgia, Times New Roman, serif"
    fontSize: "17px"
    fontWeight: 400
    lineHeight: 1.6
    fontFeature: "\"onum\" 1, \"pnum\" 1"
  quote:
    fontFamily: "Source Serif 4, Georgia, Times New Roman, serif"
    fontSize: "18px"
    fontWeight: 400
    lineHeight: 1.6
  frame:
    fontFamily: "Archivo, Helvetica Neue, Arial, sans-serif"
    fontSize: "15px"
    fontWeight: 700
    lineHeight: 1.45
  section-label:
    fontFamily: "Archivo, Helvetica Neue, Arial, sans-serif"
    fontSize: "15px"
    fontWeight: 800
    lineHeight: 1.2
    letterSpacing: "0.06em"
  breadcrumb:
    fontFamily: "Archivo Narrow, Archivo, Helvetica Neue, Arial, sans-serif"
    fontSize: "15px"
    fontWeight: 600
    lineHeight: 1.4
    letterSpacing: "0.01em"
  source-mark:
    fontFamily: "Archivo, Helvetica Neue, Arial, sans-serif"
    fontSize: "12.5px"
    fontWeight: 500
    lineHeight: 1.3
  figures:
    fontFamily: "Archivo, Helvetica Neue, Arial, sans-serif"
    fontSize: "15px"
    fontWeight: 400
    lineHeight: 1.5
    fontFeature: "\"lnum\" 1, \"tnum\" 1"
rounded:
  none: "0px"
spacing:
  s1: "4px"
  s2: "8px"
  s3: "12px"
  s4: "16px"
  s5: "24px"
  s6: "32px"
  s7: "48px"
  s8: "64px"
components:
  masthead:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.paper}"
    height: "60px"
  taxonomy-band:
    backgroundColor: "{colors.ochre}"
    textColor: "{colors.ink}"
    typography: "{typography.breadcrumb}"
    height: "48px"
    padding: "0 32px"
  button-compare:
    backgroundColor: "{colors.ochre}"
    textColor: "{colors.ink}"
    rounded: "{rounded.none}"
    padding: "7px 10px"
  button-compare-hover:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.ochre}"
  button-danger:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.paper}"
    rounded: "{rounded.none}"
    padding: "10px 13px"
  button-danger-hover:
    backgroundColor: "{colors.ink-2}"
    textColor: "{colors.paper}"
  dialog:
    backgroundColor: "{colors.paper}"
    textColor: "{colors.ink}"
    rounded: "{rounded.none}"
    width: "34rem"
  status-tag:
    textColor: "{colors.ink}"
    rounded: "{rounded.none}"
    padding: "4px 7px"
  source-mark:
    textColor: "{colors.pencil}"
    typography: "{typography.source-mark}"
  section-heading:
    textColor: "{colors.ink}"
    typography: "{typography.section-label}"
    padding: "0 0 8px"
  search-field:
    textColor: "{colors.paper}"
    rounded: "{rounded.none}"
    padding: "11px 14px"
---

# Design System: Oak Compendium

<!-- impeccable:design-map -->
Name: Oak Compendium
Colors: primary: ochre #d9a21b; secondary: pencil #2f5fb3; neutral: ink #161616; secondary: wb-cover #2f4f6b; neutral: ink-2 #3d3d3a; neutral: ink-3 #5c5c57; neutral: paper #fbfbf7 (+8 more in the sidecar)
Fonts: Source Serif 4 (display, headline, title, body, quote); Archivo (frame, section-label, source-mark, figures); Archivo Narrow (breadcrumb)
Type sizes: display clamp(34px, 4vw, 50px), headline 26px, title 18px, body 17px, quote 18px, frame 15px, section-label 15px, breadcrumb 15px, source-mark 12.5px, figures 15px
Spacing: s1 4px, s2 8px, s3 12px, s4 16px, s5 24px, s6 32px, s7 48px, s8 64px
Radius: none 0px
North Star: "The Twig Key, Unbound"
Rules:
- The One Field Rule. Ochre is the only saturated fill in the world.
- The Marks Not Colours Rule. Agree, differs and unreviewed are drawn marks in ink: a ticked open circle for agree, a filled square carrying a paper not-equal sign (two bars struck through) for differs, a dashed open circle for unreviewed or not recorded.
- The Verbatim Rule. Oak Compendium's own text always appears in quotation marks (curly quotes) and is always followed by a source mark.
- The Botanical Italic Rule. Scientific names are italic per botanical convention, in the serif, everywhere: titles, lists, breadcrumbs, tables, prose.
- The Two Figures Rule. Running text uses oldstyle figures; counts, measurements and table cells use lining tabular figures.
- The Centred Column Rule. A single-column page sits in one centred 960px column, and its title row and 2px rule run the column's width, not the window's.
- (+7 more)
Don't:
- Don't borrow the dichotomous key's structure: no couplets, key numbering, dotted leaders, key path or life-size callouts.
- Don't encode agree, differs or unreviewed with colour.
- Don't put statements in boxes, cards, tinted panels or shadows.
- Don't add a second saturated colour or use ochre as text on paper.
- Don't round corners.
- Don't set anything that is not Oak Compendium's verbatim wording in quotation marks or in a way that reads as its own text.
- Don't hide conflicts between sources behind tabs; mark them in place.
- Don't give a taxon the Oak Compendium doesn't cover yet a poorer stub layout; it gets the full page plus the not-covered notice.
Components (34): Buttons, Dialogs, Form Fields, Title Row, Status Tag, Source Marks, Standing Marks, Navigation, Ruled Lists, Field Marks Table, Comparison (signature), ID Tip, ID Tool Workbench, Authoring Editor, Hybrid Parents Strip, Not-Covered Notice, Top bar, Folder cover, Navigator, Det. slips, Fields, Checkbox, Disclosure, Form grid, Compare Button (+9 more in DESIGN.md)
Map: lib/oaks_web/live/workbench/
Full: .impeccable/design-full.md (read a section when you need its detail)
