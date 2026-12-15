# FR-00 foundation: requirements

Status: Draft · BRD row: none of its own; implements the foundation parts of NFR-01 and NFR-06, quoted below · Tier: Standard · Depends on: none

> NFR-01 Reproducibility: Pinned versions (lockfiles, Docker image tags/digests, Overture release ID); `just bench paris`
>
> NFR-06 Code quality: PR CI runs lint, type checks, unit tests, and a **10k-row micro-fixture** integration test; full Paris integration runs locally/on merge

INDEX row: "foundation: Python project, lockfile, justfile, CI, 10k-row fixture, pinned compose, `just bootstrap-catalog`, `just spec-check`".

## Context
Every later spec builds on the same ground: one locked Python environment, one `justfile` of canonical
commands, a local lakehouse stack whose images never drift, a catalog that bootstraps with one command,
a 10k-row Overture micro-fixture that PR CI can run without touching the network, and a `spec-check`
gate that proves every acceptance criterion has a test. The readers are the builder and verifier agents
(who run these commands on every PR) and Tacio, who reviews PRs and needs CI to be the first line of
defence. FR-00 produces no benchmark numbers.

## User stories
- As a builder agent, I want one `just` command per lifecycle step, so that every spec runs the same way locally and in CI.
- As Tacio, I want PR CI to fail when lint, types, tests or AC coverage fail, so that I review only PRs that already pass the mechanical checks.
- As a reader reproducing the benchmark, I want a fresh clone to install the exact same versions, so that my numbers are comparable to the published ones.

## Acceptance criteria
| ID | Criterion (EARS) |
| --- | --- |
| FR-00-AC1 | WHEN `just setup` runs on a fresh clone, THE project SHALL install from the committed `uv.lock` with `uv sync --locked` on Python 3.12, and `python -c "import geobench"` SHALL exit 0. |
| FR-00-AC2 | IF `pyproject.toml` changes without a matching `uv.lock` update, THEN `just setup` (and CI) SHALL exit non-zero. |
| FR-00-AC3 | THE `justfile` SHALL define the recipes `setup`, `up`, `down`, `bootstrap-catalog`, `lint`, `fmt`, `test`, `test-unit`, `spec-check` and `fixture`, and running `just` with no arguments SHALL print `just --list`. The repository SHALL contain no `Makefile`. |
| FR-00-AC4 | THE `docker-compose.yml` SHALL pin every service image to an explicit version tag plus a `@sha256:` digest; no image reference SHALL use a `latest`, `latest-main` or major-only tag. |
| FR-00-AC5 | WHEN `just up` and then `just bootstrap-catalog` run on an empty stack, THE system SHALL leave Lakekeeper bootstrapped with a warehouse named `geo-bench` backed by the MinIO bucket `geo-bench`, within 120 s. |
| FR-00-AC6 | WHEN `just bootstrap-catalog` runs against an already bootstrapped catalog, THE command SHALL exit 0 and SHALL NOT create a second warehouse. |
| FR-00-AC7 | IF Lakekeeper does not answer its health endpoint within 60 s, THEN `just bootstrap-catalog` SHALL exit non-zero with a message naming the URL it tried and suggesting `just up`. |
| FR-00-AC8 | THE micro-fixture SHALL hold at most 10,000 rows in total across four tables (buildings/building, places/place, transportation/segment, divisions/division_area) under `tests/fixtures/micro/`, laid out like Overture as `release/<release>/theme=<theme>/type=<type>/*.parquet`, each row's `bbox` intersecting the fixture bbox, keeping the upstream GeoParquet `geometry` column (EPSG:4326, `geo` metadata intact), the `bbox` struct (`xmin`, `ymin`, `xmax`, `ymax`) and the upstream columns listed in design.md. |
| FR-00-AC9 | THE micro-fixture SHALL ship a `manifest.json` recording the Overture release ID, the fixture bbox, the row count and the SHA-256 of each file, and `just test-unit` SHALL fail if any committed file does not match its manifest entry. |
| FR-00-AC10 | WHEN the fixture builder runs twice on the same input Parquet, THE two outputs SHALL have identical row counts and identical sorted `id` sets. |
| FR-00-AC11 | THE micro-fixture SHALL contain no Places × Divisions joined table, and `tests/fixtures/micro/NOTICE.md` SHALL carry the Overture attribution for ODbL, CDLA Permissive 2.0, Apache 2.0 and CC0-1.0 (NFR-08). |
| FR-00-AC12 | WHEN `just lint` runs, THE system SHALL run `ruff check`, `ruff format --check`, `mypy --strict` on `src/` and `sqlfluff lint` on `src/geobench/workloads/`, and SHALL exit non-zero if any of them fails. |
| FR-00-AC13 | THE pytest configuration SHALL register the `ac` and `integration` markers and run with `--strict-markers`, so a mistyped marker fails collection. |
| FR-00-AC14 | WHEN a spec's status in `specs/INDEX.md` is `Approved`, `Building`, `In review` or `Done`, and one of its acceptance criteria has no test marked `@pytest.mark.ac("<AC-ID>")`, THEN `just spec-check` SHALL exit non-zero and list every uncovered AC ID. |
| FR-00-AC15 | IF a test is marked with an AC ID that does not appear in any spec's `requirements.md`, THEN `just spec-check` SHALL exit non-zero and list the unknown ID. |
| FR-00-AC16 | WHILE the local stack is up, THE integration smoke test SHALL write the fixture buildings to a temporary Iceberg table through PyIceberg against Lakekeeper and MinIO, read back the same row count and sorted `id` set, and drop the table. |
| FR-00-AC17 | WHEN a pull request targets `main`, or a commit lands on `main`, THE CI workflow SHALL run `just lint`, `just spec-check` and `just test` (with the compose stack up and bootstrapped) and report a failing status if any of them fails, within a 15-minute job timeout. |
| FR-00-AC18 | THE CI workflow SHALL read no Overture data from the network (it uses only the committed micro-fixture), SHALL never run `just fixture`, and SHALL pin every third-party action to a full commit SHA. |

