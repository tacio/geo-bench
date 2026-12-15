# FR-02 layouts: design

## Interfaces

### `configs/layouts.yaml`
```yaml
version: 1
target_file_size_bytes: 134217728   # 128 MiB, set as write.target-file-size-bytes (AC8)
max_rows_per_batch: 2_000_000        # upper bound per Arrow batch handed to the writer (AC13)
hilbert:
  bounds: scale_bbox                 # ST_Hilbert bounds = the scale's bbox from configs/scales.yaml
themes: [buildings, places, segments, division_areas]   # names follow FR-01 (open question)
layouts:
  l1:
    partition: none
    order: upstream                  # never re-sorted
  l2:
    partition: none
    order: hilbert
  l3:
    partition: h3_cell
    order: hilbert                   # within each partition / file
    h3_resolution:
      paris: 6
      france: 4
      fixture: 6                     # 10k-row micro-fixture is a Paris neighbourhood
```

The config hash (`geobench.config-hash`) is the SHA-256 of the canonical JSON of the parsed
`layouts.yaml` entry for that layout plus the global keys above and the scale's bbox. Editing a
comment does not change it; changing a resolution or the batch size does.

### Python
```python
# src/geobench/ingest/layouts/config.py
class LayoutSpec(BaseModel):            # pydantic v2, extra="forbid" (AC9)
    name: Literal["l1", "l2", "l3"]
    partition: Literal["none", "h3_cell"]
    order: Literal["upstream", "hilbert"]
    h3_resolution: dict[str, conint(ge=0, le=15)] | None   # required when partition == "h3_cell"

class LayoutsConfig(BaseModel):
    version: Literal[1]
    target_file_size_bytes: PositiveInt
    max_rows_per_batch: PositiveInt
    themes: list[str]
    layouts: dict[str, LayoutSpec]
    def config_hash(self, layout: str, scale: Scale) -> str: ...

def load_layouts_config(path: Path, scales: ScalesConfig) -> LayoutsConfig: ...

# src/geobench/ingest/layouts/build.py
@dataclass(frozen=True)
class SourceRef:
    table: str                 # e.g. "paris.buildings"
    snapshot_id: int
    overture_release: str      # from the FR-01 table property

@dataclass(frozen=True)
class LayoutBuildResult:       # one JSON log line (AC14)
    scale: str; theme: str; layout: str
    source_snapshot_id: int; snapshot_id: int | None
    rows: int; data_files: int; total_bytes: int; duration_s: float
    status: Literal["built", "skipped", "failed"]

def resolve_sources(catalog: Catalog, scale: Scale, themes: list[str]) -> dict[str, SourceRef]: ...
def build_layouts(scale: str, *, replace: bool = False,
                  config_path: Path = Path("configs/layouts.yaml")) -> list[LayoutBuildResult]: ...
```

CLI: `python -m geobench.ingest.layouts <scale> [--replace] [--only THEME[,THEME]] [--layout l1|l2|l3]`.
Recipe: `just build-layouts <scale>` calls it with the scale only.

### Layout table schema
Source columns are copied unchanged (FR-01 owns them; at least `id`, `geometry` as WKB
`binary`, `bbox` struct of four `double`). L3 adds one column:

| Column | Iceberg type | Layouts | Meaning |
| --- | --- | --- | --- |
| `h3_cell` | `long` | L3 | H3 cell of the `bbox` centre at the scale's resolution. H3 indexes fit in 63 bits, so the DuckDB `UBIGINT` casts to `long` without loss. |

Partition specs: L1 and L2 unpartitioned; L3 `identity(h3_cell)`. Iceberg sort order: L1 and L2
unsorted in metadata (Iceberg sort orders cannot express a Hilbert function); L3 declares
`h3_cell ASC` so that engines know rows are clustered by cell. The Hilbert order is recorded in
the property `geobench.sort = hilbert(bbox_centre, scale_bbox, uint32)`.

Table properties set on every layout table (AC2, AC8):
`geobench.source.table`, `geobench.source.snapshot-id`, `geobench.overture.release`,
`geobench.layout`, `geobench.config-hash`, `geobench.sort`, `geobench.h3-resolution` (L3 only),
`write.target-file-size-bytes = 134217728`.

## SQL contracts

The builder plans the source files with PyIceberg (never `scan().to_arrow()` on the whole
snapshot) and lets DuckDB order the rows. `$files` is the list of Parquet URIs from
`table.scan(snapshot_id=...).plan_files()`, in manifest order.

L1 (keeps upstream order: no `ORDER BY`, file order kept, single-threaded read so DuckDB cannot
interleave files):
```sql
SET preserve_insertion_order = true;
SELECT * FROM read_parquet($files, file_row_number = true, filename = true)
ORDER BY list_position($files, filename), file_row_number;  -- explicit, so AC5 is testable
```

L2:
```sql
SELECT s.*
FROM read_parquet($files) AS s
ORDER BY ST_Hilbert(
  (s.bbox.xmin + s.bbox.xmax) / 2, (s.bbox.ymin + s.bbox.ymax) / 2,
  {'min_x': $xmin, 'min_y': $ymin, 'max_x': $xmax, 'max_y': $ymax}::BOX_2D
), s.id;   -- id breaks ties so the order is deterministic
```

L3:
```sql
SELECT s.*,
  h3_latlng_to_cell((s.bbox.ymin + s.bbox.ymax) / 2, (s.bbox.xmin + s.bbox.xmax) / 2, $res)::BIGINT AS h3_cell
FROM read_parquet($files) AS s
ORDER BY h3_cell, ST_Hilbert(<same as L2>), s.id;
```

