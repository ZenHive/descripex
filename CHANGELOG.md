# Changelog

All notable changes to this project are documented in this file.

## [1.1.0] - 2026-12-29

Consolidates the contract/export correctness fixes and additive schema-parity,
MCP naming, and compile-time diagnostic improvements since 1.0.0. Fully
backward-compatible with `~> 1.0`.

### Added

- **Unified `api/3` `schema:` preprocessing & `@spec` enrichment:**
  - `api/3` `schema:` now runs through the same `normalize_type_ast/1` +
    `convert_type/1` pipeline as runtime `@spec` enrichment, supporting unions
    (`integer() | String.t()`, `atom() | String.t()`), `module()`, `node()`,
    `nonempty_list(T)`, `[T, ...]`, and raw non-empty string-keyed JSON Schema
    map literals (`%{"type" => "string", "format" => "uuid"}`) while preserving
    `schema: %{}` empty-map parity and `schema: nil` tolerance. Unconvertible
    `schema:` type ASTs now raise a clear `CompileError`.
  - `@spec` enrichment now supports named spec arguments (`a :: number()`),
    `when`-bounded and unbounded (`when x: var`) type variables (with cycle
    protection), overloaded `@spec`s, `T | term()` / `T | any()` (classified as
    `:no_type_info` rather than `:unconvertible`), and `:non_neg_integer`,
    `:neg_integer`, and `:binary` opt types.
- **Opt-in MCP tool name sanitization & collision handling (`Descripex.MCP.tools/2`):**
  - `sanitize_names: true` (default `false` in 1.x for backward compatibility)
    normalizes tool names to `^[a-zA-Z0-9_-]{1,128}$`: `!` → `_bang`, `?` →
    `_q`, other disallowed characters → `_`, and over-long names truncated with
    a deterministic 64-bit `:erlang.phash2/2` hash suffix.
  - `on_collision: :warn | :raise` (default `:warn`) warns with a
    `name_style: :full` hint or raises `ArgumentError` when multiple tools
    resolve to the same name.
- **Non-breaking compile-time `IO.warn` diagnostics** (with exact source file
  and `api()` line) for multi-clause `:_pattern` param mismatches (when at
  least one clause names that argument position), recursive destructured `=`
  aliases (`%{id: id} = user`), same-arity duplicate `api()` declarations, and
  stacked `api()` calls with no intervening `def`. Distinct-arity `api()`
  declarations for the same function name and bodiless default-argument heads
  remain silent.
- Public `@doc` and `@spec` on `api/2` and `api/3` in HexDocs.

### Fixed

- **Per-arity `api()` binding & declaration order:** Distinct-arity `api()`
  declarations for the same function name (including non-contiguous arities
  such as `/2` and `/4` without `/3`) now bind each entry's actual arity,
  default-argument count, and BEAM doc-chunk hints independently without
  cross-arity corruption. `__api__/0` and generated `@moduledoc` tables now
  preserve source declaration order (while `__api__/1` keeps
  last-declaration-wins semantics), and modules with zero `api()` calls no
  longer append an empty `## API Functions` table.
- **Macro hygiene & compile-time errors:** Validation `CompileError`s report
  the declaration's real source line (not `0`) and give a clear error when more
  params are declared than the `def` accepts; `api/3` accepts partially dynamic
  `opts` (e.g. `params: @shared_params`) and raises `ArgumentError` pointing to
  `emit_api/3` for non-list `opts`; macro arguments evaluate once per
  expansion; `__using__/1` namespace handling is hygienic; `default: nil`
  renders in generated `@doc` text; `Descripex.Discoverable` compile errors
  report the caller's file/line and guard non-list `modules:` literals.
- **JSON-safe `Manifest` & stripped-BEAM fallback:** `Descripex.Manifest.build/1`
  recursively normalizes `hints` to JSON-safe terms (tuples → arrays, keyword
  lists → maps, `JSON.Encoder` structs preserved, non-JSON structs →
  `inspect/1`), matches per-arity `__api__/0` hints without cross-arity bleed,
  and falls back to `__api__/0` when BEAM doc chunks are missing (stripped
  releases or in-memory modules). `Descripex.Describe` reports real default
  counts on plain modules, handles Erlang module atoms without crashing, guards
  non-binary doc chunks, and formats all `@spec` clauses for a `{name, arity}`.
