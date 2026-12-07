# Sources and facts core

Replaced by [Workbench v1](workbench-v1-plan.md) (Jeff, 2026-12-02). This was a phase of the [Facts expansion](README.md) for the facts model (facts, attributions, standing, conflict records) and normalized sources; the [workbench design session](workbench.md) reworked the model ([species model](species-model.md)), and the work moved into the workbench. Its earlier text is in git history. Where its pieces went:

- Sources gain a kind and an authored partial date (gallformers' `PartialDate`, ported): v1 step 1.
- Facts become claims with a source and citations; there is no standing, lead rule or conflict queue (species model, 2026-12-01): v1 steps 1 and 2.
- Boundary, for enforcing context dependencies (its step 1), moves to Architecture groundwork's rule triage.
- A "Legacy data" source for hybrid parentage arrives with Taxonomy.