## Out of scope
- Paris and Metropolitan France extraction, and in `configs/scales.yaml` the `source_root`, `s3_region`, `ingest.batch_rows`, the `micro.source_root` override and the `paris` and `france` scales (FR-01).
- Converting GeoParquet geometry to the stored WKB + `bbox` contract (FR-01 does `ST_AsWKB`; the fixture stays in upstream form so FR-01 runs the same code path on it in CI).
- Building L1–L3 layouts and `configs/layouts.yaml` (FR-02), compaction (FR-03).
- Engine dependencies (DuckDB Spatial, SedonaDB, Sedona on Spark) beyond what the fixture builder and smoke test need (FR-15).
- `just ingest`, `just build-layouts`, `just bench`, `just report` recipes (FR-01, FR-02, FR-04, FR-08 add their own).
- Full Paris integration on merge (added once FR-04 exists; NFR-06 second half).
- Pulumi, `just infra-preview` and the policy pack (NFR-04).
- Branch protection on `main` (a GitHub setting Tacio owns; CI only reports status).

## Open questions
- Fixture licensing: is committing ~10k raw Overture rows (with `NOTICE.md` attribution, no W2 join) acceptable under the ODbL rule in AGENTS.md section 5? The guardrail names raw *or joined W2* data; this draft reads it as "never commit the W2 inputs together or their join". The alternative is to cache the fixture in GitHub Actions and download it at CI time, which breaks AC18's no-network rule.
- Fixture size: "10k-row" read as 10,000 rows in total across the four themes (quotas in design.md). Should it be 10,000 *buildings* plus everything in the same bbox instead?
- Division areas: keep only subtypes below `region` (locality, borough/macrohood, neighborhood, microhood) to keep the fixture small, or include the France country and Île-de-France region polygons too?
- Release pin: FR-01 proposes `2026-11-18.0` (`2026-12-16.0` is a breaking-change release). Confirm, since the fixture is built from the same pin.