`$xmin..$ymax` are the scale's bbox from `configs/scales.yaml` (Metropolitan France is always
`[-5.5, 41.0, 10.0, 51.5]`). The Hilbert key uses the `bbox` columns, not a WKB parse, so it is
cheap and identical for every engine that later recomputes it in tests.

No plan assertions in FR-02: these are build queries, not benchmark workloads.

## Data flow
1. Load and validate `configs/layouts.yaml` and `configs/scales.yaml`; fail on any bad key (AC9).
2. Connect to Lakekeeper (PyIceberg REST catalog). For each theme, load the source table and pin
   its current snapshot ID once (AC2, AC10).
3. For each (theme, layout): compute the config hash; if the table exists, skip it or fail per
   AC11/AC12 (`--replace` drops it first).
4. Create the layout table with the schema, partition spec, sort order and properties above.
5. Plan the source files for the pinned snapshot; run the layout's SQL in DuckDB (`spatial`, and
   `h3` for L3) and stream the result with `fetch_record_batch(max_rows_per_batch)`.
6. Append each batch to the layout table in order. Batches are taken from one globally ordered
   stream, so the concatenation of files keeps the L2 Hilbert order and the L3 (cell, Hilbert)
   order (AC6, AC7). All appends for one table run inside one PyIceberg transaction where the
   library allows it; otherwise each append is its own snapshot and the final snapshot is recorded.
7. Read back the new table's metadata (`inspect.files`) to count rows, files and bytes; emit the
   AC14 log line.
8. Verification helpers (`geobench.ingest.layouts.checks`) compute row count, sorted `id` set,
   per-file Hilbert monotonicity and file range overlap. Tests call them; `just build-layouts`
   runs the cheap ones (row count, `id` set hash) after each build and fails on a mismatch.

## Rejected options
- **Spark `rewrite_data_files` with `zorder` or a sort strategy to build L2/L3:** needs a JVM for a local Paris build, and Z-order is not the Hilbert order the BRD names.
- **Iceberg `bucket`/`truncate` transform on a Hilbert key for L2:** L2 must stay unpartitioned by definition; pruning must come only from file-level `bbox` min/max.
- **Persisting the Hilbert key as a column in L2/L3:** changes the schema and file size versus L1 and invites engines to prune on it, which is not the comparison the BRD describes.
- **H3 cover (multiple cells per row) for L3:** duplicates rows across partitions and breaks AC3's exact row parity.
- **Reading the source with `scan().to_arrow()`:** loads the whole snapshot into memory; banned for Paris and France by AGENTS.md.
- **Building L2/L3 from L1 instead of from the source:** adds a dependency on L1's write; all three read the same pinned source snapshot directly.

## Sources
- [DuckDB Spatial functions, `ST_Hilbert`](https://duckdb.org/docs/2.0/core_extensions/spatial/functions), DuckDB 2.0 docs: `UINTEGER ST_Hilbert(x DOUBLE, y DOUBLE, bounds BOX_2D)`; geometry and box variants encode the box centre.
- [DuckDB community extension `h3`](https://duckdb.org/community_extensions/extensions/h3), listed for DuckDB 1.5.x and 2.0.x: `h3_latlng_to_cell(lat, lng, res)`. Note the argument order (latitude first).
- [PyIceberg API](https://py.iceberg.apache.org/api): `table.scan(snapshot_id=...)`, `plan_files()`, `append`, `transaction().set_properties(...)`, `update_sort_order`, `inspect.files`. The page states that streaming writes from a `RecordBatchReader` work only on unpartitioned tables, so L3 appends Arrow tables batch by batch.
- [Using DuckDB's Hilbert function with GeoParquet](https://cloudnativegeo.org/blog/2025/01/using-duckdbs-hilbert-function-with-geoparquet/), Cloud-Native Geospatial Forum, Jan 2025: sorting by `ST_Hilbert` over a fixed extent for GeoParquet row-group pruning.
- Versions are pinned in the FR-00 lockfile; the builder logs the DuckDB, spatial, h3 and PyIceberg versions it ran with.

## Risks
- **H3 argument order:** passing `(lng, lat)` gives wrong but plausible cells → AC7 test recomputes a known Paris point (Notre-Dame) and checks the cell at res 6 against h3-py.
- **PyIceberg partitioned-write support:** partitioned `append` with an `identity` transform must work in the pinned PyIceberg version → T5 starts with a fixture test of a partitioned append; if it fails, fall back to writing one append per `h3_cell` group (still ordered).
- **Many small L3 files before FR-03:** res 6 over Île-de-France gives a few hundred partitions; each batch can open a file per cell → expected; FR-03 compacts. Log `data_files` so the effect is visible.
- **Batch boundaries break L2 file ranges (AC6):** a file's range can touch the next file's at a single key → AC6 allows end-point overlap only.
- **Hilbert precision:** `ST_Hilbert` returns `UINTEGER` (16 bits per axis). Over Metropolitan France one cell is ~240 m × 160 m, so many small buildings share a key → `id` tie-breaker keeps the order deterministic.
- **Memory at France scale:** DuckDB's `ORDER BY` spills to disk; `max_rows_per_batch` bounds the Arrow side → set `memory_limit` and `temp_directory` from config, log peak RSS.
- **Lakekeeper image `latest-main` in compose:** the build is not reproducible until FR-00 pins it (NFR-01) → FR-02 depends on FR-00's pinned stack through FR-01.
