# FR-00 foundation: design

## Interfaces
```text
pyproject.toml          # project "geobench", requires-python ">=3.12,<3.13", src layout, uv build backend
.python-version         # 3.12
uv.lock                 # committed; CI and `just setup` use `uv sync --locked`
justfile                # canonical commands (below)
.sqlfluff               # dialect = duckdb, templater = jinja
configs/scales.yaml     # FR-00: top-level release + micro scale (bbox); FR-01 adds source_root, s3_region, ingest.batch_rows, micro.source_root and the paris, france scales
src/geobench/__init__.py
src/geobench/catalog/bootstrap.py
src/geobench/devtools/spec_check.py
src/geobench/devtools/make_fixture.py
tests/conftest.py
tests/fixtures/micro/release/<release>/theme=<theme>/type=<type>/part-0.parquet  # buildings/building, places/place, transportation/segment, divisions/division_area
tests/fixtures/micro/manifest.json
tests/fixtures/micro/NOTICE.md
.github/workflows/ci.yml
```

### Dependencies (FR-00 only)
- Runtime: `pyarrow`, `pyiceberg[pyarrow,s3fs]` (smoke test), `duckdb` (fixture builder; reads Overture with `httpfs` + `spatial`), `pyyaml`.
- Dev group: `pytest`, `ruff`, `mypy`, `sqlfluff`, `types-PyYAML`.
- Engine packages (`apache-sedona[db]`, `pyspark`) arrive with FR-15.

### justfile recipes
| Recipe | Runs |
| --- | --- |
| `default` | `just --list` |
| `setup` | `uv sync --locked` |
| `up` / `down` | `docker compose up -d --wait` / `docker compose down` |
| `bootstrap-catalog` | `uv run python -m geobench.catalog.bootstrap` |
| `lint` | `ruff check`, `ruff format --check`, `mypy --strict src`, `sqlfluff lint src/geobench/workloads` (skips cleanly while the folder has no `.sql`) |
| `fmt` | `ruff format`, `ruff check --fix` |
| `test-unit` | `pytest -m "not integration"` |
| `test` | `pytest` (unit + integration; integration needs `just up` and `just bootstrap-catalog`) |
| `spec-check` | `uv run python -m geobench.devtools.spec_check` |
| `fixture` | `uv run python -m geobench.devtools.make_fixture` (local only, reads public Overture S3) |

### `geobench.catalog.bootstrap`
```python
def wait_healthy(base_url: str, timeout_s: float = 60.0) -> None: ...      # GET {base}/health; raises CatalogUnavailable
def ensure_bootstrapped(base_url: str) -> bool: ...                         # GET /management/v1/info; POST /management/v1/bootstrap {"accept-terms-of-use": true} if not; returns True if it bootstrapped
def ensure_warehouse(base_url: str, spec: WarehouseSpec) -> bool: ...       # GET /management/v1/warehouse; POST only if name absent; returns True if created
def main(argv: list[str] | None = None) -> int: ...
```
- Config from env with local defaults: `LAKEKEEPER_URL=http://localhost:8181`, `GEOBENCH_WAREHOUSE=geo-bench`, `S3_ENDPOINT=http://minio:9000`, `S3_BUCKET=geo-bench`, `S3_ACCESS_KEY_ID` / `S3_SECRET_ACCESS_KEY` (default `minioadmin` locally only). The warehouse body is the one already documented in `docker-compose.yml`.
- Standard library `urllib` only, so the command works before any engine dependency.
- `CatalogUnavailable` → exit 2 with `Lakekeeper not reachable at <url>/health after 60 s. Run 'just up' first.`

### `geobench.devtools.spec_check`
```python
def approved_specs(index_md: Path) -> list[SpecRow]: ...                 # rows with status Approved | Building | In review | Done
def spec_acs(spec_dir: Path) -> set[str]: ...                            # regex r"\b(?:FR|NFR)-\d{2}-AC\d+\b" over the AC table of requirements.md
def tested_acs(tests_dir: Path) -> dict[str, list[str]]: ...             # AST scan for pytest.mark.ac("...") on functions, classes and pytestmark
def main(argv: list[str] | None = None) -> int: ...                      # 0 OK, 1 uncovered or unknown IDs (both listed)
```
- Spec folder resolved by ID prefix: `specs/<ID>-*/`.

### Micro-fixture
- Area: a Paris neighbourhood inside the future Paris bbox, default `[2.350, 48.853, 2.370, 48.866]` (Le Marais / République), stored as `scales.micro.bbox` in `configs/scales.yaml`.
- Release: top-level `release` in `configs/scales.yaml` (format `yyyy-mm-dd.x`; pinned to `2026-11-18.0`), shared with FR-01 so the fixture and Paris come from the same release.
- Layout mirrors Overture, `release/<release>/theme=<theme>/type=<type>/*.parquet`, so FR-01's reader runs unchanged on the fixture by pointing `micro.source_root` at `tests/fixtures/micro`.
- Row quotas (total ≤ 10,000): buildings ≤ 6,000, segments ≤ 2,500, places ≤ 1,400, division areas ≤ 100. Each theme is selected by `bbox` intersection, then `ORDER BY id LIMIT <quota>` for determinism. Division areas keep every subtype, the France country and Île-de-France region polygons included (unclipped, so W2 containment stays correct).
- Geometry stays the upstream GeoParquet `geometry` column with its `geo` file metadata (written by DuckDB `COPY ... (FORMAT parquet)` from the spatial `GEOMETRY` type); FR-01 converts it with `ST_AsWKB`.
- Columns (agreed with FR-01), besides `id, geometry, bbox, version`:
  - buildings/building: `subtype, class, height, num_floors, is_underground, names`
  - places/place: `basic_category, confidence, operating_status, names`
  - transportation/segment: `subtype, class, names`
  - divisions/division_area: `subtype, class, division_id, country, region, admin_level, is_land, is_territorial, names`
