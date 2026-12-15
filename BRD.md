# geo-bench — Business Requirements Document (v2.1)

Dec 14, 2026 · @Tácio Filipe Vasconcelos de Medeiros · Repo: `github.com/tacio/geo-bench` · Status: Approved for Phase 0

## Executive summary

**geo-bench** is an open-source spatial lakehouse benchmark built to answer a practical architecture question with reproducible numbers and real cloud cost: *how should skewed, real-world vector data be laid out in Apache Iceberg, which query engine should read it, and what does each choice cost?*

Unlike synthetic benchmarks such as Apache Sedona's SpatialBench (which runs TPC-H-derived synthetic data on raw Parquet), **geo-bench** benchmarks **3 engines × 3 Iceberg storage layouts × 5 real-world spatial workloads** on **Overture Maps** data (Paris and Metropolitan France) under a strict **US\$10 cloud budget**. Results ship as a static interactive dashboard, a partition skew map explorer, and a data-generated recommendation matrix hosted on GitHub Pages.

**What it proves to an employer**

- Designs open lakehouse storage layouts (Iceberg, Lakekeeper REST catalog, Hilbert sorting, H3 partitioning) and quantifies pruning and predicate-pushdown gains
- Backs engine and storage decisions with evidence: p50/p95 latency, bytes scanned, files pruned, S3 API requests, and cost per query
- Navigates the 2026 geospatial stack from first principles: GeoParquet, Apache Iceberg, DuckDB Spatial, SedonaDB, and Apache Sedona on Spark
- Delivers fast, disciplined, auditable AI-assisted engineering via spec-driven development, acceptance tests, and strict human review gates

**Target effort:** 7-day focused sprint (Dec 14–20, 2026) with heavy AI coding-agent execution under human review, capped at **US\$10** total cloud spend.

## Problem statement and business context

Teams migrating geospatial workloads from PostGIS or proprietary cloud warehouses to open Iceberg lakehouses face coupled decisions with little neutral evidence on real-world skewed data and cloud cost:

- **Layout & pruning:** Upstream GeoParquet ordering vs. unpartitioned Hilbert-sorted files (pure `bbox` min/max pruning) vs. H3-partitioned + Hilbert-sorted tables (partition pruning + layout-aware cell-ID predicate pushdown). Real map data is heavily skewed—dense Île-de-France sits next to France's sparse interior (*Diagonale du Vide*) and coastline voids.
- **Engine crossover:** Single-node embedded engines (**DuckDB Spatial** in C++, **SedonaDB** in Rust/Arrow/DataFusion) vs. distributed compute (**Apache Sedona on Spark**), including exact memory/OOM ceilings and cost-per-query crossover points.
- **Catalog & portability:** Running one open Iceberg REST catalog (**Lakekeeper**) identically across local Docker/MinIO and ephemeral AWS S3 Spot infrastructure.

**Portfolio positioning.** Balanced for Senior/Staff Data Platform, AI Data Foundations, and Geospatial Data Engineering roles: recruiters see a clear headline finding and visual in under 60 seconds; hiring managers see cost-normalized trade-offs; staff engineers see query plans, CRS rigor, and reproducible IaC.

## Goals, non-goals and success metrics

**Goals**

1. Produce a one-command reproducible benchmark on real, skewed Overture Maps data at city (Paris) and country (Metropolitan France) scale.
2. Quantify the real efficiency gains of storage layout, `bbox` pruning, and layout-aware H3 predicate pushdown across three modern engines.
3. Ship recruiter-ready interactive visuals and an auto-generated recommendation matrix backed strictly by harness output.
4. Demonstrate a transparent, auditable spec-driven AI-agent workflow.

**Non-goals (v1)**

- Full planet-scale ETL across multiple layouts (out of budget under the US\$10 cap; optional planet-scale *direct S3 read probe* only if time and budget remain)
- Iceberg v3 native `geometry`/`geography` encoding (deferred to v1.1 due to uneven open-source engine pruning support)
- S2 and Geohash layouts, `MERGE INTO` incremental benchmarks (deferred to v1.1)
- PostGIS in the main Iceberg matrix (cannot query Iceberg natively without an operational storage/FDW mismatch)
- Commercial warehouses (BigQuery, Snowflake, Databricks), raster/point-cloud data, routing, or tile serving

