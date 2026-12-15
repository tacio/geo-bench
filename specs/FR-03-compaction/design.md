# FR-03 compaction: design

## Interfaces
```python
# src/geobench/ingest/compact.py
from dataclasses import dataclass
from typing import Literal

class LayoutNotCompactable(ValueError): ...

@dataclass(frozen=True)
class CompactionConfig:              # from configs/layouts.yaml `compaction:`
    target_file_size_bytes: int      # 134217728
    min_file_ratio: float            # 0.75, Iceberg default for min-file-size-bytes
    max_file_ratio: float            # 1.8,  Iceberg default for max-file-size-bytes
    sort_column: str                 # "hilbert_key"
    layouts: tuple[str, ...]         # ("L2", "L3")

@dataclass(frozen=True)
class CompactionResult:
    scale: str
    table: str                       # e.g. "paris.buildings_l3"
    layout: Literal["L2", "L3"]
    status: Literal["compacted", "noop", "integrity_error"]
    snapshot_before: int
    snapshot_after: int | None
    files_before: int
    files_after: int
    bytes_before: int
    bytes_after: int
    rows_before: int
    rows_after: int
    duration_s: float
    config_hash: str

def compact_table(spark, catalog, identifier: str, cfg: CompactionConfig) -> CompactionResult: ...
def compact_scale(scale: str, cfg: CompactionConfig) -> list[CompactionResult]: ...

# src/geobench/ingest/layout_stats.py
import pyarrow as pa
from pathlib import Path

def collect_layout_files(catalog, scale: str) -> pa.Table: ...   # one row per live data file
def summarize(files: pa.Table, cfg: CompactionConfig) -> dict: ...
def export_layout_stats(scale: str, out_dir: Path) -> tuple[Path, Path]: ...
```

