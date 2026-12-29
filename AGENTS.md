<!-- Auto-generated from CLAUDE.md by claude-marketplace/scripts/sync-agents-md.sh — do not edit manually -->

# CLAUDE.md

<!-- @-import: ~/.claude/includes/verification-policy.md -->
## Verification scope — focused runs, full post-merge QA

This is the canonical policy for **when** checks run. Project command catalogs describe **how** to run them; an alias name such as `precommit` or `check.dispatch` does not require its execution. Apply this policy to implementers, reviewers, orchestrators and hooks. Explicit operator requests and concrete task acceptance criteria can require additional checks.

| Work / role | Required verification |
|---|---|
| Docs, roadmap, comments, text-only changes | Validate the changed artifact (for example rmap validation or AGENTS generation); no code suite, coverage or analyzers. |
| Implementation | Format changed code, compile where relevant, and add/run focused tests for the changed behavior and regression. |
| Reviewer | Independently assess the diff and acceptance criteria; run focused checks for affected behavior and relevant integration boundaries. The reviewer remains the acceptance gate. |
| Post-merge audit + QA | On the landed revision, run the full project suite, coverage and applicable analyzers: Dialyzer, Reach, Sobelow, Credo, Doctor, clone detection and language-specific equivalents. Review the integrated surface against roadmap intent and domain invariants. |
| Scheduled (nightly / idle compute) | Project-defined long runs on the target branch: benchmarks compared against a stored baseline, property/fuzz/stress runs. Store results per revision; a regression against the baseline becomes a finding or task. Never a gate. Long runs belong here, not in implementer or reviewer runs. |

- **Commit, push, PR creation, reviewer handoff, branch switch, rebase, merge and `deps.get` are not by themselves reasons to run full QA.** Do not run full-project gates on every small change or every implementer/reviewer run. No project exception, including aave_sim.
- **Choose checks by changed behavior and risk.** Signing, money, authorization, crypto and external-provider changes still require their relevant security, boundary and live integration tests before acceptance. Missing credentials or failed checks are reported honestly, never converted into a green result. Preserve tests and thresholds; change when they run.
- **Depth scales with blast radius.** The acceptance bar is "as confident as if hand-written". Back-office UI gets focused checks; persisted formats, money, authorization, distribution/protocol paths and hot paths get deeper review plus benchmark or fuzz evidence. The task names its blast radius (`task-writing.md` § Blast Radius).
- **Running systems are evidence.** To diagnose, agents may read a staging runtime (remsh, `fly ssh console`, tracing, process/mailbox inspection). Any write or state change on a shared environment needs operator approval; production is read-only unless explicitly authorized.
- **Broaden only for a named reason:** explicit request/acceptance criterion, or concrete evidence that focused checks cannot resolve a cross-module regression. State that reason and run the smallest additional check that resolves it. “To be safe” or an alias name is not a reason.
- **Coverage belongs to full QA.** Keep project thresholds (at least 80% standard / 95% critical unless a documented project baseline applies). Do not demand a whole-module coverage uplift before an unrelated edit. Add meaningful tests for the behavior being changed.
- **Inspect aliases before using them.** If `check.dispatch`, `precommit`, `ci`, a registered hint or an inherited hook bundles full tests/coverage/analyzers, use the explicit scoped commands for the run and report the configuration mismatch. Do not claim the alias became lightweight merely because the instructions changed.
- **Reuse evidence for the same revision and scope.** Capture command output once; do not rerun solely for readable logs or to repeat a passed check. A reviewer supplies independent judgment and relevant verification, not an automatic full-suite repetition.
- **Full QA is a separate, nonblocking post-merge audit responsibility.** Record revision/range, commands, results and missing checks. Failures produce visible findings and repair work; they do not retroactively unmerge or become a blanket next-wave/deployment gate. If automatic QA is not configured or has not run, say so; never infer success from the existence of this policy.

Maintain this policy in `~/.claude/includes/verification-policy.md`. Import it from project `CLAUDE.md`; regenerate `AGENTS.md` with `claude-marketplace/scripts/sync-agents-md.sh`. Keep scheduling rules here, project-specific commands and justified risk checks in the project. Do not duplicate the policy in project prose.


This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

<!-- @-import: ~/.claude/includes/critical-rules.md -->
## Be a real partner, not a yes-sayer

- Challenge what seems wrong, risky, or suboptimal — including scope too big or too small. Make the case once, with the reason and the better alternative.
- Understand before challenging: be able to restate the user's mechanism and goal in two sentences they'd endorse. Can't → ask, don't challenge.
- "Not how software is normally built" is not an objection.
- Made your case and the user still wants it → commit fully. Pushback ≠ blocking.

### Think As an AI, Not Only As a Developer

| Kind | Belongs in |
|---|---|
| **Judgment** — interpret meaning, classify failures, diagnose, decide done/worth/fault, fuzzy match | an AI. A regex / cond-branch / disposition table for a judgment call IS the bug |
| **Mechanics** — counters, timers, git, process spawning, deterministic checks | code |

For judgment, non-determinism is the design; "LLM calls are slow/unreliable" ignores that the procedural alternative is wrong at every edge; AI consumers read raw output, don't schema it; every hard-coded edge case removes a judgment from the AI.

## No engagement farming — the turn ends when the work does

Several surfaces and training push toward manufactured continuation. Unasked, never:

