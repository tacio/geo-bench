---
name: spec-writing
description: How to write a geo-bench spec (requirements.md with EARS acceptance criteria and IDs, design.md, tasks.md linked to tests) from BRD.md. Preloaded into the spec-author agent.
---

# Writing a geo-bench spec

Start from `specs/_templates/`. A spec is three files in `specs/<ID>-<slug>/`.

## requirements.md
- One paragraph of context that quotes the BRD row (FR or NFR) it implements.
- User stories only where they add something: "As a <reader of the results>, I want ..., so that ...".
- Acceptance criteria in EARS form, each with an ID `<ID>-ACn` and one testable outcome:
  - Ubiquitous: `THE <system> SHALL <response>.`
  - Event: `WHEN <trigger>, THE <system> SHALL <response>.`
  - State: `WHILE <state>, THE <system> SHALL <response>.`
  - Unwanted: `IF <condition>, THEN THE <system> SHALL <response>.`
  - Optional: `WHERE <feature>, THE <system> SHALL <response>.`
- Name the number, unit and tolerance (`1e-4`, `~128 MB`, `< 3 s`). "Fast" or "robust" is not testable.
- Out of scope: what this spec does not do, and which spec does.

## design.md
- Interfaces: Python signatures, config keys, table schemas, SQL contracts, results columns.
- Data flow in a few numbered steps.
- Rejected options, one line each with the reason. Big ones become an ADR.
- Sources: the docs pages you used for any engine or library API, with the version.
- Risks and open questions.

## tasks.md
- An ordered checklist. Each task is one PR, small enough to review in 15 minutes.
- Format: `- [ ] T3 <what> -> tests/<path>.py::<test_name> (covers <ID>-AC2, <ID>-AC4)`.
- Every AC is covered by at least one task. The first task of a code spec is usually the
  fixture or interface the others need.

## Review tier
- High: anything under `runner/`, `validator/`, `workloads/`, `engines/`, `infra/`.
- Standard: everything else. Put the tier in the INDEX row.