- **`mix descripex.manifest` hardening:** Runs `app.config` instead of
  `compile`, safely loads apps and raises clean `Mix.Error` for unknown or
  non-app atoms, invalid CLI flags, unknown modules, empty `manifest_modules:
  []`, or write failures, creates missing parent directories for `--output`,
  and sorts discovered modules deterministically.
- **MCP `inputSchema` correctness:** `inputSchema.required` now follows
  `entry.param_order` deterministically; trailing optional params from genuine
  defaults are omitted from `required` without misclassifying non-contiguous
  arities; param/opt name collisions let the param win; `nil` params/opts,
  boolean schemas, and Erlang module atoms are handled safely; embedded
  recursive `JSONSpec.from_type/2` `$ref`/`$defs` pointers are rebased with
  RFC 6901 escaping while preserving literal `const`/`enum`/`examples`/`default`
  data.

### Changed

- Updated `README.md` (install snippet `~> 1.1`, DSL/Ash compatibility note,
  float `returns_example` matching `@spec`, optional `jason` note for
  `--pretty`, `MCP.tools/2` options, and `API Stability` coverage),
  `CONSUMING.md` (aligned `name_style: :full`, `param_order`, and Cookbook
  examples), and `SECURITY.md` (`1.x` supported series).
- Updated development and test dependencies in `mix.lock` (including security
  advisory updates for `decimal`, `hpax`, `plug`, and `yaml_elixir`). No
  runtime dependency requirement changed (`json_spec ~> 1.1` remains the sole
  runtime dependency).

## [1.0.0] - 2026-08-26

First stable release. No behavioural change over 0.13.0 — the version bump is
the compatibility promise, not new code.

### Changed

- The library now follows semantic versioning, with the covered surface named
  explicitly in README's **API Stability** section. Consumers pinning `~> 0.x`
  were, under SemVer, accepting a possible break on every minor; `~> 1.0` now
  means what it says.

  `Descripex.generate_doc/2`, `Descripex.build_hints/2`, and
  `Descripex.enrich_with_specs/2` are deliberately **excluded** from that
  promise. They are public only because macro expansion emits calls to them
  from the consuming module — call targets of generated code, not an API to
  invoke directly — and may still change in a minor release.

  Schemas derived from a `@spec` (as opposed to an explicit `schema:`) track
  what json_spec can express, so a json_spec upgrade turning a typeless
  property into a typed one is a minor change. `Descripex.typeless_params/1`
  reports which params that affects.

- README's installation snippet pinned `~> 0.7`, six minor releases behind the
  published version. It now reads `~> 1.0`.

## [0.13.0] - 2026-08-22

### Added

- `Descripex.typeless_params/1` — lists every `kind: :value` param that still
  ships without a JSON Schema, tagged with why: `:no_spec` (the function
  declares no `@spec`), `:no_type_info` (`term()`/`any()`, where there is
  genuinely nothing to advertise), or `:unconvertible` (json_spec could not
  express the type and no structural fold rescued it). Only the last class is
  actionable, so a CI gate can assert on it directly:

  ```elixir
  assert Enum.filter(Descripex.typeless_params(mods), &(&1.reason == :unconvertible)) == []
  ```

  Previously a param whose `@spec` type json_spec rejected was skipped in
  silence, and nothing surfaced until an MCP client mis-serialized the argument
  at runtime.

### Fixed

- Spec-derived param schemas no longer ship silently typeless for
  `nonempty_list(T)`, the `[T, ...]` literal, or non-enum / non-nullable unions.
  json_spec accepts only `[T]` and `list(T)` for lists, and only the all-atom
  (`:buy | :sell` → `enum`) and nullable (`T | nil`) union shapes; every other
  form raised, and `safe_convert/1` turned the raise into a description-only
  property. An MCP client then guessed at serialization — concretely, a
  `nonempty_list(atom() | String.t())` param received the literal string
  `["elixir"]` instead of an array.

  The conversion now runs in two stages. An AST pre-pass folds
  `nonempty_list(T)` and `[T, ...]` down to `[T]` (JSON Schema has no
  non-empty-array keyword short of `minItems`, so nothing is lost) and rewrites
  `module()` and `node()` to `atom()` — the exact type Elixir defines them as,
  though json_spec knows neither name. That last one closes descripex's own
  surface: `Descripex.Manifest.build/1` and `Descripex.Describe.describe/3`
  both take `[module()]` and had been advertising it untyped. The
  converter then tries json_spec on the **whole** type before decomposing
  anything — load-bearing, because the members of the two union forms json_spec
  *does* accept raise standalone (`:buy` and `nil` are not convertible types),
  so a member-first fold would have regressed them. Only a rejected union is
  taken apart: `nil` members are dropped (json_spec discards nullability too),
  members that all convert alike collapse to that shared schema
  (`atom() | String.t()` → `{"type": "string"}` — lossless because the members
  *agree*, not because one is wider), and members that differ become `anyOf`
  (`integer() | String.t()`). A `[T]` / `list(T)` whose element type was
  rejected is rebuilt around the folded element schema.

  Types with no honest JSON Schema — `term()`/`any()`, tuples, bitstrings,
  non-`String` remote types — are still skipped rather than given a guessed
  shape, and an explicit `schema:` still wins over anything derived.

