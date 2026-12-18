# Decisions

Jeff's decisions that shape the system, each one a newcomer might plausibly undo without knowing why. An entry says what was decided, why, and what it rules out. A decision that no longer holds is deleted; git keeps it.

## Platform

**One Phoenix LiveView monolith on SQLite, on one Fly machine, replicated by Litestream** (2026-02-08). The data is small, and it is the stack gallformers uses. Rules out Postgres, a second machine, and a separate front end.

**Migrations are the only schema definition, and production migrates at boot** (2026-11-02). `structure.sql` and the migrations had disagreed, and Fly's release command runs on a volume snapshot that doesn't persist. Rules out a schema file and Fly's release command.

**A Nix flake pins the toolchain for dev and CI; the production image is built by Docker on Fly's builder, checked against the flake** (2026-11-02, 2026-11-26). A system Elixir formatted differently from CI; building the image with Nix would mean leaving Fly's builder for little gain.

**AWS is described in OpenTofu; Fly stays in `fly.toml` and Fly secrets** (2026-11-24). AWS had been set up by hand and undocumented; a Fly provider adds little.

**Photos are in a private S3 bucket served by CloudFront, behind a storage adapter** (2026-11-24). Durable storage and fast delivery on the site's own domain, while dev and tests run without AWS.

**Durable background work runs on Oban, in the app's SQLite database** (2026-11-24). Imports and cleanups must survive restarts and retry without doing work twice. Rules out plain Tasks for work that must finish.

**Code shared with gallformers lives in heartwood; domain modules are copied, not shared** (2026-11-25, 2026-11-26). Copies of the photo viewer and the guardrails drifted; domain code differs between the apps.

## Data and access

**Every bulk data change goes through the private API's import endpoint, dry run first; no audit log and no undo** (2026-11-21). Changes had been made with hand-run SQL; the need was only that nothing bypass the app. Rules out SQL against production, and building auditing until a need appears.

**Editors log in with a password and TOTP; agents use scoped, expiring tokens; reads stay public** (2026-11-21). A shared key in the browser couldn't tell people from agents. Rules out sign-up.

**Rows link by foreign key; JSON in a TEXT column holds only an opaque value of its own row** (2026-11-26, 2026-11-28). Links by name broke on every rename, and JSON lists were searched with LIKE and never validated. Rules out name links and JSON lists of related things.

**Rendered Markdown is sanitized, and every page sends a strict Content Security Policy** (2026-11-02). Stored content could run script.

**The public API (`/api/v1`) is off the air while the facts model changes; the private API stays** (2026-11-27). Nothing has to hold its JSON still meanwhile; it returns, reshaped, when the model settles.

## The model

**Everything is a claim with a source. Research and Jeff's conclusions are two layers, and nothing resolves sources against each other** (2026-12-01). Contradiction is the nature of oaks and their literature. Oak Compendium holds Jeff's conclusions; Field Research holds his evidence, an ordinary source his conclusions can cite. Rules out merging the two, and any "current value" or standing between sources.

**A species shows one source at a time, its preferred one; switching a species to Oak Compendium is how Jeff's entry goes live** (2026-12-02). Rules out mixing sources on one page.

**iNaturalist is the taxonomic backbone** (2026-11-29). Jeff picks the title common name and creates the taxa iNat lacks. Merging taxa is out of the app until the Taxonomy work brings synonymy back (2026-11-27).

**Higher taxa are mostly text: no inherited traits and no comparisons between groups** (2026-12-02).

**Sections have fixed kinds, defined in code and mapped to trait categories; one section per kind, no tags** (2026-12-10). It puts the right traits at hand while writing, and gives the site and the book one stable way to choose sections. A new kind is a code change and a deploy.

**Agents run outside the app, with any provider; the app makes no LLM calls** (2026-12-09).

## UI

**The design system and component library are the only UI layer for public pages; the workbench is exempt and has its own look** (2026-11-23, 2026-12-02, 2026-12-11). Pages built separately each solved shared problems their own way. The workbench is Jeff's own tool: function first, in a look of its own, set in one module (`OaksWeb.Workbench.Style`): the site's ink, paper, ochre, pencil and Archivo with a herbarium folder's materials added (a slate cover for the species, a kraft navigator, each source's claim a slip), square corners, today's density, and colour for the frame and where you are only (2026-12-11, chosen over the plain look for being inconsistent, colourless and newspaper-like).

**The workbench's palette opens over the public pages for a logged-in editor** (2026-12-18). Jeff looks something up or adds an observation from whatever page he is on. It is the one place the workbench's UI, and its material, appear outside `/workbench`: only for a logged-in editor, never in a page as served, and every choice leaves for the workbench. Rules out any other workbench component or material on a public page.
