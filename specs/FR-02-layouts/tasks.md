# FR-02 layouts: tasks

One task is one PR. Each task names the test that proves it and the ACs it covers.
Integration tests run on the 10k-row micro-fixture against the local Docker stack (FR-00).

- [ ] T1 `configs/layouts.yaml`, pydantic loader, validation and config hash -> tests/unit/test_layouts_config.py::test_invalid_config_names_offending_key (covers FR-02-AC9)
- [ ] T2 Source resolution, snapshot pinning, table naming, lineage properties, skip/fail/`--replace` logic -> tests/integration/test_layouts_lineage.py::test_existing_table_skip_fail_replace (covers FR-02-AC1, FR-02-AC2, FR-02-AC8, FR-02-AC10, FR-02-AC11, FR-02-AC12)
- [ ] T3 L1 writer (upstream order, batched append) and the parity checks in `layouts.checks` -> tests/integration/test_layouts_l1.py::test_l1_upstream_order_and_parity (covers FR-02-AC3, FR-02-AC4, FR-02-AC5, FR-02-AC13)
- [ ] T4 L2 writer (`ST_Hilbert` order over the scale bbox) -> tests/integration/test_layouts_l2.py::test_l2_hilbert_monotonic_and_disjoint (covers FR-02-AC3, FR-02-AC6)
- [ ] T5 L3 writer (`h3_cell` column, `identity(h3_cell)` partition, Hilbert within files) -> tests/integration/test_layouts_l3.py::test_l3_h3_partition_and_order (covers FR-02-AC3, FR-02-AC7)
- [ ] T6 CLI, `just build-layouts <scale>` recipe, JSON log line, end-to-end fixture build in CI -> tests/integration/test_build_layouts_cli.py::test_fixture_build_all_layouts (covers FR-02-AC1, FR-02-AC14, FR-02-AC15)