### Changed

- hexdocs navigation groups the extras instead of listing them flat: `README.md`
  renders under **Guides** and `CONSUMING.md` — the guide for AI-agent consumers
  of descripex-powered libraries — under **For Agents**.
- Development tooling: `bandit` 1.12.5, `ex_unit_json` 0.6.1, `tidewave` 0.9.0.
  No runtime dependency changed — `json_spec ~> 1.1` remains the only one.

## [0.12.1] - 2026-08-17

No public API or runtime dependency changed.

### Changed

- Updated development and analysis tooling: `ex_ast` 0.12.10 → 0.13.1,
  `sobelow` 0.14.1 → 0.15.0, and `tidewave` 0.8.1 → 0.8.4. Reach 2.8.2
  still declares `ex_ast ~> 0.12.0`; the direct dev/test dependency uses an
  explicit override after verifying Reach's consumed API remains available.

### Fixed

- `mix ci`'s advisory-database guard no longer depends on `mix cmd` preserving
  argument quoting. Elixir 1.18 joins `mix cmd`'s arguments into one string and
  re-parses it through the shell, so the inline `sh -c 'if …; then …; fi'`
  became a syntax error on CI (1.19+ passes argv to `System.cmd/3` and worked
  locally). The guard now lives in `bin/advisory-db-present.sh`, which behaves
  the same under both.

## [0.12.0] - 2026-08-01

### Changed (breaking) — `short_name` is a string, not an atom

