# FR-01 ingest: tasks

One task is one PR. Each task names the test that proves it and the ACs it covers.
Prerequisite from FR-00: `configs/scales.yaml` with `release` and the `micro` scale, the
10k-row fixture laid out as Overture's `release/<id>/theme=<theme>/type=<type>/*.parquet`
with upstream geometry and the allowlisted columns, the local Lakekeeper stack with
`just bootstrap-catalog`, and a pytest fixture that yields a catalog.

- [ ] T1 add `paris`, `france`, `source_root` and `ingest.batch_rows` to `configs/scales.yaml`, and the `ingest/config.py` loader with validation (release ID format, bbox order, France bbox, no ISO filters) -> tests/ingest/test_config.py::test_scales_config (covers FR-01-AC3)
- [ ] T2 `ingest/themes.py` allowlist and `ingest/overture.py` reader (sorted files, intersect filter, WKB, upstream order) on the fixture -> tests/ingest/test_overture_reader.py::test_reader_fixture (covers FR-01-AC2, FR-01-AC4, FR-01-AC7, FR-01-AC12)
- [ ] T3 `probe_release` fails fast on a missing release -> tests/ingest/test_overture_reader.py::test_missing_release (covers FR-01-AC10)
- [ ] T4 `ingest/iceberg_writer.py`: schema, `id` identifier field, chunked appends in one transaction, properties, abort on failure -> tests/ingest/test_iceberg_writer.py::test_write_theme (covers FR-01-AC4, FR-01-AC5, FR-01-AC6, FR-01-AC8)
- [ ] T5 `ingest/cli.py`, `just ingest <scale>`, skip / mismatch / `--replace`, JSON log lines, end-to-end on the fixture -> tests/ingest/test_cli.py::test_ingest_fixture_end_to_end (covers FR-01-AC1, FR-01-AC9, FR-01-AC11, FR-01-AC12)

After T5 merges, Tacio runs `just ingest paris` locally ($0) and records the release ID and row
counts it logs in `docs/decisions.md`. `just ingest france` runs on the Spot box on Day 5.
