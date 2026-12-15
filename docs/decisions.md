# Decisions

Newest first. One line each: date, decision, why. Major decisions get an ADR in `docs/adr/`.

- 2026-12-15: FR-02 stores `hilbert_key` (`long`) on L2 and L3 (not L1) and declares it as the Iceberg sort order (L3: `h3_cell, hilbert_key`). Iceberg `rewrite_data_files` sort compaction (FR-03) can only sort by columns. Chosen by Tacio.
- 2026-12-14: Each spec runs in its own project thread on its own branch; the thread is the orchestrator. Threads already map to branches and PRs.
- 2026-12-14: Added FR-15 (engine adapters) and FR-16 (W1–W5 workloads) as specs. The BRD had no FR for either, and both are high-scrutiny.
- 2026-12-14: Task runner is `just`, not make.
- 2026-12-14: Pulumi state uses the local file backend (`pulumi login --local`). Only Tacio applies, so no Pulumi Cloud account is needed.
- 2026-12-14: Infrastructure as code is Pulumi in Python, not OpenTofu. Same language as the harness, and a policy pack can enforce the $10 cost rules before any deploy.
- 2026-12-14: BRD lives at `BRD.md` in the repo root.
