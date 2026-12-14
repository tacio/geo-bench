---
name: geo-bench-guardrails
description: Shared non-negotiable rules for every geo-bench agent (cloud, results, CRS, layouts, licensing, specs). Preloaded into all geo-bench subagents; read before any geo-bench change.
---

# geo-bench guardrails

AGENTS.md is the source of truth; this is the short form every agent carries. When the two
differ, AGENTS.md wins and you report the difference.

## Never
1. Run `pulumi up`, `pulumi destroy`, `pulumi refresh`, `pulumi import`, `pulumi stack rm`,
   any `aws` command that is not describe / list / get / `s3 ls`, or anything that costs money.
   `pulumi preview` (through `just infra-preview`) is the only Pulumi command for agents.
2. Write, edit, move or delete anything under `results/`. Only the harness writes there.
3. Type a benchmark number into README, docs or the web app. Numbers come from `just report`.
4. Commit raw or joined W2 (Places x Divisions) data anywhere (ODbL share-alike).
5. Run Paris or France scale in PR CI. CI runs the 10k-row fixture only.
6. Add NAT Gateways, EMR, EKS, RDS, Glue, S3 Tables or on-demand instances to `infra/`.
7. Add a Makefile. The task runner is `just`.
8. Build from a spec that is not `Approved` in `specs/INDEX.md`.

If the guard hook blocks you, stop and report it. Never work around it.

## Data contracts
- Metropolitan France is always clipped to bbox `[-5.5, 41.0, 10.0, 51.5]`; never filter by ISO `FR`.
- Storage: `EPSG:4326`, WKB geometry plus a `bbox` struct (`xmin`, `ymin`, `xmax`, `ymax`).
- W3 (50 m distance) and W4 (area in m²) project to `EPSG:2154` first. Never pass degrees to
  `ST_DWithin` or `ST_Buffer`.
- Layouts: L1 upstream order, unpartitioned. L2 Hilbert-sorted, ~128 MB files. L3 H3-partitioned
  (res 6 Paris, res 4 France) plus Hilbert within files, ~128 MB files.
- W1, W3, W4 on L3 run in both `mode: bbox` and `mode: h3_pushdown`; the mode is a results column.
- One pinned Overture release ID per run, from `configs/scales.yaml`.

## Specs and PRs
- IDs are `FR-XX` or `NFR-XX`; acceptance criteria are `<ID>-ACn`; tests carry
  `@pytest.mark.ac("<ID>-ACn")`.
- One task is one PR; the PR title is `<type>(<ID>): <summary>`.
- Judgement calls go in `docs/decisions.md` (one dated line, newest first) in the same PR.
