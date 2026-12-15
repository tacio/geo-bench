# FR-02 layouts: requirements

Status: Draft · BRD row: FR-02, quoted below · Tier: Standard · Depends on: FR-01

> **FR-02 (Layout, Must):** Build L1–L3 (WKB + `bbox` struct) from the same source snapshot via YAML config.

BRD scope for the layouts (v1), restated in AGENTS.md §4:

> - **L1 (Baseline):** Unpartitioned, upstream Overture order
> - **L2 (Pure `bbox` pruning):** Unpartitioned, Hilbert-sorted, compacted to ~128 MB target files
> - **L3 (Partitioning + predicate pushdown):** Coarse H3-partitioned (res 6 for Paris, res 4 for Metropolitan France) + Hilbert-sorted within files, compacted to ~128 MB target files

## Context

FR-01 lands one Iceberg table per Overture theme and scale in Lakekeeper. FR-02 turns each of
those source tables into three layout tables (L1, L2, L3) that hold exactly the same rows, read
from one pinned source snapshot, so that every difference the benchmark later measures comes
from the physical layout and nothing else. The layouts are described in `configs/layouts.yaml`
and built with `just build-layouts <scale>`. FR-02 decides row order, partitioning and the
writer's target file size. FR-03 owns compaction to ~128 MB and the file count and size
export. The readers of FR-02's output are the engine adapters (FR-15), the workloads (FR-16,
which needs the L3 `h3_cell` column for `mode: h3_pushdown`), the validator (FR-07) and the
results manifest (FR-08, which records the source snapshot).

## User stories
- As a reader of the results, I want L1, L2 and L3 to hold the same rows from the same snapshot, so that a latency or pruning difference can only come from the layout.
- As the benchmark operator, I want one config file and one command per scale, so that Paris and Metropolitan France layouts are built the same way locally and on AWS.
- As a staff-engineer reviewer, I want each layout table to carry its lineage (source table, snapshot ID, Overture release, config hash), so that I can audit how it was built.

## Acceptance criteria

Terms: *source table* is the FR-01 table for one theme and scale; *layout table* is one of
L1, L2, L3 built from it; *Hilbert key* is DuckDB `ST_Hilbert` of the row's `bbox` centre over
the scale's bbox from `configs/scales.yaml` (design.md, Interfaces).

| ID | Criterion (EARS) |
| --- | --- |
| FR-02-AC1 | WHEN `just build-layouts <scale>` runs, THE layout builder SHALL create one Iceberg table per (theme, layout) pair listed in `configs/layouts.yaml` for that scale, in the Lakekeeper namespace of that scale, named `<theme>_<layout>` in lower case (e.g. `paris.buildings_l2`). |
| FR-02-AC2 | THE layout builder SHALL read all three layout tables of one theme from a single source snapshot ID, resolved once at the start of the build. |
| FR-02-AC16 | THE layout builder SHALL record on each layout table the properties `geobench.source.table`, `geobench.source.snapshot-id`, `geobench.overture.release` (copied from the FR-01 table property of the same name), `geobench.layout` and `geobench.config-hash`. |
| FR-02-AC3 | WHEN a layout table is built, THE layout builder SHALL produce exactly the source snapshot's row count and the same sorted set of GERS IDs (`id`), with zero rows added, dropped or duplicated. |
| FR-02-AC4 | For every `id`, THE layout builder SHALL write WKB `geometry` bytes (`EPSG:4326`) and `bbox` (`xmin`, `ymin`, `xmax`, `ymax`) values identical to the source row, with no reprojection, rounding or re-encoding. |
| FR-02-AC5 | THE L1 table SHALL be unpartitioned and SHALL keep the upstream order: reading L1 data files in build order (data sequence number, then path; design.md, Data flow step 6) and rows in file order SHALL yield the same `id` sequence as the source snapshot read in its file order. |
| FR-02-AC6 | THE L2 table SHALL be unpartitioned and Hilbert-sorted: within each data file the Hilbert key SHALL be non-decreasing, and the Hilbert key ranges `[min, max]` of consecutive data files in build order SHALL be non-decreasing, overlapping at most at their end points. |
| FR-02-AC7 | THE L3 table SHALL be partitioned by `identity(h3_cell)`, where `h3_cell` is a `long` column holding the H3 cell of the row's `bbox` centre at the scale's resolution from `configs/layouts.yaml` (6 for `paris`, 4 for `france`), and within each data file rows SHALL be sorted by Hilbert key (non-decreasing). |
| FR-02-AC8 | THE layout builder SHALL set `write.target-file-size-bytes = 134217728` (128 MiB), `write.parquet.compression-codec` and `write.parquet.row-group-size-bytes` from `configs/layouts.yaml` on every layout table it creates, so that FR-03 rewrites use the same Parquet settings. |
| FR-02-AC9 | IF `configs/layouts.yaml` names an unknown layout, an unknown theme or scale, a missing H3 resolution for L3, or a resolution outside 0–15, THEN THE layout builder SHALL exit non-zero before writing any table, with an error that names the offending key. |
| FR-02-AC10 | IF a source table does not exist or has no current snapshot, THEN THE layout builder SHALL exit non-zero before writing any table and name the missing source table. |
| FR-02-AC11 | IF a layout table already exists with the same `geobench.source.snapshot-id` and `geobench.config-hash`, THEN THE layout builder SHALL leave it unchanged and log `status: "skipped"` for it. |
| FR-02-AC12 | IF a layout table already exists with a different `geobench.source.snapshot-id` or `geobench.config-hash` and `--replace` is not given, THEN THE layout builder SHALL exit non-zero without changing that table. |
| FR-02-AC17 | WHERE `--replace` is given, THE layout builder SHALL drop and rebuild a layout table whose `geobench.source.snapshot-id` or `geobench.config-hash` differs. |
| FR-02-AC13 | WHILE building a layout table, THE layout builder SHALL pass every Arrow batch to the Iceberg writer with at most `max_rows_per_batch` rows (from `configs/layouts.yaml`). |
| FR-02-AC14 | WHEN a layout table is finished or skipped, THE layout builder SHALL emit one structured JSON log line with `scale`, `theme`, `layout`, `source_snapshot_id`, `snapshot_id`, `rows`, `data_files`, `total_bytes`, `duration_s` and `status` (`"built"`, `"skipped"` or `"failed"`). |
| FR-02-AC15 | WHEN `just build-layouts micro` runs on the 10k-row micro-fixture against the local Docker stack, THE layout builder SHALL build all configured (theme, layout) tables and pass FR-02-AC3 to AC7 checks in under 120 s, so that it can run in PR CI. |

