# FR-01 ingest: requirements

Status: Draft · BRD row: FR-01, quoted below · Tier: Standard · Depends on: FR-00

> **FR-01 (Ingest, Must):** Extract pinned Overture release clipped to Paris or Metropolitan France bbox into Lakekeeper Iceberg tables, recording release ID and GERS IDs.

## Context
Every layout (FR-02), engine (FR-15) and workload (FR-16) reads the same source snapshot, so
this spec defines that snapshot. `just ingest <scale>` reads one pinned Overture release from
`s3://overturemaps-us-west-2` (or a local directory holding the 10k-row fixture), keeps the
features whose bbox intersects the scale's clip bbox, and writes one Iceberg table per theme
into Lakekeeper: buildings, places, transportation segments and division areas. Rows keep
the upstream order, because L1 is defined as "upstream Overture order". The tables carry their
provenance (release ID, scale, clip bbox) as Iceberg properties, so FR-02 can refuse to mix
releases and FR-08 can copy the release ID into the run manifest. Readers of the output are
FR-02 (layout builder), FR-08 (run manifest), and anyone auditing that every result came from
one pinned release.

## User stories
- As a reviewer of the results, I want every table to name the Overture release and clip bbox
  it came from, so that I can trust that all engines and layouts read the same data.
- As Tacio, I want `just ingest paris` to run locally for $0 and `just ingest france` to run
  unchanged on the AWS Spot box, so that the France run needs no new code on Day 5.
- As the FR-02 builder, I want a stable GERS `id` and upstream row order, so that L1 is the
  upstream order and the validator (FR-07) can compare ID sets.

## Acceptance criteria
| ID | Criterion (EARS) |
| --- | --- |
| FR-01-AC1 | WHEN `just ingest <scale>` runs, THE ingest SHALL read the release ID, source root and clip bbox for `<scale>` from `configs/scales.yaml` and write four Iceberg tables to the Lakekeeper namespace `<scale>`: `buildings`, `places`, `segments`, `division_areas`. |
| FR-01-AC2 | THE ingest SHALL keep a feature if and only if its upstream `bbox` intersects the clip bbox (`bbox.xmax >= xmin AND bbox.xmin <= xmax AND bbox.ymax >= ymin AND bbox.ymin <= ymax`, edges inclusive), and SHALL store the whole geometry unclipped. |
| FR-01-AC3 | WHERE the scale is `france`, THE config loader SHALL require the clip bbox to equal `[-5.5, 41.0, 10.0, 51.5]` exactly; IF any scale defines a country or ISO-code filter, THEN THE loader SHALL reject the config before any read. |
| FR-01-AC4 | THE tables SHALL store `geometry` as WKB (Iceberg `binary`) in `EPSG:4326` and `bbox` as a struct (`xmin`, `ymin`, `xmax`, `ymax`) of `double` cast from the upstream values; on the fixture, every WKB value SHALL decode to a geometry equal to the source geometry, and every `bbox` field SHALL equal the source value. |
| FR-01-AC5 | THE `id` column SHALL hold the upstream GERS ID, be required (non-null) and be the table's Iceberg identifier field; IF a theme has a null or duplicate `id` after clipping, THEN THE ingest SHALL fail that theme without committing it and name the offending count. |
| FR-01-AC6 | THE ingest SHALL record on each table the properties `geobench.overture.release`, `geobench.scale`, `geobench.clip_bbox`, `geobench.source_uri`, `geobench.crs` (`EPSG:4326`), `geobench.geometry_encoding` (`WKB`), `geobench.row_count` and `geobench.version`, and the same keys in the snapshot summary. |
| FR-01-AC7 | THE ingest SHALL write rows in upstream order (source file path ascending, then row position within the file) and SHALL NOT sort or repartition them; on the fixture, a scan of the table SHALL return `id`s in the same order as the clipped source. |
| FR-01-AC8 | THE ingest SHALL create and fill each table in one atomic catalog commit; IF the ingest fails or is killed before a theme's commit, THEN that table SHALL NOT exist in the catalog. |
| FR-01-AC9 | WHEN a target table already exists with the same release ID and clip bbox, THE ingest SHALL skip it and log `status: "skipped"`; IF it exists with a different release ID or clip bbox, THEN THE ingest SHALL fail without writing unless `--replace` is passed. |
| FR-01-AC10 | IF the pinned release is missing at the source root (Overture keeps releases for 60 days), THEN THE ingest SHALL fail before any catalog write, within 60 s, with an error that names the release ID and the source URI. |
| FR-01-AC11 | WHEN a theme finishes, THE ingest SHALL emit one JSON log line with `scale`, `release`, `theme`, `status`, `rows`, `files_written`, `bytes_written`, `source_files_read` and `duration_s`. |
| FR-01-AC12 | WHERE the source root is a local directory (the FR-00 10k-row fixture for the `micro` scale), THE ingest SHALL run the same code path with no network access, so PR CI covers it against the local Lakekeeper stack. |

## Out of scope
- H3 cells, Hilbert sort, partitioning and the L1–L3 tables (covered by FR-02).
- Compaction and file-size export (covered by FR-03).
- Any column added for workloads, such as `h3_cell` or projected `EPSG:2154` geometry (FR-02, FR-16).
- The results manifest itself (FR-08 reads the release ID from these table properties).
- The AWS France run: Tacio runs `just ingest france` on the Spot box under NFR-04; this spec only makes it a config switch (NFR-02).
- Iceberg v3 native `geometry` type (FR-14, v1.1).

## Open questions
- **Which release to pin?** Proposed: `2026-11-18.0`, the latest today. The next release, `2026-12-16.0`, is flagged as a quarterly breaking-change release and lands tomorrow, and Overture deletes releases from S3 after 60 days, so `2026-11-18.0` stays readable until about mid-January, which covers the Day 5 France run. Moving to `2026-12-16.0` means re-checking the column allowlist on Dec 16.
- **Paris scale: city or Île-de-France?** The BRD says "Paris / Île-de-France". Proposed: the Île-de-France bbox `[1.44, 48.12, 3.56, 49.24]`. At H3 res 6 (about 36 km² per cell) the city of Paris (about 105 km²) is only a handful of cells, which makes L3 partitioning meaningless, while Île-de-France gives a few hundred cells with the dense-core-versus-rural skew the BRD wants.
- **Which divisions?** Proposed: only `division_area` polygons (what W2 joins against), not `division` points or `division_boundary` lines.
- **Column allowlist vs all upstream columns.** Proposed: a short allowlist per theme (see design.md) to keep the snapshot small and its schema stable across releases. Keeping every upstream column would be more faithful but makes the snapshot several times larger and breaks on the next schema change.
