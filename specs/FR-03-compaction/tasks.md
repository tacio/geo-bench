# FR-03 compaction: tasks

One task is one PR. Each task names the test that proves it and the ACs it covers.
Tests run on the 10k-row fixture against local Lakekeeper + MinIO with a small target
(`target_file_size_bytes: 65536`) so each fixture table compacts into several files.
T2 needs FR-02's stored `hilbert_key` column and table sort order (decided 2026-12-15).

- [ ] T1 `compaction` block in `configs/layouts.yaml`, `CompactionConfig` loader, L1 refusal -> tests/ingest/test_compact.py::test_l1_is_never_compacted (covers FR-03-AC2)
- [ ] T2 `compact_table` through Spark `rewrite_data_files` (sort on `hilbert_key`), one commit per table, JSON log record, rerun as a no-op -> tests/ingest/test_compact.py::test_compaction_commits_one_snapshot, tests/ingest/test_compact.py::test_second_run_is_noop, tests/ingest/test_compact.py::test_log_record_fields (covers FR-03-AC1, FR-03-AC9)
- [ ] T3 Size band and Hilbert order on the compacted fixture tables -> tests/ingest/test_compact.py::test_file_sizes_within_band, tests/ingest/test_compact.py::test_files_ordered_by_hilbert_key (covers FR-03-AC3, FR-03-AC5)
- [ ] T4 Row-count and GERS `id` digest check, rollback and `integrity_error` status -> tests/ingest/test_compact.py::test_rows_and_ids_unchanged, tests/ingest/test_compact.py::test_integrity_mismatch_rolls_back (covers FR-03-AC4, FR-03-AC6)
- [ ] T5 `collect_layout_files` and `layout_files.parquet` from `inspect.files()` for L1–L3 -> tests/ingest/test_layout_stats.py::test_layout_files_one_row_per_data_file, tests/ingest/test_layout_stats.py::test_export_has_no_feature_columns (covers FR-03-AC7, FR-03-AC10)
- [ ] T6 `summarize`, `layout_summary.json`, and the `just compact <scale>` and `just layout-stats <scale>` recipes -> tests/ingest/test_layout_stats.py::test_summary_matches_file_rows (covers FR-03-AC8)