## Out of scope
- Compaction to ~128 MB files and the file count and size distribution export (FR-03). FR-02 only sets the writer target. FR-03 compaction must keep the L2 Hilbert order with non-decreasing file ranges and the L3 per-file order, and re-run the FR-02 `layouts.checks` helpers afterwards.
- Extracting and clipping Overture data, pinning the release ID, and the source table schema (FR-01).
- Deriving `h3_cell IN (...)` predicates from query geometry for `mode: h3_pushdown` (FR-16).
- Measuring pruning (`files_read`, `files_pruned`) and plan assertions (FR-06, FR-07).
- Iceberg v3 native `geometry` type, S2 and Geohash layouts (FR-14, v1.1).

## Open questions
- **Source naming (aligned with the FR-01 draft, PR 4):** namespaces `micro`, `paris`, `france`; tables `buildings`, `places`, `segments`, `division_areas`; release in the `geobench.overture.release` property. If FR-01 changes on review, FR-02 follows it.
- **`micro` scale H3 resolution:** the BRD defines only Paris and France. Default: the 10k-row `micro` fixture (a Paris neighbourhood) uses res 6 like Paris. A higher resolution would give the fixture more than one or two partitions to test pruning on.
- **Store `hilbert_key` on L2 and L3?** (raised by FR-03, PR 5) Iceberg `rewrite_data_files` with the `sort` strategy can only sort by columns, so FR-03 cannot keep the Hilbert order while the key is only a function in `geobench.sort`. Option A: L2 and L3 store `hilbert_key` (`long`) and declare it as the Iceberg sort order (L3: `h3_cell, hilbert_key`); this changes the schema and size versus L1 and lets engines prune on it. Option B (current draft): no column, and FR-03 writes a custom Python rewrite. This is the same choice as the "Extra columns" question below.
- **Which themes get all three layouts?** Default: all four themes get L1–L3, because W2 reads divisions and W3 reads segments and both are part of the layout comparison. The alternative is L1 only for the small divisions table.
- **L1 file size:** the BRD only says L2 and L3 are compacted to ~128 MB. Default: L1 is written with the same 128 MiB writer target (AC8) but is never compacted, so file size differs from L2 only by what upstream order forces. Is that the baseline you want, or should L1 copy the FR-01 file layout as is?
- **Extra columns:** Default: L3 carries `h3_cell` and no layout persists the Hilbert key, so L1 and L2 have the source schema and L3 adds one `long` column. Should L1 and L2 also carry `h3_cell` (identical schema, slightly larger files) so that `bbox`-mode SQL never sees a schema difference?
- **H3 assignment for large features:** Default: one cell per row from the `bbox` centre. A building that crosses a cell edge lives in one partition only, so FR-16 must widen its `h3_pushdown` cell set (for example by one k-ring) to stay correct. Is centre assignment acceptable, or do you want a different rule?
