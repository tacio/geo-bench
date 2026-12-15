# FR-03 compaction: requirements

Status: Draft · BRD row: FR-03, quoted below · Tier: Standard · Depends on: FR-02

> FR-03 | Layout | Compact L2/L3 to ~128 MB target files and export file count & size distribution per layout | Must

## Context
FR-02 builds L1, L2 and L3 as `<scale>.<theme>_<layout>` tables in Lakekeeper (for example
`paris.buildings_l2`). PyIceberg cuts files by in-memory Arrow size, not by Parquet size on disk,
so L2 and L3 come out of FR-02 with files well under 128 MB. L3 also has many small files, one
or more per `h3_cell` partition. FR-03 rewrites L2 and L3 into ~128 MB files and keeps the
Hilbert order that FR-02 wrote, so `bbox` min/max pruning still works after the rewrite. It then
exports one row per data file and a size summary for all three layouts. The benchmark runner
(FR-04) reads the compacted snapshot, the skew explorer (FR-10) maps the per-file sizes by H3
cell, and the methodology page shows the size distribution next to the pruning numbers.

## User stories
- As a reader of the results, I want L2 and L3 to have similar file sizes, so that a latency
  gap between them comes from layout and pruning, not from small files.
- As a staff engineer reviewing the benchmark, I want the file count and size distribution of
  every layout, so that I can check the claimed ~128 MB target and see skew per H3 cell.
- As the FR-10 skew explorer, I want one row per data file with its H3 cell, size and bbox
  bounds, so that I can draw the file-size map without reading the data itself.

## Acceptance criteria
`target` below is `compaction.target_file_size_bytes` from `configs/layouts.yaml`
(134217728 bytes, 128 MiB, at Paris and France scale; 65536 bytes in the 10k-row fixture tests).
A "partition" is one `h3_cell` value for L3 and the whole table for L2.

| ID | Criterion (EARS) |
| --- | --- |
| FR-03-AC1 | WHEN `just compact <scale>` runs, THE compactor SHALL rewrite every L2 and L3 table of that scale with Iceberg `rewrite_data_files` at `target`, and SHALL commit at most one new snapshot per table. |
| FR-03-AC2 | IF the compactor is asked to compact an L1 table, THEN THE compactor SHALL refuse with a `LayoutNotCompactable` error and commit no snapshot. |
| FR-03-AC3 | WHEN compaction of a table completes, THE table SHALL have no data file larger than 1.8 × `target`, and each partition SHALL hold at most ceil(partition_bytes / (0.75 × `target`)) + 1 data files. |
| FR-03-AC4 | WHEN compaction of a table completes, THE compactor SHALL verify that the row count and the sorted set of GERS `id` values equal those of the snapshot before compaction. |
| FR-03-AC5 | WHEN compaction of a table completes, THE data files of each partition, ordered by the lower bound of `hilbert_key`, SHALL have `hilbert_key` ranges that overlap only at equal boundary values. |
| FR-03-AC6 | IF the check in FR-03-AC4 fails, THEN THE compactor SHALL roll the table back to the snapshot before compaction, record `status: "integrity_error"` for that table, and exit non-zero after the remaining tables. |
| FR-03-AC7 | WHEN `just layout-stats <scale>` runs, THE exporter SHALL write `layout_files.parquet` with exactly one row per live data file of the current snapshot of every L1, L2 and L3 table of that scale. |
| FR-03-AC8 | WHEN `just layout-stats <scale>` runs, THE exporter SHALL write `layout_summary.json` with, per theme and layout, file count, total bytes, total rows, min, p25, p50, p75, p95, max and mean file size in bytes, small-file count (< 0.75 × `target`), partition count, and p50 and max files per partition, each equal to the value recomputed from `layout_files.parquet`. |
| FR-03-AC9 | WHEN compaction of a table ends, THE compactor SHALL emit one JSON log record with scale, table, layout, status (`compacted`, `noop` or `integrity_error`), snapshot ids before and after, file count, bytes and rows before and after, duration in seconds, and the config hash. |
| FR-03-AC10 | THE exporter SHALL write only file metadata (paths, partition, counts, sizes, column bounds of `bbox` and `hilbert_key`) and SHALL NOT write geometry, names or any other feature attribute. |

A second run on a table that is already compacted with the same config rewrites nothing and is
logged with `status: "noop"` (covered by FR-03-AC1 "at most one" and FR-03-AC9).

## Out of scope
- Building L1–L3, the Hilbert key and the H3 partitioning (FR-02).
- Ingesting Overture data (FR-01).
- Recording the snapshot id each benchmark run reads, and the versioned results layout (FR-04, FR-08).
- Drawing the file-size map (FR-10) or the dashboard charts (FR-09).
- Expiring old snapshots and removing orphan files on S3; the 7-day S3 lifecycle covers AWS (NFR-03).

## Open questions
1. **Hilbert key column (blocks T2).** FR-02 does not store the Hilbert key; it records it as
   `ST_Hilbert` of the bbox centre in the `geobench.sort` table property. Iceberg's `sort`
   rewrite can only sort by columns, so without a stored key a rewrite cannot keep the Hilbert
   order. Recommendation: FR-02 stores `hilbert_key` (long) on L2 and L3 and sets it as the
   Iceberg table sort order (L3: within each `h3_cell` partition). The alternative is a custom
   rewrite in Python (see design.md, Rejected options). Tacio decides.
2. **L1 compaction.** This draft follows the BRD and AGENTS.md: L1 keeps upstream files as
   written and is never compacted (FR-03-AC2). L1 file sizes still appear in the export, so the
   difference is visible. Confirm.
3. **Size tolerance.** "~128 MB" is made testable with Iceberg's own defaults: no file above
   1.8 × target, and few files under 0.75 × target per partition (FR-03-AC3). At L3 Paris
   (res 6) most H3 cells hold far less than 128 MB, so most L3 files will be one small file
   per cell; that is the skew the benchmark wants to show, not a defect. Confirm the band.
4. **Export location.** Draft path: `results/layouts/<scale>/<release_id>/`, written only by
   `just layout-stats`. FR-08 may move it into the versioned results layout. Confirm.
5. **Compaction engine.** The draft uses Spark (`rewrite_data_files`), the same Spark + Iceberg
   runtime FR-15 needs for Sedona on Spark. That means FR-03 needs the Spark runtime pinned by
   FR-00 before FR-15 is built. Confirm that ordering.
