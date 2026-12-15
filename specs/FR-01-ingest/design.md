# FR-01 ingest: design

## Interfaces

### Config: `configs/scales.yaml` (created by FR-00, extended here)
FR-00 creates the file with the top-level `release` and the `micro` scale used for the
committed 10k-row fixture. FR-01 adds `source_root`, `s3_region`, `ingest.batch_rows`, and the
`paris` and `france` scales:
```yaml
release: "2026-11-18.0"            # FR-00; one pinned release for every scale (open question)
source_root: "s3://overturemaps-us-west-2"   # FR-01
s3_region: "us-west-2"                       # FR-01
ingest:                                      # FR-01
  batch_rows: 1000000              # rows per Arrow chunk handed to the writer
scales:
  micro:                           # FR-00: Paris neighbourhood, 10k-row fixture, no network
    bbox: [2.350, 48.853, 2.370, 48.866]
    source_root: "tests/fixtures/overture"   # FR-01 adds this override
  paris:                           # FR-01: Île-de-France (open question in requirements.md)
    bbox: [1.44, 48.12, 3.56, 49.24]
  france:                          # FR-01: Metropolitan France, fixed by AGENTS.md section 4
    bbox: [-5.5, 41.0, 10.0, 51.5]
```
Each scale's `bbox` is the clip bbox, `[xmin, ymin, xmax, ymax]` in `EPSG:4326`. A scale may
override `source_root`. The loader rejects any `country`, `iso`, `iso_code` or `region` key under
a scale (FR-01-AC3). Key names follow FR-00 (PR 3); if FR-00 changes them, this spec follows.

For the same code path to run on the fixture (FR-01-AC12), FR-00's fixture files must use
Overture's layout (`release/<release>/theme=<theme>/type=<type>/*.parquet`), keep `geometry` as
upstream GeoParquet geometry (not pre-converted WKB blobs), and include the allowlisted columns
below.

### Python (`src/geobench/ingest/`)
```python
# config.py
@dataclass(frozen=True)
class BBox:
    xmin: float; ymin: float; xmax: float; ymax: float

@dataclass(frozen=True)
class ScaleConfig:
    name: str                 # "micro" | "paris" | "france"
    release: str              # matches r"^\d{4}-\d{2}-\d{2}\.\d+$"
    source_root: str          # "s3://overturemaps-us-west-2" or a local dir
    clip_bbox: BBox
    batch_rows: int

def load_scales(path: Path = Path("configs/scales.yaml")) -> dict[str, ScaleConfig]: ...

# themes.py
@dataclass(frozen=True)
class Theme:
    table: str                # Iceberg table name in <scale>
    source_glob: str          # relative to <source_root>/release/<release>/
    columns: tuple[str, ...]  # SELECT list after id, geometry, bbox, version

THEMES: tuple[Theme, ...]     # buildings, places, segments, division_areas (table below)

# overture.py  (DuckDB is the reader; it is already a harness dependency)
class ReleaseNotFound(RuntimeError): ...
def probe_release(con: duckdb.DuckDBPyConnection, scale: ScaleConfig) -> None: ...
def source_files(con, scale: ScaleConfig, theme: Theme) -> list[str]: ...   # sorted ascending
def read_theme(con, scale: ScaleConfig, theme: Theme) -> pa.RecordBatchReader: ...

# iceberg_writer.py  (PyIceberg is the writer)
@dataclass(frozen=True)
class IngestResult:
    scale: str; release: str; theme: str
    status: Literal["written", "skipped", "failed"]
    rows: int; files_written: int; bytes_written: int
    source_files_read: int; duration_s: float

def write_theme(catalog: Catalog, scale: ScaleConfig, theme: Theme,
                batches: pa.RecordBatchReader, *, replace: bool = False) -> IngestResult: ...

# cli.py
def main(argv: list[str] | None = None) -> int: ...
#   python -m geobench.ingest <scale> [--theme NAME ...] [--replace]
#   justfile: `ingest scale *args: uv run python -m geobench.ingest {{scale}} {{args}}`
```

