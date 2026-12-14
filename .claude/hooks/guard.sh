#!/usr/bin/env bash
# PreToolUse guard for geo-bench (AGENTS.md section 5).
# Blocks paid or destructive cloud commands and any write under results/.
# Exit 2 = block; the message on stderr is shown to the agent.
exec python3 -I -c '
import json, os, re, sys

event = json.load(sys.stdin)
tool = event.get("tool_name", "")
inp = event.get("tool_input", {}) or {}
root = os.path.realpath(os.environ.get("CLAUDE_PROJECT_DIR", os.getcwd()))

def block(why):
    print(f"geo-bench guard: {why}. Agents never do this; ask Tacio (AGENTS.md section 5).", file=sys.stderr)
    sys.exit(2)

if tool == "Bash":
    cmd = inp.get("command", "")
    rules = [
        (r"\bpulumi\s+(up|update|destroy|refresh|import|cancel|state|stack\s+rm)\b",
         "only `pulumi preview` is allowed; Tacio runs up/destroy"),
        (r"\bpulumi\s+login\b(?![^;&|]*(--local|file://))",
         "Pulumi state uses the local file backend (`pulumi login --local`)"),
        (r"\b(tofu|terraform)\b", "this repo uses Pulumi, not OpenTofu or Terraform"),
        (r"(>>?|\btee\b(\s+-a)?)\s*[\"\x27]?(\./)?results/", "results/ is written only by the harness"),
        (r"\b(rm|mv|cp|truncate|touch)\b[^;&|]*(^|[\s\"\x27/])results/", "results/ is written only by the harness"),
        (r"\bsed\s+(-\w*i|--in-place)[^;&|]*results/", "results/ is written only by the harness"),
    ]
    for pattern, why in rules:
        if re.search(pattern, cmd):
            block(why)
    # aws CLI: read-only verbs only (describe, list, get, ls, sts get-caller-identity).
    for m in re.finditer(r"\baws\s+((?:--?[\w-]+(?:[ =]\S+)?\s+)*)([\w-]+)\s+([\w-]+)", cmd):
        service, verb = m.group(2), m.group(3)
        if service == "s3" and verb == "ls":
            continue
        if re.match(r"(describe|list|get)(-|$)", verb):
            continue
        block(f"`aws {service} {verb}` is not a read-only AWS call")
else:
    path = inp.get("file_path") or inp.get("notebook_path") or ""
    if path:
        full = os.path.realpath(os.path.join(root, path))
        rel = os.path.relpath(full, root)
        if rel == "results" or rel.startswith("results" + os.sep):
            block(f"{rel} is under results/, which only the harness writes")
sys.exit(0)
'