`Descripex.Describe.describe/1` (and `Discoverable`'s generated `describe/0`)
now return `short_name: "funding"` where they previously returned
`short_name: :funding`. **Arguments are unaffected**: `describe("funding")`,
`describe(:funding)`, and `describe(MyLib.Funding)` all resolve as before, so
existing call sites keep working — only code that pattern-matches or compares
the *returned* `short_name` needs updating.

This closes the last `reach.check --smells` finding
(`unsafe_atom_creation`, `String.to_atom/1` in `short_name/1`) by removing the
atom creation rather than suppressing the check. A short name is a **label
derived from a module list the caller supplies**, so interning it grows the atom
table on input this library does not control. The three alternatives were all
unsound:

- `String.to_existing_atom/1` crashes the first time a module is described in a
  fresh system — nothing guarantees `:funding` was ever written as a literal
  atom anywhere. It is also *green in tests and red in production*, because a
  test asserting `short_name == :funding` interns the atom itself.
- "Compile-time interning via `Descripex.Discoverable`" — the fix this
  CHANGELOG previously proposed — does not work either. Reach's check accepts
  `String.to_atom/1` only when its argument is a **binary literal**
  (`Reach.Smell.Checks.UnsafeAtom`), so moving the call into a macro over a
  derived module name flags identically. It relocates the finding, it does not
  remove it.
- A `.reach.exs` ignore entry or an inline `# reach:disable-next-line` is a
  suppression, not a fix.

The error message for an unknown short name now lists available names as
strings (`Available: ["funding", "risk"]`) and no longer atomizes every module
in the list just to build that message.

### Fixed — `mix ci` could not pass on any machine but this one

0.11.1 collapsed the CI workflow to a single `mix ci` step while `ci` was an
alias for `precommit.full`, which shells out to two scripts under
`~/_DATA/code/…`. On `ubuntu-latest` those expand to `/home/runner/_DATA/…` and
die with `:enoent`, so every push failed before sobelow, deps.audit, tests,
coverage and dialyzer ever ran — the workflow produced *less* evidence than the
hand-maintained list it replaced. Same failure for any fork or fresh clone.

Vendoring the scripts would not have fixed it. Both are host-local by nature:
`advisory-freshness.sh` proves a *long-lived* advisory mirror at
`~/.local/share/…` is still at upstream tip — only a machine that keeps the
clone between runs can drift — and `sync-agents-md.sh` re-renders `AGENTS.md`
from `CLAUDE.md`, which inlines `@~/.claude/includes/*.md`. So the two gates
were split instead:

- **`mix ci`** is now the portable gate — every step runs on a bare clone. This
  is what the workflow invokes.
- **`mix precommit.full`** is `advisory.fresh` + `ci` + `agents.check`, the
  operator/reviewer superset and the merge bar.

Also fixed in the same pass:

- `sobelow --skip` never returned a non-zero status, so the security step could
  not fail. It now runs `--exit low`.
- `mix deps.audit` could report green while auditing **nothing**. `mix_audit`
  ships no advisory data (`priv/` is empty); `MixAudit.Repo.synchronize/0`
  git-clones the database at runtime and discards the clone's exit status, so a
  failed clone leaves zero advisory files and `deps.audit` still prints "No
  vulnerabilities found" and exits 0. This is the same defect class
  `advisory-freshness.sh` was written for, in the one place that script cannot
  reach. `ci` now asserts the advisory database is present immediately after
  auditing.

## [0.11.1] - 2026-08-01

No public API change. Internal cleanup plus real quality gates.

### Changed — the quality gates now actually gate

- **`reach` added as a dev/test dep, `.reach.exs` written with
  `smells: [strict: true]`.** The strict flag is the point: `reach.check
  --smells` raises only when `opts[:strict] || config.smells.strict`, so without
  it the check reports findings and still exits 0. Grading this project's smell
  surface for the first time surfaced 58 findings across `lib/descripex.ex`,
  `lib/descripex/describe.ex` and `lib/descripex/manifest.ex`; all fixed.
  Findings get fixed, never ignore-listed.
- **`mix_audit` added and wired.** `deps.audit.gated` proves the advisory
  database is current *before* auditing — `mix_audit` discards its own sync exit
  status (mirego/mix_audit#61), so a database that can no longer sync still
  prints "No vulnerabilities found" and exits 0.
- **`agents.check`** fails when `AGENTS.md` has drifted from `CLAUDE.md`.
- **CI invokes `mix ci`** instead of a hand-maintained check list.
- **MCP config mirrored to all four agent families** (`.cursor/`, `.codex/`,
  `.grok/`) — a server declared only in `.mcp.json` is invisible to cross-family
  agents.

### Fixed — `.sobelow-skips` was pinning dead lines

Entries pin `FindingType,file:line,HASH`, so the line number is part of each
entry's identity and edits above a finding silently invalidate its suppression.
Two entries pointed at lines 216/229 while the finding had moved to 262. Because
`--mark-skip-all` only ever appends, re-running it would have left the dead
entries in place forever. Regenerated wholesale: 2 stale entries pruned, 1 live.

### Known

`reach.check --smells` still reports one finding: `String.to_atom/1` in
`short_name/1` (`lib/descripex/describe.ex`). Resolved in 0.12.0 — see above.

## [0.11.0] - 2026-06-16

### Added
- `Descripex.emit_api/3` — a public macro for declaring an api whose `opts` is a compile-time **variable** rather than a literal keyword list. `api/3` runs `preprocess_schemas/1` on the `opts` AST at expansion time, which only works when `opts` is a literal keyword-list AST; callers that build `opts` inside a `for`-comprehension (or any macro-time variable) cannot use `api/3`. `emit_api/3` emits the identical `@doc`, `@doc hints:`, and `@descripex_api_declarations` entry, but skips schema preprocessing — so it accepts a variable `opts`. Exposed via `import Descripex` in `use Descripex`. Compile-time validation (param-name/arity/`composes_with` checks in `__before_compile__`) still fires for `emit_api/3` declarations, identically to `api/3`. Motivating consumer: a generator that loops over a method table to build ~241 per-method declarations, which previously required a vendored fork of descripex solely to add this macro.

### Notes
- Schema keys are **not** preprocessed by `emit_api/3` — the caller must pre-convert any `schema:` keys to JSON Schema maps (for-comprehension callers typically declare none). To prevent the footgun where a literal `schema: float()` would land raw in `hints`, `emit_api/3` raises `ArgumentError` if given a literal keyword-list `opts`, steering such callers to `api/3` (which runs preprocessing).

## [0.10.0] - 2026-06-16

### Added
- `Descripex.normalize_for_doc_compare/1` — strips every `:schema` key from a `hints` map so the runtime-enriched `__api__/0` surface can be compared for equality against the raw compile-time doc chunk (`Code.fetch_docs/1` → `meta[:hints]`). Since v0.8/0.9, `enrich_with_specs/2` fills `hints.params.<name>.schema` / `hints.opts.<name>.schema` from `@spec`/`type:` at runtime, but the doc chunk is written at compile time and is not enriched — so the two surfaces diverge on `:schema`, false-positiving any consumer that asserts they are equal (e.g. Cartouche's `api()`-misattachment check, the first reporter). The asymmetry is now documented as intentional in the moduledoc (`## Introspection`) and `CONSUMING.md`; consumers normalize both surfaces with this helper instead of hand-rolling a "modulo `:schema`" comparison.

### Changed
- Renamed `SKILLS.md` → `CONSUMING.md` (clearer name — it is the consumer/discovery guide, unrelated to the Claude Code skills system). The guide is now a hex-packaged ExDoc extra (ships in the tarball and renders on hexdocs) and gained sections for `Descripex.MCP.tools/1` and the `mix descripex.manifest` offline export.

### Notes
- The helper drops **all** schema keys (author-declared and spec-injected alike) from `:params`, `:opts`, and `:returns`, because the two origins are indistinguishable once merged into the same `:schema` slot. It must be applied to **both** surfaces before comparing.

### Fixed
- `mix descripex.manifest` no longer emits `Jason.encode!/1,2 is undefined` warnings in consumer projects. `jason` is a `:dev`/`:test`-only dependency, so the direct `Jason.encode!` calls in the task warned on every consumer compile. Default (compact) encoding now uses the built-in `JSON` module (Elixir 1.18+), preserving the single-runtime-dependency promise. `--pretty` — which `JSON` has no native equivalent for — falls back to the optional `jason` dependency when present (resolved via a variable-bound `apply/3` so the compiler can't statically reference it), and degrades to compact JSON with a notice when absent.

## [0.9.1] - 2026-06-12

### Fixed
- `safe_convert/1` (the spec-derived schema path added in 0.8.0) now skips any `@spec` arg type JSONSpec cannot express, not just the `ArgumentError` subset. JSONSpec raises a `CaseClauseError`/`FunctionClauseError` — not `ArgumentError` — on compound shapes its `convert`/`convert_field` clauses don't match (e.g. a map field whose value is a sized bitstring, `%{required(non_neg_integer()) => <<_::256>>}`, or a bare `<<_::N>>`). Under 0.9.0 those propagated and aborted the entire `enrich_with_specs` → manifest/`describe` build for the module. Real-world specs in Cartouche's transaction/word types tripped this. The rescue now covers all three exceptions, restoring the documented "unconvertible types are skipped, never fatal" contract. Regression test added (`schema option` describe: "a @spec arg type JSONSpec cannot express is skipped, not crashed").

## [0.9.0] - 2026-06-12

### Added
- `opts:`-section parity for typed JSON Schema. v0.8.0 typed the `params:` section from `@spec`; this completes the contract by typing schema-less `opts:` properties too. Because opts live inside the function's final keyword argument (so `@spec` carries no per-opt type), `Descripex.enrich_with_specs/2` now fills `hints.opts.<name>.schema` from the opt's declared `type:` atom via `fill_opt_schemas_from_type/1`: `:integer`/`:atom`/`:boolean`/`:float`/`:number`/`:pos_integer`/`:string`/`:map` map to a type AST run through the same `JSONSpec.convert/1` path as params. `Descripex.MCP` opts properties now carry a concrete `type` instead of being description-only.

### Notes
- Reuses the v0.8.0 `JSONSpec.convert`/`safe_convert` inference — no second implementation. The only difference is the type *source* (declared `type:` atom vs `@spec` arg).
- Opt types json_spec can't express bare (`:list`, `:list_or_map`, `:tuple`) are skipped — the opt is left unschema'd rather than emitting a guessed shape.
- Explicit `schema:` on an opt always wins; type-fill only touches opts lacking one.

## [0.8.0] - 2026-06-12

### Added
- Spec-derived JSON Schema for `kind: :value` params. A param that declares no explicit `schema:` previously surfaced in `Descripex.MCP` tool definitions as a typeless (description-only) `inputSchema` property — MCP/LLM clients had nothing to serialize against and guessed (stringifying structured args, sending plain strings for atoms, omitting optionals). `Descripex.enrich_with_specs/2` (called inside `__api__/0`) now fills `hints.params.<name>.schema` from the function's own `@spec`: each positional param is mapped to its matching `@spec` argument type (via `param_order`), run through `JSONSpec.convert/1`, and merged. `Descripex.MCP.build_property/1` therefore emits a concrete `type`/`enum` for any param whose spec arg is expressible in JSON Schema — no author duplication of the type as a `schema:`.

### Fixed
- MCP clients mis-serializing ordinary calls because typeless param properties advertised no JSON type. Scalars now carry their primitive type, atom params emit `type: "string"` (with `enum` where the spec is a union of atoms), and `[String.t()]`-style params emit an `array` type. Pairs with the consumer-side dispatch fix in harness task 259.

### Notes
- Runs at runtime (cold path — MCP tool-list assembly), not compile time, since a module cannot read its own specs at `__before_compile__`.
- `normalize_remote_aliases/1` rewrites `String.t()` from `Code.Typespec.spec_to_quoted/2`'s resolved-module form back to the alias form json_spec expects (json_spec supports exactly that one remote type).
- Types json_spec cannot express (`term()`/`any()` → `{}`, other remote types, tuples like `{module, opts}`) are skipped — the param is left unschema'd rather than emitting a guessed shape.
- Explicit `schema:` always wins; spec-fill only touches params lacking one. The `opts:` section is unchanged (still typeless without an explicit `schema:`).

## [0.7.0] - 2026-05-29

### Added
- `param_order` field on `__api__/0` and `__api__/1` entries: the positional parameter names in declaration order (including defaulted params). This is the authoritative ordering surface for consumers that dispatch named arguments positionally — e.g. mapping MCP/JSON tool arguments onto `apply(module, fun, args)`.

### Fixed
- MCP-dispatch argument swapping for multi-parameter tools. `hints[:params]` is a map, so consumers building positional argument lists from `Map.keys/1` got hash order, not declaration order. For a tool like `list(project_name, status)`, `Map.keys` could yield `[:status, :project_name]`, dispatching a `{project_name, status}` call to the wrong slots. Consumers must now order positional arguments by `param_order`. The existing `hints[:params]` map is unchanged — no breaking change to current consumers.

### Tests
- Added a `param_order in __api__` block in `descripex_test.exs`: declaration-order preservation (including defaults), empty `param_order` for paramless functions, a non-alphabetical named-args → `param_order` → positional `apply/3` round-trip, and coexistence with the unchanged `hints.params` map.

## [0.6.0] - 2026-03-29

### Added
- Optional `schema:` field on `params` and `opts` declarations in `api/3`. Accepts Elixir type syntax (e.g., `schema: float()`, `schema: [String.t()]`, `schema: :buy | :sell`) and compiles it to JSON Schema via [json_spec](https://hexdocs.pm/json_spec) at compile time. The resulting JSON Schema map appears in `hints.params.*.schema` and `hints.opts.*.schema` — zero runtime cost.
- Optional `schema:` field on `returns:` map in `api/3`. Same Elixir type syntax, same JSONSpec conversion. Appears in `hints.returns.schema`. Completes the schema contract across params, opts, and returns.
- New dependency: `json_spec ~> 1.1` (zero transitive deps, compile-time only usage).
- `preprocess_schemas/1` in the `api/3` macro body walks param/opt keyword lists and the returns map AST, converting `schema:` type AST to JSON Schema maps via `JSONSpec.convert/1` before the `quote` block.
- New `Descripex.MCP` module: `tools/1` and `tools/2` convert Descripex-annotated modules into MCP tool definitions. Each `api()`-annotated function becomes a tool with `name`, `description`, and `inputSchema` (JSON Schema). Params with `schema:` get typed properties; params without get description-only properties. Tool names use short module prefix by default (`funding__annualize`), configurable with `name_style: :full`.
- `Descripex.MCP` added to `Descripex.Discoverable` modules — `Descripex.describe(:mcp)` now works for progressive discovery of MCP capabilities.
- New `mix descripex.manifest` Mix task: exports `Manifest.build/1` output as JSON to disk. Supports explicit module list, `--app` flag for auto-discovery of annotated modules, and `config :descripex, :manifest_modules` fallback. Options: `--output`/`-o` for custom path (default: `api_manifest.json`), `--pretty` for indented JSON.
- New dev dependency: `jason ~> 1.4` (dev/test only, for JSON encoding in Mix task).
- Added `dialyzer: [plt_add_apps: [:mix, :jason]]` to `mix.exs` project config to resolve false-positive Dialyzer warnings for Mix task functions.

### Key decisions
- Named the field `schema:` (not `type:`) to avoid collision with the existing `type:` field on opts declarations and to clearly signal "JSON Schema output."
- Conversion happens in the macro body (before `quote`) because type expressions like `float()` are only meaningful as AST — they can't survive `unquote` evaluation.
- Returns maps at macro time are AST (`{:%{}, meta, pairs}`), handled by `maybe_convert_returns_schema/1`. No changes needed downstream — `build_hints`, `Manifest.build`, `Describe.describe`, and the contract block all pass the returns map through unchanged.
- Backwards compatible: params/opts/returns without `schema:` are unchanged; no `schema` key appears in their hints.

### Tests
- Added `describe "schema option"` block in `descripex_test.exs`: basic params, opts, returns, complex types (maps, lists, enums), backwards compatibility, `__api__/0` output, and contract block inclusion.
- Added `SchemaFixture` in `test/support/fixtures.ex` with `schema:` on params, opts, and returns.
- Added manifest tests: schema in hints for params, opts, and returns; JSON serialization safety.
- Added describe tests: Level 3 detail includes param, opt, and returns schemas.

## [0.5.3] - 2026-03-26

### Fixed
- `Manifest.build/1` now produces fully JSON-serializable output when `api()` errors use `{atom, description}` tuples or plain atoms. Previously, `Jason.encode!/1` raised `Protocol.UndefinedError` on tuple values. Errors are now normalized to maps: `:timeout` → `%{name: "timeout"}`, `{:not_found, "desc"}` → `%{name: "not_found", description: "desc"}`.

### Tests
- Added `ErrorsFixture` with mixed error formats (plain atoms + tuples)
- Added JSON serialization safety tests asserting `Jason.encode/1` succeeds on manifest output
- Added error normalization assertion verifying map structure

## [0.5.2] - 2026-03-15

### Fixed
- **Root cause fix**: `@doc hints:` metadata now propagates to ALL arities of multi-arity functions in the BEAM docs chunk. Previously, hints only landed on the first arity (the def immediately after `api()`). Now `__before_compile__` injects hints into the compiler's internal doc table for every arity before the BEAM chunk is assembled. External consumers using `Code.fetch_docs/1` see hints on all arities.

### Tests
- Updated multi-arity BEAM docs test to assert hints ARE present on all arities (was asserting absence)
- Added 3-arity function test matching the original bug report reproduction case

## [0.5.1] - 2026-03-15

### Fixed
- `Manifest.build/1` now includes hints on ALL arities of multi-arity functions. Previously, `@doc hints:` only landed on the first arity in the BEAM docs chunk, so `Manifest` missed hints on higher arities. Now uses `__api__/0` as the authoritative hints source when available.

### Tests
- Added multi-arity hints propagation tests for `Manifest.build/1`:
  - True multi-arity fixture (`MultiArityFixture`) verifies both arities have hints
  - Real-world regression: `Descripex.Describe` (3 arities) all have hints in manifest
- Added BEAM docs chunk behavior tests documenting the known limitation (hints on first arity only)
- Added `__api__/0` correctness test for true multi-arity functions

## [0.5.0] - 2026-03-12

### Added
- Multi-arity function support: `api()` now validates param names across ALL arities of a function, not just the max arity. This fixes validation failures on functions with multiple arities where different arities have different param names at the same position (e.g., `def foo(list)` and `def foo(map, key)`).
- Param validation now accepts a declared name if it matches ANY clause at that position across all arities, handling both true multi-arity functions and functions with default arguments.

### Tests
- Added multi-arity validation tests:
  - Validates against matching arity clause (not just max arity)
  - Different param names at same position across arities compile successfully
  - `__api__/0` reports max arity for multi-arity functions
  - Functions with defaults still validate correctly

## [0.4.1] - 2026-02-25

### Added
- Documented BEAM docs tuple coexistence: manual `@doc` after `api()` overwrites doc text (slot 4) while hints metadata (slot 5) survives untouched. Enables rich custom prose alongside structured metadata.
- Added `SKILLS.md` — consumer guide for discovering and using descripex-powered libraries (detection, 3-level discovery workflow, alternative entry points, manifest).

### Tests
- Added tests for manual `@doc` coexistence with `api()`:
  - Verifies manual `@doc` after `api()` overwrites generated prose but preserves hints
  - Verifies `api()` alone populates both slots (control case)

## [0.4.0] - 2026-02-25

### Added
- Added `## Errors` section generation in `@doc` text when `errors:` is present in `api/3`.
- Added support for rendering `errors:` entries as:
  - atoms (`[:division_by_zero]`)
  - keyword descriptions (`[not_found: "Record does not exist"]`)
  - mixed lists (`[:timeout, not_found: "Record does not exist"]`)
- Added machine-readable contract block output to generated `@doc` text:
  - fenced `elixir` block
  - `# descripex:contract` sentinel
  - serialized hints payload excluding `:description`
- Added `returns_example` option to `api/3`.
  - Renders under `## Returns` as `### Example` plus a fenced `elixir` code block.
  - Included in `@doc hints:` metadata as `:returns_example`.
  - Included in the machine-readable contract block payload.
- Added automatic module-level `## API Functions` table generation in `__before_compile__/1`.
  - Appends to existing `@moduledoc` text.
  - Preserves moduledoc metadata (including `namespace:`).
  - Handles `@moduledoc false` (no changes) and `@moduledoc nil` (table-only text).
- Added `composes_with` option to `api/3`.
  - Declares function composition relationships as intra-module function names.
  - Renders `## Composes With` section in generated `@doc` text.
  - Included in `@doc hints:` metadata as `:composes_with`.
  - Included in the machine-readable contract block payload.
- Added strict Doctor configuration in `.doctor.exs` with 100% thresholds for:
  - module-level `@doc` coverage
  - module-level `@spec` coverage
  - overall `@doc`, `@spec`, and `@moduledoc` coverage
- Added documented/spec'd `Descripex.__api__/0` and `Descripex.__api__/1` for library-module introspection.
- **Dogfooding**: Descripex now describes itself:
  - `Descripex.Manifest` uses `use Descripex` + `api(:build, ...)` for self-describing introspection.
  - `Descripex.Describe` uses `use Descripex` + `api(:describe, ...)` covering all 3 arities.
  - `Descripex` uses `use Descripex.Discoverable, modules: [Descripex.Manifest, Descripex.Describe]` — `Descripex.describe()` returns a progressive-disclosure overview of the library itself.

### Tests
- Added coverage for:
  - errors section presence and absence in generated docs
  - atom, keyword, and mixed `errors:` formatting
  - curly-brace escaping in keyword error descriptions
  - zero-warning Earmark parsing for generated docs with errors
  - contract sentinel presence and placement after human-readable sections
  - parseable contract payload with params/opts/returns/errors and no `description` field
  - `returns_example` rendering with `returns:`, example-only behavior without `returns:`, and no-example regression
  - moduledoc table generation with:
    - append behavior for existing moduledoc text
    - namespace metadata preservation
    - `@moduledoc false` unchanged behavior
    - `@moduledoc nil` table generation
  - composes_with behavior with:
    - doc section rendering
    - hints and contract payload inclusion
    - compile-time validation for existing same-module functions
    - compile-time errors for missing and non-atom references
  - `Descripex.__api__/0` and `Descripex.__api__/1` behavior on the root module
  - Dogfooding self-description:
    - `Descripex.__descripex_modules__/0` returns annotated module list
    - `Descripex.describe/0` Level 1 overview of Manifest and Describe
    - `Descripex.describe/1` Level 2 for `:manifest` and `:describe`
    - `Descripex.describe/2` Level 3 detail with params/returns/returns_example
    - `Manifest.__api__/0` and `Describe.__api__/0` introspection
    - Manifest.build dogfooding for both self-describing modules
