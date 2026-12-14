---
name: engine-contracts
description: Integration rules for the three geo-bench engines (DuckDB Spatial, SedonaDB, Apache Sedona on Spark) with the Lakekeeper Iceberg REST catalog, and the results they must report. Preloaded into builder and verifier.
---

# Engine contracts

All three engines read the same Iceberg tables through Lakekeeper's REST catalog, locally
(MinIO) and on AWS (S3). Switching between them is config only (NFR-02).

## DuckDB Spatial
- Attach Lakekeeper with the native `iceberg` extension's REST catalog support; load `spatial`.
- OOM and timeouts become `status: "oom"` / `"timeout"` in the results row. The runner never crashes.
- W5 (KNN) may fall back to a nested-loop plan; record it as the expected outcome, not a silent pass.

## SedonaDB (`apache-sedona[db]`)
- Never call `table.scan().to_arrow()` on Paris or France tables (memory blow-up).
- Resolve files with PyIceberg `table.scan(row_filter=...).plan_files()` against Lakekeeper,
  log `files_read` and `files_pruned`, then pass the surviving Parquet URIs to `sd.read_parquet(uris)`.

## Apache Sedona on Spark
- Iceberg REST catalog via `org.apache.iceberg.rest.RESTCatalog`.
- Capture `bytesRead`, `filesRead` and peak executor memory from Spark SQL listeners or the metrics API.
- Cold runs start a fresh JVM.

## Every run reports
- engine, engine version, layout, workload, mode (`bbox` / `h3_pushdown`), scale, rep, cold or warm
- latency, bytes scanned, files read and pruned, peak RSS, S3 GET and LIST counts, status
- the saved `EXPLAIN` output and whether its plan assertions passed (FR-07)

## Plan assertions to expect
- File pruning on L2 and L3.
- A spatial join operator (`SPATIAL_JOIN`, `RangeJoin`, KNN join) rather than a Cartesian
  `BLOCKWISE_NL_JOIN`, unless the spec marks it as expected (DuckDB W5).
