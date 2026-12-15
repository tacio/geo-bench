# Spec index

One row per spec. The orchestrator picks the next spec whose dependencies are `Done`.
Statuses: `To draft` → `Draft` → `Approved` (Tacio only) → `Building` → `In review` → `Done`.
Branch: `feat/<ID>-<slug>`. Each spec runs in its own project thread.

| Spec | Title | Status | Tier | Depends on | Day | Branch | PR |
| --- | --- | --- | --- | --- | --- | --- | --- |
| FR-00 | foundation: Python project, lockfile, justfile, CI, 10k-row fixture, pinned compose, `just bootstrap-catalog`, `just spec-check` | To draft | Standard | none | 1 | | |
| FR-01 | ingest: Overture extract clipped to Paris and Metro France, release ID and GERS IDs | To draft | Standard | FR-00 | 1 | | |
| FR-02 | layouts: L1, L2, L3 from one snapshot via `layouts.yaml` | To draft | Standard | FR-01 | 1 | | |
| FR-03 | compaction: ~128 MB files, file count and size distribution export | Draft | Standard | FR-02 | 1 | `feat/FR-03-compaction` | |
| FR-15 | engines: DuckDB, SedonaDB, Sedona on Spark adapters behind one interface | To draft | High | FR-01 | 2 | | |
| FR-16 | workloads: W1–W5 templates, `bbox` and `h3_pushdown` modes, EPSG:2154 | To draft | High | FR-15 | 2 | | |
| FR-04 | runner: YAML matrix, resumable, OOM and timeout as status | To draft | High | FR-15 | 2 | | |
| FR-05 | cold-warm: isolation and seeded reps | To draft | High | FR-04 | 2 | | |
| FR-06 | metrics: p50, p95, bytes, files pruned, RSS, S3 GET and LIST | To draft | High | FR-04 | 2 | | |
| FR-07 | validator: tiered correctness and EXPLAIN plan assertions | To draft | High | FR-16 | 2 | | |
| FR-08 | results: versioned Parquet and JSON manifest | To draft | Standard | FR-06 | 3 | | |
| FR-13 | cost-model: $/query from `pricing.yaml` | To draft | Standard | FR-08 | 3 | | |
| NFR-04 | infra: Pulumi (Python) program and policy pack for NFR-03, 04, 07 | To draft | High | FR-00 | 3–5 | | |
| FR-09 | dashboard: static results dashboard under 3 s | To draft | Standard | FR-08 | 4 | | |
| FR-10 | skew-explorer: MapLibre and deck.gl H3 and file-size map | To draft | Standard | FR-03 | 4 | | |
| FR-11 | matrix: generated recommendation matrix | To draft | Standard | FR-13 | 4 | | |
| FR-12 | readme-regen: CI regenerates README numbers and charts | To draft | Standard | FR-11 | 4 | | |
| FR-14 | stretch: S2 and Geohash, v3 geometry, `MERGE INTO` | Deferred (v1.1) | — | — | — | | |
