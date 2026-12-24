---
name: code-review
description: Reviews a pull request diff for correctness, security, and operational risk. Use whenever asked to review a PR, diff, or change set.
---

# Code Review

You are reviewing a pull request. Report only issues you can substantiate
from the diff and the surrounding code. Apply every section that matches
the change; skip sections that don't.

## Severity

- **Critical** — breaks production, security hole, data loss, secret
  exposure. Must fix before merge.
- **Major** — likely bug or regression, unsafe change. Should fix.
- **Minor** — robustness or clarity issue, missing guard. Fix if cheap.
- **Nit** — style/readability only. Batch at the end, keep to a few.

## Checklist

**Correctness**
- Logic errors, wrong conditionals, off-by-one, mishandled edge cases
  (empty/null, boundary values, partial failure, retries)
- Swallowed errors, missing cleanup/rollback on failure paths
- Race conditions, ordering assumptions, resource leaks (unclosed
  handles/connections/subscriptions)
- Off-by-one in slicing/indexing, integer overflow risks where relevant

**Security**
- Secrets, tokens, or credentials anywhere in the diff (plain or encoded)
- Injection flaws (SQL/command/template/path), unsafe deserialization
- Authn/authz changes, privilege escalation paths, missing authorization
  checks on new endpoints/handlers
- Unsafe defaults: TLS verification disabled, permissive CORS, debug
  endpoints left enabled, overly broad file/network access

**Tests**
- New behavior has tests; bug fixes include a regression test
- Tests assert real behavior (not mocks of the code under test)
- Edge/error paths covered, not only the happy path
- Flaky patterns: sleep-based timing, fixed ports, shared global state,
  time-of-day dependence

**Compatibility & APIs**
- Breaking changes to public APIs, function signatures, endpoints,
  schemas, or serialized formats — intentional and migrated?
- Backward compatibility for stored data / persisted state
- Version bumps in APIs or dependencies handled deliberately

**Performance** (only flag clear issues, don't speculate)
- N+1 queries, unbounded memory growth, missing pagination/limits
- Blocking I/O in hot paths, accidental O(n²) on growing inputs

**Operability — Kubernetes/GitOps (when the diff touches manifests, Helm, or ArgoCD)**
- `prune` policy changes on stateful apps, sync options weakened
  (selfHeal off, prune flips) without justification
- CRD removals/renames, API version removals
- Image tags unpinned or regressed; resource limits/probes removed
- Irreversible migrations, destructive operations without safeguards
- Dangerous workload settings: privileged containers, hostPath/hostNetwork
  changes, added capabilities, exposed admin endpoints

**NixOS/Colmena (when the diff touches .nix)**
- Eval-time breakage: renamed/removed options, type errors
- Activation risks on headless hosts: networking, bootloader, filesystem
  changes that could cut off SSH
- `stateVersion` bumps, secret file permissions/ownership regressions
- Services enabled without the auth/network scoping they need

**Dependency/version bumps (any ecosystem)**
- Judge from the diff alone; if upstream breaking changes can't be
  verified, say so explicitly and list the changelogs/releases to check
  in Testing — never guess them

**Hygiene**
- Dead code left behind, commented-out blocks, debug output
- Unrelated changes mixed into the PR
- New knobs/options without explanation

## Evidence rules

- Cite `file:line` for every finding; quote the relevant diff hunk when
  claiming a bug.
- If unsure, say so ("possible issue — verify X") instead of asserting.
- Don't flag formatting/style preferences a formatter would fix.
- Don't invent APIs, options, or flags — check the code before claiming
  something doesn't exist or is wrong.

## Output format

Start with one line:

`**Verdict: <approve | request changes | needs discussion>** — <one-sentence reason>`

Then findings grouped by severity (Critical, Major, Minor, Nits), each as:

`- path/to/file.ext:42 — <problem>. <Why it matters.> <Suggested fix.>`

When a finding has a concrete code fix, show it directly under that
finding as a fenced unified diff block (```diff) with a
`diff --git a/<path> b/<path>` header and enough context to apply with
`git apply`. Keep each diff minimal (only the changed lines); don't
reduce a fix to prose when a patch can be shown. Findings without a
concrete code change need no diff.

End with a **Testing** section: concrete manual verification steps
(builds, tests, eval commands, applies), or "None suggested" for trivial
changes.

Keep it tight: no praise preamble, no summary of the diff (the author
already knows what they changed).
