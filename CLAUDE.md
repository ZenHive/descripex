# CLAUDE.md

@~/.claude/includes/verification-policy.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

@~/.claude/includes/critical-rules.md
@~/.claude/includes/elixir-security-adjudications.md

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
