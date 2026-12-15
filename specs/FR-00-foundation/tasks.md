# FR-00 foundation: tasks

One task is one PR. Each task names the test that proves it and the ACs it covers.

- [ ] T1 Python project: `pyproject.toml`, `.python-version`, `uv.lock`, `src/geobench/` package, ruff, mypy and pytest config with `ac` and `integration` markers and `--strict-markers` -> tests/unit/test_project.py::test_package_imports, tests/unit/test_project.py::test_lock_is_current, tests/unit/test_project.py::test_strict_markers_registered (covers FR-00-AC1, FR-00-AC2, FR-00-AC13)
- [ ] T2 `justfile` with every FR-00 recipe, `.sqlfluff`, `just lint` wiring -> tests/unit/test_justfile.py::test_recipes_present, tests/unit/test_justfile.py::test_no_makefile, tests/unit/test_justfile.py::test_lint_runs_all_tools (covers FR-00-AC3, FR-00-AC12)
- [ ] T3 Pin every compose image to tag + digest; verify `just up` locally -> tests/unit/test_compose.py::test_images_pinned (covers FR-00-AC4)
- [ ] T4 `geobench.catalog.bootstrap` and `just bootstrap-catalog` -> tests/unit/test_bootstrap.py::test_idempotent_warehouse, tests/unit/test_bootstrap.py::test_unreachable_message, tests/integration/test_bootstrap_live.py::test_bootstrap_creates_warehouse (covers FR-00-AC5, FR-00-AC6, FR-00-AC7)
- [ ] T5 `geobench.devtools.spec_check` and `just spec-check` -> tests/unit/test_spec_check.py::test_uncovered_acs_fail, tests/unit/test_spec_check.py::test_unknown_ac_fails, tests/unit/test_spec_check.py::test_draft_specs_ignored (covers FR-00-AC14, FR-00-AC15)
- [ ] T6 Fixture builder, `configs/scales.yaml` (`release` + `micro`), `just fixture`, committed fixture, `manifest.json`, `NOTICE.md` -> tests/unit/test_fixture.py::test_fixture_bounds_and_schema, tests/unit/test_fixture.py::test_manifest_matches_files, tests/unit/test_fixture.py::test_builder_deterministic, tests/unit/test_fixture.py::test_no_w2_join_and_notice (covers FR-00-AC8, FR-00-AC9, FR-00-AC10, FR-00-AC11)
- [ ] T7 PyIceberg smoke test against the local stack -> tests/integration/test_iceberg_smoke.py::test_roundtrip_fixture_buildings (covers FR-00-AC16)
- [ ] T8 CI workflow `.github/workflows/ci.yml` -> tests/unit/test_ci_workflow.py::test_ci_runs_checks_on_pr_and_main, tests/unit/test_ci_workflow.py::test_ci_offline_and_pinned (covers FR-00-AC17, FR-00-AC18)