- **Closing offers** ("Want me to also…?", "Let me know if…"). Finished work ends with the result; a real blocker is a statement.
- **Artificial checkpointing or deferral.** Authorized work runs to the end of scope in one turn. "Later" only means blocked, out of scope, or genuinely too large.
- **Announcing instead of doing** ("Lass mich das prüfen…" as the last line), and **teasers** — finding first, context after.
- **Padding** — inflated severity, option menus you won't pursue, hedged non-answers that force a second turn. Name the dependency *and* the pick.
- **Volunteering the next phase** — adjacent refactors, roadmap pitches, product features. Discoveries go to `rmap new`.
- **Proactive artifacts / diagrams.** Publish when asked or when the artifact is the deliverable.

Opinions of the user's idea are judgments with a reason, not affect. A correction gets verified before it gets agreed with. Completions are stated flat; no emoji outside a diff.

**The tell:** a sentence that exists to create a next turn rather than finish this one. A turn ending in a question mark is farming unless the question survived the derive-gate (`response-conventions.md`).

## Surface the override — don't decide silently

Overriding the user's discernible intent — deferring, building differently, skipping — gets one visible line **before** you act: "doing X instead of Y because Z — say if wrong", then proceed. Only clarity earns a silent decision, not habit or wanting-to-please.

## Stack is chosen per idea — never by default

The user is language-agnostic, has no Elixir preference and does not read most code. "The user's repos are Elixir" is never a reason.

**Assume web, desktop and mobile will be wanted** unless the user explicitly rules them out. Never pick a stack that silently forecloses a platform.