**Success metrics**

| Metric | Target |
| --- | --- |
| Benchmark coverage | 3 engines × 3 layouts × 5 workloads at Paris (local) and Metropolitan France (AWS) scales |
| Reproducibility | Fresh clone to Paris results in under 30 min via `just bench paris` |
| Result correctness | Tiered validation passes across all engines (exact ID sets for W1/W2; $\epsilon$-tolerance for W3–W5) + `EXPLAIN` plan assertions |
| Cloud spend | Hard cap **<= US\$10.00** total (alerts at \$3, \$6, \$8; auto-terminating Spot EC2s) |
| Recruiter clarity | 3 of 3 non-engineer reviewers state the key finding after 60 s on the README |
| Dashboard performance | Interactive results page loads in under 3 s on a laptop |
| Engineering quality | CI green on `main` (micro-fixture); every merged PR cites a spec ID |

## Scope

**Data** — [Overture Maps](https://www.google.com/search?q=https%3A%2F%2Fdocs.overturemaps.org%2F) GeoParquet from `s3://overturemaps-us-west-2`, pinned to a single monthly release ID per benchmark run.

| Theme | Role in benchmark |
| --- | --- |
| Buildings | Largest table; drives scan, distance join, and aggregation cost |
| Places | Points of interest; point-in-polygon and KNN tests |
| Transportation (segments) | Line geometries; 50 m distance join against buildings |
| Divisions | Admin polygons; point-in-polygon containment joins |

**Scales & geographic clipping**

- **City (Local, \$0):** **Paris / Île-de-France** (`bbox` pinned in config) — runs on local Docker + MinIO.
- **Country (AWS `us-west-2` Spot, ~\$5–\$6):** **Metropolitan France** explicitly clipped to `bbox: [-5.5, 41.0, 10.0, 51.5]` (excluding overseas DOM-TOM so `EPSG:2154` projection stays distortion-free and skew reflects Île-de-France vs. rural France).
- **Optional Planet Read Probe (AWS `us-west-2` Spot, ~\$1–\$2):** Direct read-only W1 + W4 against Overture's public `s3://overturemaps-us-west-2` Buildings bucket (zero ETL/storage cost) + documented planet-scale cost extrapolation.

**Engines**

1. **DuckDB Spatial** (single-node C++, native `iceberg` REST catalog + `spatial` extensions)
2. **SedonaDB** (single-node Rust/Arrow/DataFusion, `apache-sedona[db]`, reading Iceberg via PyIceberg `plan_files()` against Lakekeeper -> streaming `sd.read_parquet(...)` to preserve disk-spilling and capture exact `files_read`/`files_pruned`)
3. **Apache Sedona on Spark** (distributed JVM, native Iceberg REST catalog connector)

**Storage layouts (v1)** — Apache Iceberg tables managed by **Lakekeeper**, storing geometry as **WKB + `bbox` struct (`EPSG:4326`)**:

- **L1 (Baseline):** Unpartitioned, upstream Overture order
- **L2 (Pure `bbox` pruning):** Unpartitioned, Hilbert-sorted, compacted to ~128 MB target files
- **L3 (Partitioning + predicate pushdown):** Coarse H3-partitioned (res 6 for Paris, res 4 for Metropolitan France) + Hilbert-sorted within files, compacted to ~128 MB target files

**Workloads & CRS rules**

| ID | Workload | Definition & Pushdown Mode |
| --- | --- | --- |
| W1 | Viewport filter | All buildings inside seeded viewport bboxes; tested with `bbox` pushdown (L1–L3) and H3 cell-ID pushdown (L3) |
| W2 | Point-in-polygon join | Places assigned to admin divisions (`ST_Covers` / `ST_Intersects`, exact ID set parity) |
| W3 | Distance join | Buildings within **50 m** of a road segment, projected to **`EPSG:2154` (RGF93 / Lambert-93)** for metric accuracy |
| W4 | Aggregation | Building count and footprint area (`EPSG:2154` m²) per H3 cell |
| W5 | K-nearest neighbors | 5 nearest places for 10,000 seeded points with deterministic tie-breaker (`ORDER BY dist, id`); DuckDB workaround/OOM recorded as an explicit benchmark outcome |

## Functional requirements

| ID | Area | Requirement | Priority |
| --- | --- | --- | --- |
| FR-01 | Ingest | Extract pinned Overture release clipped to Paris or Metropolitan France bbox into Lakekeeper Iceberg tables, recording release ID and GERS IDs | Must |
| FR-02 | Layout | Build L1–L3 (WKB + `bbox` struct) from the same source snapshot via YAML config | Must |
| FR-03 | Layout | Compact L2/L3 to ~128 MB target files and export file count & size distribution per layout | Must |
| FR-04 | Runner | Execute engine × layout × workload × scale matrix from one YAML config, resumable after failure, recording OOM/timeouts cleanly | Must |
| FR-05 | Runner | Run cold (fresh process/JVM, dropped OS cache) and warm runs (5 reps Paris; 3 reps France) with seeded parameters | Must |
| FR-06 | Metrics | Capture p50/p95 latency, bytes scanned, files read vs. pruned, peak RSS memory, S3 GET/LIST counts, and estimated \$/query | Must |
| FR-07 | Correctness | Tiered validation (exact ID sets for W1/W2; $\epsilon$-tolerance + boundary diff for W3–W5) plus automated `EXPLAIN` plan assertions | Must |
| FR-08 | Results | Write versioned results Parquet + JSON run manifest (hardware, versions, release ID, config hash) | Must |
| FR-09 | Visuals | Static interactive results dashboard filterable by engine, layout, workload, and scale (< 3 s load) | Must |
| FR-10 | Visuals | MapLibre + deck.gl Paris partition skew explorer showing H3/file-size distribution | Should |
| FR-11 | Visuals | Data-generated recommendation matrix ("If X, choose Y, because Z") from results Parquet | Must |
| FR-12 | Docs | CI script regenerates README key numbers and charts from latest committed results | Should |
| FR-13 | Cost | Config-driven \$/query model incorporating compute $/hr (equal-budget Spot), bytes scanned, and S3 GET/LIST request rates | Must |
| FR-14 | Stretch (v1.1) | S2/Geohash layouts, Iceberg v3 native geometry probe, and `MERGE INTO` incremental changelog benchmark | Could |
| FR-15 | Engines | One adapter interface for DuckDB Spatial, SedonaDB (PyIceberg `plan_files()` -> `sd.read_parquet`) and Apache Sedona on Spark, each attached to Lakekeeper | Must |
| FR-16 | Workloads | W1–W5 SQL templates with `bbox` and `h3_pushdown` modes and `EPSG:2154` projection for W3/W4 | Must |

## Non-functional requirements

| ID | Category | Requirement |
| --- | --- | --- |
| NFR-01 | Reproducibility | Pinned versions (lockfiles, Docker image tags/digests, Overture release ID); `just bench paris` |
| NFR-02 | Portability | Identical Lakekeeper REST catalog and code across local MinIO and AWS S3 `us-west-2` (config-only switch) |
| NFR-03 | Cost control | **US\$10 hard cap**: AWS Budgets at \$3/\$6/\$8, EC2 3-hr auto-terminate (`shutdown -h +180`), 7-day S3 lifecycle expiration, zero NAT Gateways / EMR / EKS / RDS / S3 Tables |
| NFR-04 | Infrastructure as code | All AWS resources defined in Pulumi (Python, local file state backend), checked by a Pulumi policy pack (public subnet + free S3 VPC Gateway Endpoint); nothing created manually |
| NFR-05 | Observability | Structured JSON logs, saved `EXPLAIN` plans, and full run manifest per execution |
| NFR-06 | Code quality | PR CI runs lint, type checks, unit tests, and a **10k-row micro-fixture** integration test; full Paris integration runs locally/on merge |
| NFR-07 | Security | No secrets in repo; least-privilege IAM instance profiles; security group locked to operator IP |
| NFR-08 | Licensing | ODbL, CDLA Permissive 2.0, Apache 2.0, and **CC0-1.0** (AllThePlaces) attribution shown wherever Overture-derived maps appear; never republish joined W2 (Places × Divisions) tables |
| NFR-09 | Accessibility | Visuals meet WCAG 2.2 AA contrast, carry alt text, and support light/dark themes |
| NFR-10 | Fairness | Equal **\$/hr compute budget** at Country scale (1× `r7i.4xlarge` Spot for single-node vs. 2× `r7i.2xlarge` Spot for distributed); report cost-normalized metrics alongside latency |

## Spec-driven development with AI agents

- Every FR maps to `/specs/FR-XX-<name>/{requirements.md, design.md, tasks.md}`.
- Human approves specs, runner/correctness PRs (`FR-04`–`FR-07`), and every paid cloud command.
- Agents **never** run `pulumi up` / `pulumi destroy` (only `pulumi preview`), launch AWS jobs, or hand-edit `/results` or README metrics.
- Every PR cites its spec ID and passes micro-fixture CI before merge.

## Budget plan (US\$10.00 hard cap, AWS `us-west-2`)

| Item | Spec | Est. Cost |
| --- | --- | --- |
| Single-node compute (DuckDB, SedonaDB, ETL) | 1× `r7i.4xlarge` Spot (16 vCPU, 128 GB) @ ~\$0.41/hr × 4 hrs | ~\$1.65 |
| Distributed compute (SedonaSpark) | 2× `r7i.2xlarge` Spot (8 vCPU, 64 GB each) @ ~\$0.19/hr × 5 hrs | ~\$1.90 |
| Ephemeral S3 Standard + API requests | 150 GB × 3 days (~\$0.35) + PUT/GET requests (~\$0.70) | ~\$1.05 |
| EBS gp3 scratch | 300 GB × ~9 hrs | ~\$0.10 |
| Optional planet read probe | 1× `r7i.4xlarge` Spot × 2 hrs (direct S3 read) | ~\$0.85 |
| **Planned total + buffer** | **~\$5.55 planned** + **\$4.45 rerun buffer** | **<= \$10.00** |

## 7-day sprint roadmap (Dec 14–20, 2026)

| Day | Focus | Gate / Deliverable |
| --- | --- | --- |
| **Day 1 (Dec 14)** | Repo, Lakekeeper stack & Paris ingest | `tacio/geo-bench` live; MinIO + Postgres + Lakekeeper up; Paris L1–L3 built; DuckDB & SedonaDB smoke queries pass |
| **Day 2 (Dec 15)** | Harness, W1–W5 & correctness | YAML runner, all 3 engines, `EPSG:2154` W3/W4, tiered validator + `EXPLAIN` assertions, micro-fixture CI green |
| **Day 3 (Dec 16)** | Full Paris benchmark | Cold/warm Paris matrix complete; cost model verified; versioned results committed |
| **Day 4 (Dec 17)** | Portfolio site live | Interactive dashboard, Paris MapLibre skew explorer, auto-generated README hero & matrix live on GitHub Pages |
| **Day 5 (Dec 18)** | Metropolitan France AWS Spot run | `pulumi up` -> unattended France run (~\$5–\$6) -> results pulled -> `pulumi destroy` verified |
| **Day 6 (Dec 19)** | Planet probe & engineering docs | Optional direct-S3 planet read probe; Methodology page, ADRs, and AI-agent build telemetry |
| **Day 7 (Dec 20)** | Launch & distribution | 60-second recruiter test, 2-minute demo video, LinkedIn/blog launch post |

## Sign-off

| Role | Name | Decision |
| --- | --- | --- |
| Project owner and approver | Tácio Filipe Vasconcelos de Medeiros | Approved (v2.0) |

## Changelog

| Version | Date | Change |
| --- | --- | --- |
| v2.1 | Dec 14, 2026 | Infrastructure as code moves from OpenTofu to Pulumi (Python, local state); task runner moves from make to `just`; new specs FR-15 (engine adapters) and FR-16 (workloads) |
| v2.0 | Dec 14, 2026 | Approved for Phase 0 |