### Themes and column allowlist
Every table starts with `id`, `geometry`, `bbox`, `version`. Columns checked against the
Overture schema reference; a missing column fails the theme with its name (T2 test).

| Table | Source glob | Extra columns |
| --- | --- | --- |
| `buildings` | `theme=buildings/type=building/*` | `subtype`, `class`, `height`, `num_floors`, `is_underground`, `names.primary AS name` |
| `places` | `theme=places/type=place/*` | `basic_category`, `confidence`, `operating_status`, `names.primary AS name` |
| `segments` | `theme=transportation/type=segment/*` | `subtype`, `class`, `names.primary AS name` |
| `division_areas` | `theme=divisions/type=division_area/*` | `subtype`, `class`, `division_id`, `country`, `region`, `admin_level`, `is_land`, `is_territorial`, `names.primary AS name` |

`country` on `division_areas` is a data column for W2, never a filter (AGENTS.md section 4).

### Iceberg table schema (namespace `<scale>`, format version 2)
| Column | Iceberg type | Notes |
| --- | --- | --- |
| `id` | `string`, required | GERS ID, identifier field (FR-01-AC5) |
| `geometry` | `binary`, required | WKB, `EPSG:4326` |
| `bbox` | `struct<xmin, ymin, xmax, ymax: double>` | upstream values cast to `double` (lossless from float32) |
| `version` | `int` | Overture feature version |
| theme columns | from Arrow types | nullable |

No partition spec, no sort order: FR-02 owns layout. Table and snapshot-summary properties
(FR-01-AC6):

| Key | Example |
| --- | --- |
| `geobench.overture.release` | `2026-11-18.0` |
| `geobench.scale` | `paris` |
| `geobench.clip_bbox` | `[1.44,48.12,3.56,49.24]` |
| `geobench.source_uri` | `s3://overturemaps-us-west-2/release/2026-11-18.0/theme=buildings/type=building/` |
| `geobench.crs` | `EPSG:4326` |
| `geobench.geometry_encoding` | `WKB` |
| `geobench.row_count` | rows committed |
| `geobench.version` | package version of `geobench` |

## SQL contracts
Reader query, one per theme, run by DuckDB with `httpfs` and `spatial` loaded,
`SET s3_region = 'us-west-2'` and `SET preserve_insertion_order = true`:
```sql
SELECT id,
       ST_AsWKB(geometry) AS geometry,
       struct_pack(xmin := bbox.xmin::DOUBLE, ymin := bbox.ymin::DOUBLE,
                   xmax := bbox.xmax::DOUBLE, ymax := bbox.ymax::DOUBLE) AS bbox,
       version,
       {theme.columns}
FROM read_parquet($files, hive_partitioning = false)   -- $files: sorted list from source_files()
WHERE bbox.xmax >= $xmin AND bbox.xmin <= $xmax
  AND bbox.ymax >= $ymin AND bbox.ymin <= $ymax
```
- Intersect test, edges inclusive (FR-01-AC2). The Overture docs example filters on
  `bbox.xmin BETWEEN ...`, which drops features straddling the west and south edges; not used.
- No `ORDER BY`: order comes from the sorted file list plus `preserve_insertion_order`
  (FR-01-AC7), and the fixture test proves it.
- Release probe: `SELECT count(*) FROM glob('{source_root}/release/{release}/theme=buildings/type=building/*')`;
  zero files raises `ReleaseNotFound` (FR-01-AC10).

Downstream contract (agreed with FR-02, PR 2): namespace `<scale>` (`micro`, `paris`,
`france`), tables `buildings`, `places`, `segments`, `division_areas`; FR-02 reads the release
from `geobench.overture.release`.

## Data flow
1. `cli.main` loads `configs/scales.yaml`, validates the scale (FR-01-AC3), opens the Lakekeeper
   REST catalog with the connection settings FR-00 defines, and ensures namespace `<scale>`.