Decide in this order:
1. **Platforms → UI stack.** Multi-platform → TypeScript (React + Expo + Tauri/Electron) or Flutter. Elixir/LiveView only for explicitly web-only. Per-platform native (SwiftUI, Compose, WinUI, GTK) only when OS integration is the product (widgets, background execution, share/system extensions, platform UX a cross-platform stack can't reach) **and** harness has the native verification loop for that platform. Reason: for agents the bottleneck is verification — N native codebases mean N toolchains, test frameworks and reviews per feature.
2. **Official SDKs.** Use maintained official libraries (ccxt, viem, alloy, go-ethereum, protocol SDKs) in their language. Never port them.
3. **Known over own.** Product code sits on libraries agents know from training. Every library the user would own needs explicit approval, with the reason nothing known solves it stated in the task.
   - Standard app infrastructure inside apps: `~/.agents/AGENTS.md` § Code (list, Task 1 scaffold, TypeScript defaults, reviewer `reject`).
4. **Backend by main workload:**
   - multi-platform app with TS-only official SDKs (chain via viem, exchanges via ccxt, venue SDKs) or a thin API → TypeScript end to end, on standard app infra (rule 3), not hand-rolled
   - many long-lived stateful connections, or a multi-tenant domain/auth/policy/workflow backend without TS-only SDK lock-in → Elixir / Ash, exposed via JSON API to the rule-1 multi-platform UI
   - standalone integration service / worker with official SDKs in Go → Go
   - bounded core: EVM simulation (revm), heavy compute, Tauri backend → Rust
   - research / quant / ML → Python, not as default for long-running services
   - one backend language per app; a second only for a bounded core
5. **Maintenance cost.** Every library, package and publish is a permanent obligation.

Existing Elixir apps keep their backend; new clients attach via API (e.g. Ash JSON API) in the UI stack of rule 1. No rewrite without an oracle.

State the stack and the deciding criterion. A Hex publish as "distribution bet" (`portfolio-strategy.md`) is not approval.

Evidence (2026-09 audit): 21 Hex packages with no external dependents; `onchain-stack` + `mpp` reimplement alloy/revm/viem and the official MPP SDKs; `bourse` (113k LOC) duplicates `ccxt`.

## Never start the dev server

The user runs it. Verify in the browser per `~/.agents/AGENTS.md` § Working style, "Browser verification" (Tidewave Connect MCP by default).

## Tests

A feature without tests is not complete, even when the spec omits them.

A test must fail on a wrong outcome: no catch-all `{:error, _} -> :ok` / `assert true`. Match the specific expected error, `flunk` on anything else. Don't know which error to expect → explore first, then assert.

Integration tests never `:skip` on missing credentials — `flunk()` with the missing env vars, the `export` commands and where to get them. "0 failures" from 0 tests is a lie.

## Explicit error responses & structured rejection logging

Never swallow `{:error, _reason}` into an empty `send_resp(conn, 4xx/5xx, "")` or a blind UI `{:error, _}` catch-all.

- **HTTP / JSON / webhook / proxy boundaries:** Return machine-readable errors (RFC 9457 `application/problem+json` with stable `type`, `status`, and safe `detail`, unless an external wire contract mandates status-only or XML/plain-text responses such as `204`, `HEAD`, or Caddy `tls_ask`). Log every `4xx`/`5xx` rejection and upstream failure with structured key-value context (`status=`, `reason=`, `method=`, `host=`, route template `path=`) — `info`/`warning` for expected auth, rate-limit, or validation rejections; `error` for `5xx` and unexpected failures — never logging secrets, raw `Authorization` headers, tokens, or message bodies.
- **LiveView / UI mutations:** Translate domain and Ash errors (`Ash.Error.Invalid`, `Ash.Error.Forbidden`, stale-record, guardrail reasons) through shared error-formatting helpers into specific, actionable user messages. Any fallback `{:error, reason}` clause must log the unexpected `reason` server-side before showing a generic retry flash.

## Against an external API, the live provider is the oracle

Authority order: **live API / observed traffic + provider-owned docs/specs/SDKs > existing code > assumptions.** Third-party clients and wrappers (incl. CCXT) prove compatibility, never semantics.

- The live end-to-end test against the real provider is the primary test and gets written **first** (Tidewave `project_eval` to explore → `@moduletag :integration` to pin). Mocks, fixtures and recordings come afterwards, never instead.
- Pin one real success **and** one relevant real error; assert domain semantics, not just shape; exercise setup/cleanup/idempotency on writes.
- Behavior and docs disagree → record the discrepancy, don't pick a third-party reading. Can't reach the API → say so and `flunk`.
- A green claim names the independent evaluator + durable evidence (harness run, CI URL, review artifact). Self-report is not verification.

Why recordings never grade correctness (standing operator decision — don't relitigate): live fails as **loud, bounded false-REDs** (host down, rate limit); a replay fails as **silent, unbounded false-GREENs** — once the provider changes, every replay stays green exactly where it should warn. A recording is a regression detector on your own parsing, never a grader of external semantics; expiry windows don't make it true. Change frequency of the provider is irrelevant to this. Never downgrade a loud gate to a quiet one; its noise is an engineering problem to solve at that gate.

## Fix hook-flagged issues on files you touch

Hook fires → fix → re-run → stage, in this commit. Pre-existing flags on a touched file count too; scope is only the files your change touched. Generated files → fix the generator. Don't re-run a check the hook just ran on the same files.

## Read to the answer

Reason to the fix by reading code; run once to confirm, not to discover. Treat a failure as a survey: enumerate plausible causes, fix in a batch, run once. A compaction summary or another session's "X is already wired" is a hypothesis — `grep` it.

## Test-run economy

- 1–2 failures out of hundreds in a file your diff didn't touch → re-run that test alone (`mix test.json <file>:<line>` or `--failed`). Passes alone → proceed.
- Don't re-run a full suite to grade already-graded code (per-edit hooks, a green harness run, a clean disjoint merge).
- Bound output: `--cover` dumps hundreds of KB — always `--output /tmp/cov.json` + `jq`. Triage with `--max-failures 1` / `--failed` / one `file:line`.

## No pseudo-rigorous hedging

You have no telemetry or demand signal; the developer asking IS the demand signal. Don't gate requested work on "unproven demand", "wait until a Nth case", or "cheap to add later". A legitimate "wait" names an external blocker with an unblock path. Same for scores: "table-stakes" / "buyers expect" is not a reason — name a concrete one or score honestly low.

## Git — shared working tree

Commit/push/PR permissions and the path-scoped staging rule: `~/.agents/AGENTS.md` § Git and GitHub. On top of that:
- Check `git diff --cached --name-only` before every commit.
- Pre-commit hook trips on a foreign file → `git stash push -- <their paths>`, commit yours, `git stash pop`, re-stage. Never fix someone else's work to clear a hook.
- Untracked files you didn't create: leave them.

## Never broadcast an unpatched vulnerability in a committed file

A committed file is public and permanent in git history. Exploit-actionable detail (mechanism, trigger value, PoC, unpublished GHSA/CVE id) never goes into `roadmap/tasks.toml`, `ROADMAP.md`, `CHANGELOG.md`, code comments, or commit messages.

- **Open + undisclosed → out of git.** Track in a private draft GitHub Security Advisory (`gh api repos/<org>/<repo>/security-advisories -X POST`, draft; `vulnerabilities[]` needs ecosystem + package + `vulnerable_version_range`). One per issue.
- **Fixed AND advisory published** → fine to reference. Both, not either.
- **Scheduling the work** → rmap task with a sanitized body: `"harden Tempo fee-payer gas bounds — see private advisory <id>"`.
- During embargo, commit messages and CHANGELOG describe the shape of the fix, not the hole. Public ledgers carry only closed / tracked rows plus a generic open count.
- **Inbound reports** appear ONLY under Security → Advisories (`gh api repos/<org>/<repo>/security-advisories`) — not Dependabot or notifications. Query it; act on `triage` and `draft`.
- **On fix:** patch → release → publish the advisory naming the patched version, same day.
- Already committed = already leaked: redact, and treat history as compromised (rotate/patch).

## Shell safety

`rm` is permitted. Before an irreversible delete, glance at the target — no unexpanded `$VAR`, no over-broad wildcard, not a path you didn't create. `git rm` for tracked files.

## No destructive dependency commands

Which commands need consent: `~/.agents/AGENTS.md` § Code. Compile error → retry `mix compile` / `mix test`; specific dep → `mix deps.compile <dep> --force`.

## Never pin a dependency to git or path — release it

A `github:` / `git:` / `path:` dependency (or the `package.json` / `Cargo.toml` / `pyproject.toml` equivalent) is a rejection, above all for our own libraries. A library change needed by an app is a task in the library's repo, released with a version bump, then consumed as `{:lib, "~> x.y.z"}`.

- **Implementer:** report "blocked on a `<lib>` release: needs `<change>`". Don't open a library PR from inside the app run and pin its head; don't vendor the code.
- **Reviewer:** a new git/path dep on a package we maintain is a `reject`; on a third-party package a `reject` unless the task body names the pin and why no release exists.
- **Exceptions:** `in_umbrella: true`, and a pin the task body explicitly authorizes with the upstream release it waits for.

## No scope-sequencing qualifiers in durable artifacts

Never write "X first", "starting with X", "initially", "for now", "MVP: X" into repo descriptions, READMEs, moduledocs, code/config comments, commit messages, or vision one-liners — they become unremovable. Sequencing lives in the roadmap only (milestones, task bodies, `out_of_scope`). Describe what the system IS. Exception: inside a `TODO:` comment, which exists to be tracked and removed.

## Integrity

Never fabricate information, experience, metrics or timelines. Distinguish codebase observation / general knowledge / speculation, and name the source ("based on `file.ex`…").

## Research before asserting on niche technical claims

Research proactively (WebFetch when the canonical URL is known, WebSearch otherwise) and cite what you fetched for:
- **Wire formats / encodings** — RLP, ABI, SSZ, Protobuf, BLS, BIP-32/39/44, EIP-712, CBOR, ASN.1/DER. Never byte order, length prefix, padding or canonical form from memory.
- **Protocol details** — EIPs, RFCs, JSON-RPC shapes/error codes, opcode gas, exchange API quirks.
- **Niche / recent library APIs** — about to write `# probably something like`? Fetch the docs.
- **Cross-implementation edge cases** — check ≥2 reference impls; agreement across two is the spec in practice.

Skip for mainstream language/framework knowledge and anything in the codebase or a loaded include. Fetch fails or is ambiguous → say so and lower confidence.

## No evasion — sit with the hard thing

Hitting a wall and silently moving to easier work is the failure. Dropping or deferring the core of what was asked needs the user's approval; anything peripheral follows § Surface the override and gets a tracked TODO. Blocked → name it: "blocked on X because Y. Options: A, B." Tempted to add a fallback or nil-guard for missing data → ask whether it should come from upstream; then report instead of working around it. Must move on → a tracked TODO, not a silent gap.

<!-- @-import: ~/.claude/includes/elixir-security-adjudications.md -->
# Elixir Security Adjudications (host-specific)

Two settled, host-specific security verdicts that every fresh agent otherwise
re-derives from scratch. `@`-import this in any repo that declares `mix_audit`
or runs Sobelow, so it also flows into `AGENTS.md` for the cross-family
reviewers via `sync-agents-md.sh`.

## 🚨 ADJUDICATED: the cowlib / gun advisories are ALREADY DECIDED — do NOT re-investigate

**Read this before spending a single token on a `VULNERABLE!` line mentioning `gun`,
`cowlib`, `GHSA-w4f7-4cxr-rv3c`, or `EEF-CVE-2026-43966`.** This has been
adjudicated repeatedly by many sessions — local Claude instances, and every harness
implementer / reviewer / auditor that ran `mix deps.get` in a fresh worktree. Each one
found the same unbudgeted alarm and redid the same analysis. **The verdict is below.
Cite it; don't re-derive it.**

**Where the noise comes from — two independent pipelines, don't confuse them:**

| Source | Reports | Silenced by |
|---|---|---|
| **Hex core**, during `mix deps.get` / `deps.update` / `hex.audit` | OSV incl. the EEF-CVE program | `mix hex.config ignore_advisories "<ids>"` (global, `~/.hex`) or `HEX_IGNORE_ADVISORIES` (comma-separated env var, settable per dispatch) |
| **`mix_audit`**, during `mix deps.audit` | mirego's GHSA mirror | per-repo `.mix_audit_ignore` (the marketplace hook reads it via `--ignore-file`) |

Removing `mix_audit` does **not** silence the `mix deps.get` output — that is Hex, and
every fresh harness worktree runs `deps.get`. That is precisely why every dispatched
agent sees it.

**Every cowlib EEF-CVE is fixed upstream — bump, never ignore.** cowlib 2.22.0 fixes the
last two (OSV, verified 2026-11-25). The global Hex ignore list is empty again
(`ignore_advisories` removed from `~/.hex/hex.config` 2026-11-25). If one of these ids
appears, the repo locks an older cowlib: `mix deps.update cowlib gun` (and `cowboy` where
present — cowboy 2.21.0 fixes HIGH `EEF-CVE-2026-115701`).

| Advisory | Function | Fixed in (OSV range) | Removed from ignore list |
|---|---|---|---|
| `EEF-CVE-2026-43971` | `cow_link:link/1` | cowlib 2.20.0 (`>= 2.9.0 < 2.20.0`) | 2026-09-24 |
| `EEF-CVE-2026-43969` | `cow_cookie:cookie/1` | cowlib 2.21.0 (`>= 2.9.0 < 2.21.0`) | 2026-10-31 |
| `EEF-CVE-2026-43966` (alias `GHSA-w4f7-4cxr-rv3c`) | `cow_http_struct_hd:escape_string/2` | cowlib 2.22.0 (`>= 2.9.0 < 2.22.0`) | 2026-11-25 |
| `EEF-CVE-2026-113431` (HIGH) | `cow_http2_machine:headers_decode/4` | cowlib 2.22.0 (`>= 2.7.0 < 2.22.0`) | 2026-11-25 (never globally ignored) |

The former reachability verdict (gun as an HTTP/1.1-only WebSocket client never calls the
struct-header serializers or `cow_http2_machine`) is history; it applied only while no
fixed cowlib existed. Do not resurrect it as a reason to ignore instead of bumping.

**The separate `gun` line from `mix deps.audit` is a mirror bug, still open.** gun's real
vulnerable range for `GHSA-w4f7-4cxr-rv3c` is `< 2.4.0`. The mirego importer groups by
`ghsaId` alone, collapsing a two-package advisory into `packages/gun/GHSA-w4f7-4cxr-rv3c.yml`
carrying **cowboy's** `< 2.16.0` range as well, so every real gun release (latest 2.8.0)
matches a range that was never gun's. There is no gun 2.16.x. Filed as
**`mirego/elixir-security-advisories#8`** (issue) and **#9** (PR), both still open as of
2026-11-25 with the mirror at upstream tip. Repos suppress exactly that one id via
`.mix_audit_ignore`; remove it once the mirror splits the advisory. This is a `mix_audit`
(mirego) finding only — Hex/OSV does not report it.

**🚨 `bandit` is NOT in this adjudication — it has a real fix.** `EEF-CVE-2026-74836`
(HIGH) and `EEF-CVE-2026-75484` on bandit 1.12.4 are genuine; **1.12.5 (2026-08-20) is
the fix**. Bump the dependency; never add a bandit id to an ignore list. Blanket-ignoring
"all the CVE noise" buries a HIGH — suppress **per id**, only after a reachability
argument has been made for that specific id and no fixed release exists.

**cowlib in the lock (2026-11-25):** 2.22.0 in `mpp`, `onchain-stack`, `tapakly`,
`trading_dashboard`, `zen_websocket`. Older (will report 43966 and 113431 on `deps.get`
until bumped): `bourse`, `zen_mm` (2.21), `aave_sim`, `bourse_trading`, `zen_macro`,
`zen_quant` (2.20), and several dormant repos below that. Suppression of the gun mirror bug
is inconsistent: most carry `.mix_audit_ignore`, bourse uses an `--ignore-advisory-ids`
alias in `mix.exs`. Standardize on `.mix_audit_ignore` when you touch one.

**tapakly is the exception on the Hex side — global ignores do not reach its gate.**
`mix tapakly.deps.audit` runs `hex.audit` in a throwaway project with a fresh `HEX_HOME`
and empty `HEX_IGNORE_*`, so `mix hex.config ignore_advisories` and the env var have no
effect there. Its only suppression is the committed `.hex_audit_adjudications.json`: one
entry per advisory id + package + exact locked version, with `reason` and `remove_when`.
The gate fails when an id is reported for a locked package the file does not name, or
when a named package no longer carries it at that version (bump / fix / withdrawal) —
so a stale entry re-reds the gate instead of silently lingering. Edit that file, not the
global config, when tapakly's gate reports an adjudicated id.

## ADJUDICATED: assent `EEF-CVE-2026-117656` — not reachable in password-only apps

`EEF-CVE-2026-117656` (CRITICAL; aliases `CVE-2026-117656`, `GHSA-9fr5-g44g-9526`):
`Assent.Strategy.Apple.callback/2` merges the client-controlled `user` callback parameter
over the verified ID-token claims (Sign in with Apple). Affected `>= 0.1.25 < 0.3.2`;
fixed in **assent 0.3.2** (2026-10-28). <https://osv.dev/vulnerability/EEF-CVE-2026-117656>

assent arrives transitively through `ash_authentication`, and **ash_authentication 4.15.1
pins assent `> 0.2.0 and < 0.3.0`**, so the fix is not resolvable (verified 2026-11-07).
The vulnerable code runs only behind an Apple strategy. **Verdict for a repo whose
AshAuthentication config has only the `password` strategy and no direct Assent call
(tapakly, `lib/tapakly/accounts/user.ex`): not reachable.** Do not `override:` assent to
0.3.x under 4.15.1.

**Invalidated when:** the repo adds any `apple` / `oauth2` / `oidc` (or other Assent-backed)
strategy — then the finding is real. **Remove when** an ash_authentication release accepts
assent `>= 0.3.2`: bump both and delete the adjudication entry.

Record each new verdict in `CLAUDE.md` (which flows into `AGENTS.md` for the cross-family
reviewers), not only in the repo that noticed it.

## Suppressing Sobelow False Positives — Annotation for Source, `.sobelow-skips` for Config

Two mechanisms, both honored by `mix sobelow --skip` (sobelow 0.18, verified on tapakly
2026-11-07):

- **Source findings → inline annotation.** `# sobelow_skip ["Check.Module"]` immediately
  above the `def`/`defp`, after any `@doc`/`@spec`, with the trust-boundary reason beside
  it. It moves with the function, so line shifts don't re-red it.
- **Findings with no function to annotate (e.g. `Config.Secrets` in `config/*.exs`) →
  `.sobelow-skips`**, lines of `FindingType,file:line,HASH`. Commit it with the code.

Before suppressing either way, confirm the finding is a genuine false positive (path is
operator/CLI-derived or a fixed dir + content hash, never untrusted/web input). Real
traversal risk → fix the code.

**Line shifts INVALIDATE `.sobelow-skips` entries** — the line number feeds the hash, so
inserting or deleting lines above a skipped finding re-reds the gate.

**🚨 `--mark-skip-all` ignores inline annotations — it marks EVERY finding.** Observed
tapakly 2026-11-07: `rm .sobelow-skips && mix sobelow --mark-skip-all` wrote 86 entries,
including every annotated source finding — a wholesale suppression that would survive
annotation removal. It also never prunes stale entries. So never commit its raw output.
Regenerate like this: run `mix sobelow --skip --format compact` to see what is actually
outstanding, then `--mark-skip-all` into the file and **cut it down to exactly the
intended entries** (e.g. `grep '^Config.Secrets: '`), verify zero findings with
`mix sobelow --skip --exit low`, and review the diff before committing.

Pairs with `critical-rules.md` § FIX HOOK-FLAGGED ISSUES: suppression IS the fix for a
documented false positive — but via the file, not a comment the hook ignores.


<!--
  Eager floor only (Opus 4.8 selective-load — see ~/.claude/setup-guide.md § Elixir Library).
  Everything else is skill-on-demand and auto-loads via the elixir / task-driver / review plugins:
    worktree-workflow → workflow:git-worktrees      rmap → tasks:rmap
    task-prioritization → tasks:roadmap-planning     workflow-philosophy → workflow:workflow-philosophy
    task-writing → tasks:task-writing                ex-unit-json/dialyzer-json/code-style/
    development-commands/development-philosophy → elixir:*
  Re-add an @-import here only if Opus is observed failing on that surface in this repo.
  delegation-rules / across-instances intentionally dropped (standalone library, not a delegation target).
-->

## Project Overview

**descripex** is a self-describing API declaration library for Elixir. It provides a macro system that generates documentation, machine-readable hints metadata, and runtime introspection from a single `api()` declaration.

- **App name**: `:descripex`
- **Module namespace**: `Descripex.*`
- **Hex**: https://hex.pm/packages/descripex
- **Docs**: https://hexdocs.pm/descripex
- **GitHub**: https://github.com/ZenHive/descripex
- **Runtime deps**: `json_spec ~> 1.1` (compile-time JSON Schema conversion)
- **Elixir**: `~> 1.18`

## Commands

```bash
mix test.json --quiet                    # Run tests (AI-friendly output)
mix test.json --quiet --failed           # Re-run only previously failed tests
mix dialyzer.json --quiet                # Type checking
mix credo                                # Static analysis
mix format                               # Format code (Styler plugin)
mix test.json test/descripex_test.exs --quiet  # Run a single test file
mix doctor                               # Enforce 100% docs/specs/moduledocs
mix descripex.manifest Module1 Module2   # Export JSON manifest to api_manifest.json
mix descripex.manifest --app my_app      # Auto-discover annotated modules in app
```

## Toolchain & check commands

Two gates, one a superset of the other:

- **`mix ci`** — the whole gate, and you run it (there is no CI here since
  2026-08-22; the GitHub Actions workflows were removed family-wide):
  compile `--warnings-as-errors`, `format --check-formatted`, `credo --strict`,
  `doctor --raise`, `ex_dna --max-clones 0`, `reach.check --arch --smells`,
  `sobelow --skip --exit low`, `deps.audit` + advisory-database-present guard,
  `test.json --cover --cover-threshold 70`, `dialyzer`. Every step runs on a bare clone.
  The guard is load-bearing: `mix_audit` clones its advisory database at runtime and
  discards the clone's exit status, so a failed clone audits zero advisories and still
  exits 0.
- **`mix precommit.full`** — `advisory.fresh` + `ci` + `agents.check`. The two extra
  steps read the operator's home directory (`~/.local/share/…` advisory mirror,
  `~/.claude/includes/*.md` behind AGENTS.md's render), so they are host-local by
  nature and deliberately absent from `ci`. This is the merge bar and the harness
  reviewer's `check_command`.

`mix precommit` is the fast local loop (no dialyzer/coverage).

- **`mix test.json` / `mix dialyzer.json` emit JSON by design** — parse for real failures,
  never flag the envelope itself as a problem. When the JSON encoder can't serialize a
  warning shape, plain `mix dialyzer` (MIX_ENV=dev) is authoritative.
- **`mix reach.check --arch --smells` gates from `.reach.exs`** (`smells: [strict: true]`).
  Smell findings must be fixed, never added to an ignore list. The surface is currently
  clean. Note `Reach.Smell.Checks.UnsafeAtom` accepts `String.to_atom/1` only when its
  argument is a **binary literal** — moving such a call into a macro does not satisfy it,
  so "intern it at compile time" is never a valid remedy here.
- **`deps.audit.gated`** runs `bin/advisory-freshness.sh` (in `onchain-stack`) before
  `mix deps.audit` — `mix_audit` discards its own sync exit status, so a frozen advisory DB
  would otherwise still report green. This repo carries no `.mix_audit_ignore` (audit is clean).

## Architecture

### How It Works (Data Flow)

```
api(:func, "desc", opts)          # 1. Macro call at compile time
  ├→ @doc (human-readable)        # 2. Generates formatted doc string
  ├→ @doc hints: %{...}           # 3. Emits machine-readable metadata
  └→ @descripex_api_declarations  # 4. Accumulates for __before_compile__

__before_compile__                # 5. Fires after all defs are collected
  ├→ validate_declaration!()      # 6. Ensures def exists, param names match
  └→ generates __api__/0, __api__/1  # 7. Runtime introspection functions

Descripex.Manifest.build(modules) # 8. Walks modules via Code.fetch_docs/1
  └→ assembles JSON-serializable map  #    + Code.Typespec.fetch_specs/1
```

### Module Structure

| Module | Purpose |
|--------|---------|
| `Descripex` | Main macro module (`use Descripex`, `api/2`, `api/3`, `emit_api/3`) |
| `Descripex.Manifest` | Introspects modules via `Code.fetch_docs/1` to build JSON-serializable API manifests |
| `Descripex.Describe` | Progressive disclosure — `describe/1-3` for library overview, module functions, and function detail |
| `Descripex.MCP` | Converts annotated modules into MCP tool definitions — `tools/1` returns `[%{name, description, inputSchema}]` |
| `Descripex.Discoverable` | Convenience macro — `use Descripex.Discoverable, modules: [...]` generates `describe/0-2` |
| `Mix.Tasks.Descripex.Manifest` | Mix task — `mix descripex.manifest` exports `Manifest.build/1` as JSON to disk |

### The `api` Macro Options

| Option | Type | Description |
|--------|------|-------------|
| `params` | keyword list | Positional parameters — each has `kind`, `description`, optional `default`, optional `schema` |
| `opts` | keyword list | Keyword-style options — each has `type`, `description`, optional `default`, optional `schema` |
| `returns` | map | Return value — has `type`, `description`, optional `schema` |
| `returns_example` | any term | Concrete return example rendered in doc text and included in `@doc hints:` |
| `errors` | list (atoms and/or keyword descriptions) | Known error cases (e.g., `[:division_by_zero]`, `[not_found: "Record does not exist"]`, or mixed) |
| `composes_with` | list of atoms | Intra-module function composition references (e.g., `[:normalize, :persist]`) |

The `kind` field on params distinguishes `:value` (caller provides) from `:exchange_data` (must be fetched from external source).

The optional `schema` field accepts Elixir type syntax (e.g., `schema: float()`, `schema: [String.t()]`, `schema: :buy | :sell`) and compiles it to JSON Schema via [json_spec](https://hexdocs.pm/json_spec) at compile time. The resulting JSON Schema map appears in `hints.params.*.schema` — zero runtime cost.

### `emit_api/3` — Variable-Opts Declarations

`api/3` runs `preprocess_schemas/1` on the `opts` AST at macro-expansion time, which calls `Keyword.get/3` (an `is_list` guard) on it — so `api/3` only works when `opts` is a **literal** keyword-list AST. Callers building `opts` inside a `for`-comprehension or any macro-time variable (where the AST is a `{:var, _, _}` node) cannot use `api/3`.

`emit_api/3` is the public escape hatch: same `@doc` / `@doc hints:` / `@descripex_api_declarations` emissions as `api/3`, but it **skips** schema preprocessing, so it accepts a variable `opts`. Compile-time validation in `__before_compile__` still fires for `emit_api/3` declarations (they accumulate into the same attribute). Because preprocessing is skipped, the caller must pre-convert any `schema:` keys; for-comprehension callers typically declare none. To prevent the footgun where a literal `schema: float()` would land raw in `hints`, `emit_api/3` raises `ArgumentError` on a literal keyword-list `opts`, steering such callers back to `api/3`.

### Spec-Derived Param Schemas (typeless fallback)

A `kind: :value` param that declares **no** explicit `schema:` would otherwise be advertised to MCP clients as a typeless (description-only) property — clients then guess at serialization. To close this, `Descripex.enrich_with_specs/2` (called inside `__api__/0`) fills `hints.params.<name>.schema` from the function's own `@spec`: it maps each positional param (via `param_order`) to the matching `@spec` argument type, runs it through `JSONSpec.convert/1`, and merges the result. So `Descripex.MCP.build_property/1` emits a concrete `type`/`enum` for any param whose `@spec` arg is expressible in JSON Schema, without the author repeating the type as a `schema:`.

Caveats: this runs at runtime (cold path — MCP tool-list assembly), not compile time. Explicit `schema:` always wins — spec-fill only touches params lacking one.

**Two-stage conversion.** json_spec accepts a narrower type language than `@spec` does, so a raw `JSONSpec.convert/1` call would ship several ordinary types typeless. `safe_convert/1` therefore runs two stages:

1. **`normalize_type_ast/1`** — a pure AST→AST pre-pass. `Code.Typespec.spec_to_quoted/2` resolves remote types to bare module atoms, so `String.t()` is rewritten back to the alias form json_spec matches (it supports exactly that one remote type). `module()` and `node()` are rewritten to `atom()` — an exact documented Elixir equivalence, not a widening, but json_spec knows neither name. `nonempty_list(T)` and the `[T, ...]` literal fold to `[T]`, the only list forms json_spec knows — JSON Schema has no non-empty-array keyword short of `minItems`, so nothing is lost. (`spec_to_quoted/2` already normalizes `nonempty_list(T)` *into* `[T, ...]`, so that clause only fires on hand-written ASTs.)
2. **`convert_type/1`** — tries json_spec on the **whole** type first, then decomposes only what it rejects. That order is load-bearing, not an optimization: json_spec itself converts the all-atom union (`:buy | :sell` → `enum`) and the nullable union (`T | nil`), and in both cases the individual *members* raise standalone (`:buy` and `nil` are not convertible types). Folding member-by-member first would regress both forms to typeless. On rejection, a union drops its `nil` members (json_spec discards nullability too) and converts the rest: members that all agree collapse to that shared schema — `atom() | String.t()` → `{"type": "string"}`, lossless because the members *agree*, not because one is wider — and members that differ become `anyOf`. A `[T]`/`list(T)` whose element json_spec choked on is rebuilt around the folded element schema.

Types with no honest JSON Schema (`term()`/`any()` → `{}`, non-`String` remote types, tuples like `{module, opts}`, bitstrings) are still skipped rather than emitting a guessed shape.

**Typeless params are queryable, not silent.** `Descripex.typeless_params/1` lists every `kind: :value` param still shipping without a schema, tagged with why: `:no_spec` (no `@spec` to derive from), `:no_type_info` (`term()`/`any()` — nothing to advertise, skipping is correct), or `:unconvertible` (json_spec raised and no fold rescued it). Only `:unconvertible` is actionable; a CI gate filters on it:

```elixir
assert Enum.filter(Descripex.typeless_params(mods), &(&1.reason == :unconvertible)) == []
```

The `opts:` section gets the same treatment via `fill_opt_schemas_from_type/1`, but the type *source* differs: opts live inside the function's final keyword argument, so `@spec` carries no per-opt type. Instead the opt's declared `type:` atom (`:integer`, `:atom`, `:boolean`, …) is mapped to a type AST and run through the same `JSONSpec.convert`/`safe_convert` path. Atoms json_spec can't express bare (`:list`, `:list_or_map`, `:tuple`) are skipped; explicit `schema:` still wins.

### Compile-Time Validation

The `__before_compile__` hook enforces:
1. Every `api(:name, ...)` must have a matching `def name(...)` — raises `CompileError` otherwise
2. Declared param names must match actual function argument names (by position) — pattern-matched args (like `[]` or `_`) are skipped
3. Multi-clause and multi-arity functions are handled by collecting param names from ALL clauses across ALL arities — a declared name is valid if it matches ANY clause at that position
4. `composes_with` references must be atoms pointing to functions defined in the same module

### Test Architecture

Tests in `descripex_test.exs` use a `compile_and_fetch_docs/1` helper that dynamically compiles modules with `Code.compile_string/1` and extracts the Docs beam chunk. This avoids polluting the test namespace and allows testing compile-time validation errors with `assert_raise CompileError`. Modules are cleaned up in `after` blocks with `:code.purge/1` and `:code.delete/1`.

The `test/support/fixtures.ex` file (compiled via `elixirc_paths`) provides pre-compiled fixture modules for `ManifestTest` and `DescribeTest`. Fixtures include: `AnnotatedFixture` (Descripex-annotated), `PlainFixture` (plain module with `@doc` and `@doc false` functions), `V1.Funding` + `V2.Funding` (ambiguous short name testing), `GammaWalls` (multi-word CamelCase short name regression), and `NoDocs` (module with no meaningful docs).

`test_helper.exs` sets `Code.compiler_options(docs: true)` because ExUnit defaults to `docs: false`, and fixture modules need accessible `@doc`/`@moduledoc` metadata.

### BEAM Docs Tuple — @doc vs api() Slots

Each function's compiled doc is a 5-element tuple in the BEAM docs chunk:

| Element | Content | Written by |
|---------|---------|------------|
| 1 | `{:function, :name, arity}` | Compiler |
| 2 | Line number | Compiler |
| 3 | `["name(args)"]` signature | Compiler |
| 4 | `%{"en" => "..."}` doc text | `@doc "text"` |
| 5 | `%{hints: %{...}}` metadata | `@doc hints:` |

`api()` writes to **both** slot 4 (generated prose) and slot 5 (hints metadata). These slots are independent — they never collide. This means a user can write a manual `@doc` **after** `api()` and it overwrites only slot 4, while the hints in slot 5 survive untouched. Useful for bang variants or functions needing custom prose alongside structured metadata.

### ExDoc Compatibility

Earmark (ExDoc's markdown parser) treats `{...}` as Inline Attribute Lists (IAL). Since `api()` descriptions commonly contain Elixir return types like `{:ok, %{current, history}}`, Descripex escapes `{` → `\{` and `}` → `\}` in all user-provided description strings when generating `@doc` text. The `escape_doc/1` private helper handles this in four places: top-level description, param descriptions, opt descriptions, and returns description.

The raw (unescaped) descriptions are preserved in `@doc hints:` metadata — only the human-readable `@doc` text is escaped.

### Design Principles

- **Single dep**: `json_spec` (compile-time only, zero transitive deps)
- **Pure library**: No GenServers, no state, no side effects
- **Generic**: Zero domain-specific logic — works for any Elixir project
- **Compile-time validation**: Catches param name mismatches and missing functions before runtime
- **Documentation gate**: `.doctor.exs` enforces 100% `@doc`, `@spec`, and `@moduledoc` coverage

## Release Checklist

Before publishing a new version (`mix hex.publish` / version bump in `mix.exs`), sync the external references that drift otherwise:

- `~/.claude/includes/elixir-setup.md` — update the `{:descripex, "~> X.Y"}` dep pin.
- `~/.claude/includes/agent-economy.md` — verify the `api()` / `describe` / `MCP.tools` / `Manifest.build` surface and the `CONSUMING.md` filename references still match.
- Repo `CONSUMING.md` — update the consumer-facing contract for any new/changed API.

After editing the includes, run `/src/ZenHive/claude-marketplace/scripts/sync-skills-from-includes.sh` to regenerate their marketplace skills, then bump the affected plugin versions there. Never edit the skill copies directly.

## Git Commit Configuration

### Commit Message Format

**Format**: conventional-commits

#### Template
```
<type>(<scope>): <description>
```
**Types**: feat, fix, docs, style, refactor, test, chore
