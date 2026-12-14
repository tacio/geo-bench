# AGENTS.md — geo-bench Engineering & AI-Agent Playbook

This file governs all AI coding agents (Claude Code, Codex, Gemini) and human contributors working on `github.com/tacio/geo-bench`.

## 1. Mission & Non-Negotiable Principles

- **Evidence over prose:** Every benchmark number published in docs, dashboards, or README must be generated programmatically from `/results` Parquet/JSON produced by the harness. Never invent, estimate, or hand-edit benchmark metrics.
- **Local-first, zero cloud debugging:** Everything must run and pass on local Docker (MinIO + Lakekeeper) using a 10k-row micro-fixture and Paris scale before touching AWS.
- **Hard US\$10 cloud budget cap:** All cloud infrastructure is ephemeral (`us-west-2` Spot EC2s + S3, auto-destroyed after each run).

## 2. Repository Structure

```text
geo-bench/
├── AGENTS.md                 # This file
├── BRD.md                    # Approved v2.0 Business Requirements Document
├── docker-compose.yml        # Local Lakekeeper + Postgres + MinIO stack
├── Makefile                  # Canonical commands (up, ingest, bench, test, lint)
├── configs/
│   ├── scales.yaml           # Pinned Overture release ID, Paris & Metro France bboxes
│   ├── layouts.yaml          # L1 (upstream), L2 (Hilbert), L3 (H3 + Hilbert)
│   └── pricing.yaml          # EC2 Spot $/hr and S3 GET/LIST/storage rates
├── specs/
│   └── FR-XX-<slug>/
│       ├── requirements.md   # User stories + EARS acceptance criteria
│       ├── design.md         # Interfaces, SQL contracts, rejected options
│       └── tasks.md          # Ordered checklist, each linked to a test
├── docs/
│   ├── adr/                  # One ADR per major decision
│   └── methodology.md        # Hardware, CRS, run protocol, threats to validity
├── src/geobench/
│   ├── ingest/               # Overture extraction & L1–L3 Iceberg writers
│   ├── engines/              # duckdb_engine.py, sedonadb_engine.py, spark_engine.py
│   ├── workloads/            # W1–W5 SQL templates (bbox + H3 pushdown variants)
│   ├── runner/               # Resumable YAML runner, cold/warm isolation, metrics
│   ├── validator/            # Tiered correctness checks + EXPLAIN plan assertions
│   └── reporting/            # Results Parquet/JSON writer, README/matrix generator
├── infra/                    # OpenTofu (AWS us-west-2 Spot EC2 + S3 + Budgets)
├── web/                      # Static dashboard + MapLibre/deck.gl skew explorer
├── tests/                    # Unit tests + 10k-row micro-fixture integration tests
└── results/                  # Versioned Parquet + JSON manifests (harness-only)
```

## 3. Spec-Driven Workflow

1. **Before writing code**, read `/specs/FR-XX-<slug>/{requirements.md, design.md, tasks.md}`. If a spec does not exist for the task, draft it and stop for human approval before implementing.
2. **PR discipline:** Every PR title must include its spec ID (e.g., `feat(FR-04): resumable benchmark runner`). Every acceptance criterion must map to at least one automated test.
3. **High-scrutiny zones:** Changes to `src/geobench/runner/`, `src/geobench/validator/`, `src/geobench/workloads/`, and `infra/` require line-by-line human review.

## 4. Technical Contracts (Do Not Violate)

### Geographic Scope & CRS
- **Metropolitan France only:** Always clip France extracts to `bbox: [-5.5, 41.0, 10.0, 51.5]`. Never filter by ISO `FR` alone (overseas DOM-TOM break global bounds and metric projection).
- **Storage CRS:** Store all geometries in `EPSG:4326` as WKB + `bbox` struct (`xmin`, `ymin`, `xmax`, `ymax`).
- **Metric workloads (W3, W4):** Project geometries to **`EPSG:2154` (RGF93 / Lambert-93)** before computing 50 m distances (W3) or footprint areas in m² (W4). Never pass degrees into `ST_DWithin` or `ST_Buffer`.

