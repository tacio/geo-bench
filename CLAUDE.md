# geo-bench

@AGENTS.md

## Working here with Claude Code
- Requirements: [BRD.md](BRD.md) (v2.1). Spec status: [specs/INDEX.md](specs/INDEX.md).
- One spec = one project thread = one branch `feat/<ID>-<slug>`; one task from `tasks.md` = one PR.
- Subagents live in `.claude/agents/`; each preloads the `geo-bench-guardrails` skill.
- The task runner is `just` (`just --list`). Never add a Makefile.
- `.claude/hooks/guard.sh` blocks cloud writes (`pulumi up/destroy`, `aws` writes) and edits under `results/`. If it blocks you, stop and ask Tacio; never work around it.

## Logs
- `docs/decisions.md`: one dated line per judgement call, newest first, in the same PR.
- `docs/adr/`: one ADR per major decision (copy `0000-template.md`).
- `docs/cost-log.md`: every AWS run, preview estimate first, actual spend after.

## Definition of done
- Code spec task: `just lint` and `just test` green, `just spec-check` green, verifier verdict PASS, INDEX row updated, decisions logged.
- Infra task: `just infra-preview` green with the policy pack, cost estimate added to `docs/cost-log.md`, verifier PASS. Tacio runs `pulumi up`.
- Docs task: every number comes from `results/` through `just report`; no hand-typed metrics.