- `manifest.json`:
```json
{"release": "<yyyy-mm-dd.x>", "bbox": [xmin, ymin, xmax, ymax], "crs": "EPSG:4326",
 "builder_version": "<geobench version>", "duckdb_version": "<x.y.z>",
 "files": {"release/<release>/theme=buildings/type=building/part-0.parquet": {"rows": 0, "sha256": "<hex>"}, "...": {}}}
```

### CI (`.github/workflows/ci.yml`)
- Triggers: `pull_request` to `main`, `push` to `main`. `permissions: contents: read`. `concurrency` cancels superseded runs on the same ref.
- Job `checks` (ubuntu-latest, `timeout-minutes: 15`): checkout → `astral-sh/setup-uv` (cache on) → `extractions/setup-just` → `just setup` → `just lint` → `just spec-check` → `just up` → `just bootstrap-catalog` → `just test` → `docker compose logs` on failure → `just down`.
- Every `uses:` pinned to a full commit SHA with the version tag as a comment.

### Compose pins
- `quay.io/lakekeeper/catalog:v0.15.3@sha256:<digest>` for both `lakekeeper` and `lakekeeper-migrate` (replacing `latest-main`).
- `postgres:16.<patch>-alpine@sha256:<digest>`, and the existing MinIO and `mc` release tags gain their digests.
- Digests are resolved by the builder at build time and recorded in `docs/decisions.md`.

## SQL contracts
None. FR-00 lints SQL but ships none; `.sqlfluff` sets `dialect = duckdb` as the default, which FR-16 may override per folder for Spark SQL.

## Data flow
1. `just setup` installs the locked environment.
2. `just up` starts Postgres, MinIO (bucket `geo-bench`) and Lakekeeper; `just bootstrap-catalog` bootstraps and creates the warehouse idempotently.
3. `just fixture` (Tacio or an agent on a laptop, never CI) reads the pinned release from `s3://overturemaps-us-west-2/release/<release>/theme=<theme>/type=<type>/*.parquet` with DuckDB (anonymous, region `us-west-2`), clips by bbox, applies quotas, writes Parquet and `manifest.json`.
4. `just test-unit` checks the fixture against its manifest and runs unit tests; `just test` adds the PyIceberg smoke test against the stack.
5. `just spec-check` reads INDEX, the approved specs' ACs and the test markers.
6. CI runs steps 1, 2, 4 and 5 on every PR and push to `main`.

## Rejected options
- Make: the repo uses `just` (AGENTS.md, decisions 2026-12-14).
- Poetry or pip-tools: `uv` gives one fast lockfile and a first-party GitHub Action with caching.
- Python 3.13: chosen 3.12 because it is the safest common version for pyspark, `apache-sedona` and pyiceberg wheels in FR-15; revisit then.
- Downloading the fixture in CI: makes PR CI depend on Overture S3 and on a release that can be pruned; the committed fixture is deterministic and offline.
- Synthetic fixture: would not exercise real Overture schema, GERS IDs or skew.
- Pre-converting the fixture to WKB + `bbox`: FR-01 would need a second code path for CI; keeping upstream form lets FR-01 test its real ingest on the fixture.
- `spec-check` via `pytest --collect-only`: imports every test module and its heavy engine dependencies; a static AST scan is fast and needs no engine imports.
- Lakekeeper `latest-main`: unpinned, violates NFR-01.
- Action version tags (`@v3`) instead of SHAs: tags are mutable; a SHA with a tag comment is reviewable and Dependabot can bump it.

## Sources
- [Lakekeeper release notes](https://docs.lakekeeper.io/about/release-notes/), v0.15.3 (2026-12-11)
- [Lakekeeper API overview](https://docs.lakekeeper.io/docs/nightly/api-overview) (management API under `/management/v1/`; exact routes to confirm in the v0.15.3 Swagger UI)
- [Overture: accessing the data in the cloud](https://docs.overturemaps.org/getting-data/cloud-sources/) (S3 path layout, release ID format)
- [PyIceberg API](https://py.iceberg.apache.org/api) (`load_catalog`, `create_table`, `append`, `drop_table`)
- [just: GitHub Actions](https://just.systems/man/en/github-actions.html) (`extractions/setup-just@v3`)
- [setup-uv README](https://gitea.psi.ch/actions/setup-uv/raw/tag/v10.0.0/README.md) (mirror of `astral-sh/setup-uv`; `enable-cache`, `python-version`)

## Risks
- Lakekeeper management routes or bootstrap responses differ in v0.15.3 → T4 confirms them against the running Swagger UI before coding, and the unit tests mock the confirmed responses.
- The fixture's Overture release is later removed from S3 → the fixture is committed, so CI is unaffected; only regeneration needs a live release.
- DuckDB Parquet output is not byte-identical across versions → AC10 compares row counts and `id` sets, not file hashes; the manifest hash only guards the committed files.
- Docker in CI is slow to start Lakekeeper → `docker compose up --wait` with healthchecks and a 15-minute job cap; logs dumped on failure.
- `latest-main` features used by the current compose disappear in v0.15.3 → T3 runs `just up` + `just bootstrap-catalog` locally with the pinned images before merge.