### Engine Integration Contracts
- **DuckDB Spatial:** Attach Lakekeeper via native `iceberg` REST catalog extension. Record OOM or query timeout as structured status (`status: "oom"` or `"timeout"`), never crash the runner.
- **SedonaDB (`apache-sedona[db]`):** Never call `pyiceberg_table.scan().to_arrow()` on Paris/France tables (causes RAM blowup). Always resolve pruned files via `pyiceberg_table.scan(row_filter=...).plan_files()` against Lakekeeper, log `files_read` and `files_pruned`, and stream the surviving Parquet URIs directly into `sd.read_parquet(file_uris)`.
- **Apache Sedona on Spark:** Connect to Lakekeeper via Iceberg REST catalog (`org.apache.iceberg.rest.RESTCatalog`). Capture Spark metrics (`bytesRead`, `filesRead`, peak executor memory) from SQL listeners/metrics API.

### Layouts & Predicate Pushdown
- **L1:** Unpartitioned, upstream Overture order (do not re-sort).
- **L2:** Unpartitioned, Hilbert-sorted, compacted to ~128 MB target files.
- **L3:** Coarse H3-partitioned (`res=6` for Paris, `res=4` for Metropolitan France) + Hilbert-sorted within files, compacted to ~128 MB target files.
- **Pushdown testing:** For W1, W3, and W4 on L3, support both `mode: bbox` (identical SQL across L1–L3) and `mode: h3_pushdown` (explicit `h3_cell IN (...)` predicate derived from query geometry) and tag the mode in the results schema.

### Correctness & Plan Assertions (FR-07)
- **W1 & W2:** Exact row-count and sorted GERS ID set equality across all engines that complete.
- **W3, W4, W5:** Deterministic tie-breakers (`ORDER BY dist, id`), $\epsilon$-tolerance on floating-point area/distance (`1e-4`), and logged boundary-row diffs rather than brittle raw byte hashes.
- **Plan assertions:** Every workload run must save `EXPLAIN` output and assert expected physical operators (e.g., file pruning on L2/L3, `SPATIAL_JOIN` / `RangeJoin` / `ST_KNN` rather than silent Cartesian `BLOCKWISE_NL_JOIN` unless explicitly expected for DuckDB W5).

## 5. Hard Guardrails (Do-Not-Touch Rules)

- **NEVER** run `tofu apply`, `terraform apply`, `aws ec2 run-instances`, or any paid cloud command. A human executes all cloud runs.
- **NEVER** provision AWS NAT Gateways, EMR, EKS, RDS, AWS Glue ETL/Crawlers, or S3 Tables in `infra/`. Use plain Spot EC2s in a public subnet + a free S3 VPC Gateway Endpoint + EC2 3-hr auto-terminate (`shutdown -h +180`) + 7-day S3 lifecycle expiration.
- **NEVER** hand-edit files in `/results/` or manually type benchmark numbers into `README.md`. Use `make report` / CI regeneration.
- **NEVER** commit raw or joined W2 (Places × Divisions) datasets to git or GitHub Pages (ODbL share-alike risk). Only publish aggregate benchmark metrics, timings, and partition metadata.
- **NEVER** run full Paris or France benchmarks inside PR GitHub Actions. PR CI runs strictly on the 10k-row neighborhood micro-fixture.

## 6. Standard Commands

```bash
# Local lakehouse (MinIO + Postgres + Lakekeeper)
docker compose up -d
make bootstrap-catalog

# Development checks (must pass before any PR)
make lint          # ruff + mypy + sqlfluff
make test          # pytest unit + 10k-row micro-fixture integration

# Benchmark lifecycle
make ingest SCALE=paris
make build-layouts SCALE=paris
make bench SCALE=paris
make report        # Regenerate README metrics, recommendation matrix & web data
```