Config added to `configs/layouts.yaml` (the file is FR-02's; FR-03 adds one block):
```yaml
compaction:
  target_file_size_bytes: 134217728
  min_file_ratio: 0.75
  max_file_ratio: 1.8
  sort_column: hilbert_key
  layouts: [L2, L3]          # L1 is never compacted
```

`layout_files.parquet` (one row per live data file):

| column | type | source |
| --- | --- | --- |
| scale | string | config |
| release_id | string | `configs/scales.yaml` |
| theme | string | table name |
| layout | string | `geobench.layout` property |
| table | string | identifier |
| snapshot_id | int64 | current snapshot |
| file_path | string | `inspect.files()`, made relative to the warehouse root |
| h3_cell | int64, null for L1/L2 | `partition` |
| record_count | int64 | `inspect.files()` |
| file_size_in_bytes | int64 | `inspect.files()` |
| bbox_xmin_lower, bbox_ymin_lower, bbox_xmax_upper, bbox_ymax_upper | double | `readable_metrics` |
| hilbert_key_lower, hilbert_key_upper | int64, null for L1 | `readable_metrics` |

`layout_summary.json`: `{scale, release_id, target_file_size_bytes, generated_at, tables: [{theme, layout, snapshot_id, file_count, total_bytes, total_rows, size_bytes: {min, p25, p50, p75, p95, max, mean}, small_file_count, partition_count, files_per_partition: {p50, max}}]}`.
Percentiles use the nearest-rank method so the test can recompute them exactly.

## SQL contracts
Compaction, one call per L2/L3 table, Spark with the Iceberg REST catalog pointed at Lakekeeper
(catalog name `lakekeeper`):
```sql
CALL lakekeeper.system.rewrite_data_files(
  table      => 'paris.buildings_l3',
  strategy   => 'sort',
  sort_order => 'hilbert_key ASC NULLS LAST',
  options    => map(
    'target-file-size-bytes',    '134217728',
    'min-input-files',           '2',
    'max-file-group-size-bytes', '<partition bytes, see Risks>',
    'partial-progress.enabled',  'false'))
```
- L2 is unpartitioned, so the sort is global; L3 rewrite groups never cross a partition, so the
  sort is per `h3_cell`. The `(h3_cell, hilbert_key)` order from FR-02 is kept.
- `partial-progress.enabled = false` gives one commit per table (FR-03-AC1).
- Default candidate selection (files < 0.75 × or > 1.8 × target) makes a second run a no-op
  (FR-03-AC9 `noop`). `rewrite-all` is not set.
- Output columns `rewritten_data_files_count` and `added_data_files_count` go into the log.

Integrity check (FR-03-AC4), run with PyIceberg on both snapshots, streaming `id` only:
```sql
-- conceptually, per snapshot
SELECT count(*), sorted(id) FROM <table> FOR VERSION AS OF <snapshot>
```
Implemented as a streaming hash: count rows and compare an order-independent digest of `id`
(for example xor and sum of 64-bit hashes) so no full table is loaded into memory. Rollback on
mismatch: `CALL lakekeeper.system.rollback_to_snapshot('<table>', <snapshot_before>)`.

## Data flow
1. Load `configs/layouts.yaml` and `configs/scales.yaml`; list `<scale>.*_l2` and `<scale>.*_l3`.
2. For each table, record the current snapshot, file count, bytes and rows from `inspect.files()`.
3. Run `rewrite_data_files` (sort on `hilbert_key`) in one Spark session; read the result row.
4. Check rows and the `id` digest against the snapshot from step 2; on mismatch roll back.
5. Re-run FR-02's `layouts.checks` order checks on the compacted table, then emit one JSON log
   record per table (FR-03-AC9).
6. `just layout-stats <scale>`: read `inspect.files()` for every L1–L3 table, write
   `layout_files.parquet`, then compute and write `layout_summary.json`.

## Rejected options
- PyIceberg rewrite: PyIceberg has no compaction API, and its writer bin-packs on in-memory Arrow
  size, so files land far below the target on disk (the reason FR-03 exists; see PR #3336).
- Custom Python rewrite (DuckDB sorts by `ST_Hilbert`, rolling Parquet writer, PyIceberg
  overwrite commit): keeps the Hilbert key out of the schema, but re-implements file sizing,
  partition grouping and atomic replace that Iceberg already has. Not needed: Tacio chose a stored
  `hilbert_key` on 2026-12-15.
- `strategy => 'binpack'`: does not guarantee row order inside the new files, so it can undo the
  Hilbert order that L2 and L3 are built to test.
- `sort_order => 'zorder(...)'`: Z-order is not Hilbert; the BRD names Hilbert.
- Compacting L1: L1 is the upstream-order baseline (AGENTS.md); see Open question 1.

## Sources
- [Iceberg Spark procedures, `rewrite_data_files` arguments and sort examples](https://apache.googlesource.com/iceberg-docs/+/refs/heads/1.0.0/docs/content/spark-procedures.md); re-check against the Iceberg Spark runtime version FR-00 pins.
- [Iceberg `RewriteDataFilesSparkAction` Javadoc](https://iceberg.apache.org/javadoc/1.9.2/org/apache/iceberg/spark/actions/RewriteDataFilesSparkAction.html), 1.9.2
- [AWS prescriptive guidance: Iceberg compaction](https://docs.aws.amazon.com/prescriptive-guidance/latest/apache-iceberg-on-aws/best-practices-compaction.html): min/max file size defaults 75 % / 180 % of target, `min-input-files` default 5, `max-file-group-size-bytes` default 100 GB and per-group sorting
- [PyIceberg `pyarrow.py`](https://apache.googlesource.com/iceberg-python/+/refs/heads/main/pyiceberg/io/pyarrow.py): `bin_pack_arrow_table` weighs batches by Arrow `nbytes`; [PyIceberg PR #3336](https://mail-archive.com/issues@iceberg.apache.org/msg225001.html) proposes sizing by on-disk bytes
- [PyIceberg `inspect.py`](https://apache.googlesource.com/iceberg-python/+/refs/heads/main/pyiceberg/table/inspect.py): `files()` / `entries()` with `file_path`, `file_size_in_bytes`, `record_count`, `partition`, `readable_metrics`
- [DuckDB Spatial functions, `ST_Hilbert`](https://duckdb.org/docs/2.0/core_extensions/spatial/functions) (used by FR-02 to compute the key)

## Risks
- Each rewrite file group is sorted on its own, and the default group cap is 100 GB → set
  `max-file-group-size-bytes` above the largest partition (France L2 buildings is the largest),
  or global order across groups breaks FR-03-AC5.
- Spark rewrites a whole France L2 table in one job on the AWS Spot node → fits the 4-hour
  single-node budget only if run there; time it at Paris first and log it in `docs/cost-log.md`
  with the France estimate before Tacio runs it.
- Parquet settings in Spark could differ from FR-02's PyIceberg writer → FR-02 sets
  `write.parquet.compression-codec` (zstd) and `write.parquet.row-group-size-bytes` (128 MiB)
  as table properties from `layouts.yaml`; Spark reads them, and FR-03 does not override them.
- The `id` digest could collide → use two independent 64-bit hashes; a collision on both is
  negligible at ~10^8 rows.
- Small L3 cells stay as one small file each → expected skew, reported by `small_file_count`,
  not treated as failure (Open question 3).
