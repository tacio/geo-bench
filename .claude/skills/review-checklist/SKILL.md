---
name: review-checklist
description: What the geo-bench verifier checks on a PR, by review tier, and how it reports PASS, FIX or BLOCK. Preloaded into the verifier agent.
---

# Verifier checklist

Verdicts:
- **BLOCK**: a guardrail broken, a number typed by hand, results edited, a cloud write, or the
  spec is not Approved. Tacio must look before anything else happens.
- **FIX**: an AC without a passing test, a contract broken, a failing check, scope creep.
  Goes back to the builder.
- **PASS**: everything below holds, or the gaps are listed as "could not verify".

## Every PR
1. Title is `<type>(<ID>): ...` and the spec is `Approved` or `Building` in `specs/INDEX.md`.
2. The diff stays inside the task named in the PR; extra changes are FIX.
3. Every AC the PR claims has a test marked `@pytest.mark.ac(...)` that asserts the AC's
   outcome, not just that code runs. `just spec-check` is green.
4. `just lint` and `just test` are green on your machine.
5. No file under `results/` changed except through a harness run recorded in the PR.
6. No hand-typed benchmark number in README, docs or `web/`.
7. No secrets, no W2 joined data, no Makefile.
8. Judgement calls are in `docs/decisions.md`.

## High tier (engines, workloads, runner, validator, infra)
9. Geometry for W3 and W4 is projected to `EPSG:2154` before distance or area; no degrees in
   `ST_DWithin` / `ST_Buffer`.
10. France clipping uses bbox `[-5.5, 41.0, 10.0, 51.5]`, never ISO `FR`.
11. SedonaDB uses `plan_files()` and logs files read and pruned; no `to_arrow()` on full tables.
12. Each workload saves `EXPLAIN` and asserts its expected operators.
13. Results are deterministic: seeded parameters, `ORDER BY dist, id` tie-breakers, `1e-4` tolerance.
14. OOM and timeout become a status, not a crash.
15. Infra: the policy pack passes, Spot only, `shutdown -h +180`, 7-day lifecycle, Budgets alerts,
    no forbidden services, security group locked to the operator IP.

Report: verdict on line 1, then `file:line - finding - checklist item`, then "Could not verify: ...".
