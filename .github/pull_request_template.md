## Spec
<!-- Title must be <type>(<ID>): <summary>, e.g. feat(FR-04): resumable runner -->
Spec: <ID> · Task: T<n> · Tier: High | Standard

## Acceptance criteria covered
- [ ] <ID>-AC<n> → `tests/<path>.py::<test>`

## Agent
Built by: builder | infra-author | docs-writer | human
Verifier verdict: PASS | FIX | BLOCK (link to the review)

## Checks
- [ ] `just lint` and `just test` green
- [ ] `just spec-check` green
- [ ] No file under `results/` edited by hand; no hand-typed benchmark numbers
- [ ] Decisions logged in `docs/decisions.md`
- [ ] Infra only: `just infra-preview` green with the policy pack; estimate in `docs/cost-log.md`