2. `probe_release` checks the release exists at the source root before any catalog write.
3. For each theme: if the table exists, compare `geobench.overture.release` and
   `geobench.clip_bbox`; skip on match, fail on mismatch unless `--replace` (FR-01-AC9).
4. `source_files` lists and sorts the theme's files; `read_theme` returns an Arrow
   `RecordBatchReader` over the reader query.
5. `write_theme` opens `catalog.create_table_transaction(...)` (or a replace transaction), appends
   Arrow chunks of `batch_rows` rows, checks `id` is non-null and unique across chunks (a set of
   seen IDs; FR-01-AC5), sets properties, and commits once (FR-01-AC8). Any exception aborts
   the transaction, so the table never appears.
6. Emit the JSON log line for the theme (FR-01-AC11) and return non-zero if any theme failed.

## Rejected options
- DuckDB `CREATE TABLE ... AS` into the attached Iceberg catalog: one dependency fewer, but one of
  the three engines under test would then write the files all engines read, and DuckDB's Iceberg
  write path is recent. Kept as the fallback if PyIceberg transactions misbehave.
- `overturemaps` Python CLI `download --bbox`: a second reader with its own geometry handling and
  an intermediate GeoParquet copy; DuckDB is already a dependency.
- Filtering by country ISO code: banned (AGENTS.md section 4); also pulls in DOM-TOM.
- Clipping geometries with `ST_Intersection`: changes geometries and breaks parity with upstream
  GERS features.
- `ORDER BY filename, file_row_number`: a full sort of France buildings for no gain over a
  sorted file list with insertion order preserved.
- Keeping every upstream column: several times larger snapshot and a schema that breaks on
  Overture's quarterly breaking-change releases.
- One Iceberg table per scale with a `theme` column: themes have different columns and
  geometry types, and workloads join them as separate tables.

## Sources
- [Overture: Getting data with DuckDB](https://docs.overturemaps.org/getting-data/duckdb), release `2026-11-18.0`: S3 path layout, `s3_region`, `bbox.*` struct fields.
- [Overture release calendar](https://docs.overturemaps.org/release-calendar/): release IDs, 60-day retention, `2026-12-16.0` breaking-change release.
- [Overture schema: place](https://docs.overturemaps.org/schema/reference/places/place), [division_area](https://docs.overturemaps.org/schema/reference/divisions/division_area/), [schema index](https://docs.overturemaps.org/llms-schema.txt) for building columns.
- [PyIceberg API](https://py.iceberg.apache.org/api): `load_catalog` for REST, `create_table`, `append`, transactions and properties. Version pinned by FR-00's lockfile.
- [DuckDB: writing to Iceberg](https://duckdb.org/docs/2.0/core_extensions/iceberg/writing_to_iceberg.html), for the rejected CTAS option.

## Risks
- Overture deletes releases after 60 days → the `<scale>` tables are the durable copy; the
  France run must read `2026-11-18.0` before about 2027-01-17, or re-pin and re-ingest Paris.
- `2026-12-16.0` is a breaking-change release → pin `2026-11-18.0`; the allowlist test catches
  renamed columns if we re-pin.
- Multiple appends inside one `create_table_transaction` may behave differently across
  PyIceberg versions → T4 tests it on the fixture first; fallback is writing Parquet files with
  DuckDB and registering them with `add_files` in one transaction.
- Unique-ID check holds every France building ID in memory → several GB on a 128 GB box is
  acceptable; if not, check uniqueness with a DuckDB `count(DISTINCT id)` pass before writing.
- Country-level `division_areas` (France includes overseas territories) have huge geometries and
  bboxes that intersect every clip → kept on purpose for W2; flagged for FR-16 cost.
- Reading Overture footers from a laptop in Europe is slow (hundreds of files) → acceptable for a
  one-off Paris ingest; the France ingest runs in `us-west-2`.
- Rows stored in upstream order may make L1 file sizes differ from L2/L3 → FR-02 and FR-03 own
  file sizing; this spec leaves PyIceberg's default target file size.
