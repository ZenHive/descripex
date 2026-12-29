# Descripex

Self-describing API declarations for Elixir. Define a function's documentation, machine-readable hints metadata, and runtime introspection with a single `api()` macro call — no separate `@doc` blocks needed.

## Installation

Add `descripex` to your dependencies:

```elixir
def deps do
  [
    {:descripex, "~> 1.1"}
  ]
end
```

## Usage

```elixir
defmodule MyLib.Funding do
  use Descripex, namespace: "/funding"

  api(:annualize, "Annualize a per-period funding rate to APR.",
    params: [
      rate: [kind: :value, description: "Per-period funding rate as decimal", schema: float()],
      period_hours: [kind: :value, default: 8, description: "Hours per period", schema: pos_integer()]
    ],
    returns: %{type: :float, description: "Annualized percentage rate", schema: float()},
    returns_example: 10.95
  )

  @spec annualize(number(), pos_integer()) :: float()
  def annualize(rate, period_hours \\ 8) do
    rate * (365 * 24 / period_hours) * 100
  end
end
```

The `api` macro generates:

- **`@doc`** — human-readable documentation from the description and params
- **`@doc hints:`** — machine-readable metadata for agent consumption
- **`__api__/0`** and **`__api__/1`** — runtime introspection functions
- **`schema:`** — Elixir type syntax compiled to JSON Schema via [json_spec](https://hexdocs.pm/json_spec) at compile time (zero runtime cost)

### `api/3` option highlights

- `returns` defines return shape and human summary
- `returns_example` adds a concrete example rendered in docs and included in `@doc hints:`
- `schema` on params/opts/returns compiles Elixir type syntax (e.g., `float()`, `[String.t()]`, `:buy | :sell`) to JSON Schema at compile time
- `composes_with` declares intra-module composition relationships (e.g., `[:normalize, :persist]`)

## Manual @doc Coexistence

`api()` writes to two independent slots in the BEAM docs chunk: doc text (slot 4) and hints metadata (slot 5). You can write a manual `@doc` **after** `api()` to provide custom prose while keeping the structured metadata:

```elixir
api(:imbalance!, "Calculate orderbook imbalance (raises on error).",
  params: [orderbook: [kind: :exchange_data, description: "Orderbook data"]],
  returns: %{type: :float, description: "Imbalance ratio"}
)

@doc "Bang variant of `imbalance/2`. Returns the float directly or raises on error."
def imbalance!(orderbook, depth \\ 10), do: ...
```

The function gets both the custom `@doc` text and the full machine-readable `hints` contract.

## Compile-Time Validation

Descripex validates declarations at compile time:

- Every `api(:name, ...)` must have a matching `def name(...)`
- Declared param names must match actual function argument names by position
- Mismatches raise `CompileError` before your code ever runs

## DSL and Macro-Generated Functions (e.g. Ash)

`api()` targets explicit `def` functions written directly in a module body. It does not introspect DSL-declared actions or macro-generated functions (such as Ash actions or Spark `code_interface` definitions), because `@doc` attachment and compile-time parameter validation rely on literal `def` definitions in the module.

In an Ash application, annotate plain facade/service modules or hand-written `def` wrappers around Ash calls — or use [ash_ai](https://hexdocs.pm/ash_ai) to generate schemas and MCP tools directly from Ash resources and actions.

## ExDoc Compatibility

Descripex automatically escapes `{` and `}` in description strings when generating `@doc` text. This prevents ExDoc's Earmark parser from misinterpreting Elixir-style return types (e.g., `{:ok, %{current, history}}`) as [Inline Attribute Lists](https://hexdocs.pm/earmark_parser/EarmarkParser.html).

The raw (unescaped) descriptions are preserved in `@doc hints:` metadata — only the human-readable `@doc` text is escaped.

## Progressive Disclosure

Discover a library's API incrementally — from overview to function detail:

```elixir
# Make your library discoverable
defmodule MyLib do
  use Descripex.Discoverable, modules: [MyLib.Funding, MyLib.Risk]
end

MyLib.describe()                      # Level 1: library overview
MyLib.describe("funding")             # Level 2: module functions
MyLib.describe("funding", :annualize) # Level 3: function detail
```

Short names are derived from the last module segment (e.g., `MyLib.Funding` → `"funding"`). They are **strings** — labels over a caller-supplied module list, so descripex never interns them into the atom table. As arguments, the atom form (`:funding`) and full module atoms work just as well. Non-Descripex modules are included with basic function listings.

Or use the functional API directly:

```elixir
modules = [MyLib.Funding, MyLib.Risk]
Descripex.Describe.describe(modules)
Descripex.Describe.describe(modules, "funding", :annualize)
```

## Manifest

Build a JSON-serializable manifest from all declared modules:

```elixir
Descripex.Manifest.build([MyLib.Funding, MyLib.Risk])
```

## JSON Schema

Add `schema:` to params, opts, or returns to compile Elixir type syntax into JSON Schema at compile time:

```elixir
params: [
  side: [kind: :value, description: "Trade side", schema: :buy | :sell],
  prices: [kind: :value, description: "Price list", schema: [float()]]
],
returns: %{type: :map, description: "Result", schema: %{score: float(), tags: [String.t()]}}
```

Conversion is handled by [json_spec](https://hexdocs.pm/json_spec) at compile time; the resulting JSON Schema map lands in `hints.params.*.schema` and `hints.returns.schema`.

A `schema:` is optional: params without one are typed automatically from the function's `@spec`, and opts without one from their declared `type:`, when `Descripex.MCP.tools/1` builds tool definitions (see [MCP Tool Generation](#mcp-tool-generation)). Use `schema:` to override the derived type, to express something a typespec can't, or to type `returns`.

The emitted JSON Schema is standard — consumers can validate incoming data against it using any JSON Schema validator (e.g., [JSV](https://hexdocs.pm/jsv) for Elixir, or equivalent libraries in other languages).

## MCP Tool Generation

Convert annotated modules into [MCP](https://modelcontextprotocol.io) tool definitions:

```elixir
Descripex.MCP.tools([MyLib.Funding, MyLib.Risk])
# => [%{name: "funding__annualize", description: "...", inputSchema: %{...}}, ...]
```

Each `api()`-annotated function becomes a tool with `name`, `description`, and `inputSchema`. Every property carries a concrete JSON Schema `type` (or `enum`): params declaring `schema:` use it directly, params without it are typed from the function's `@spec`, and opts are typed from their declared `type:`. Only types a typespec can't express (e.g. `term()`, `{module, opts}` tuples) fall back to description-only.

`Descripex.MCP.tools/2` accepts these options:

| Option | Default | Effect |
|--------|---------|--------|
| `name_style: :short \| :full` | `:short` | `:full` uses the fully-qualified module name (`my_lib__funding__annualize`) |
| `sanitize_names: boolean` | `false` | `true` makes every name match `^[a-zA-Z0-9_-]{1,128}$` for strict clients: `!` → `_bang`, `?` → `_q`, other characters → `_`, over-long names are cut with a hash suffix |
| `on_collision: :warn \| :raise` | `:warn` | What to do when several tools share a name: warn and return them all, or raise `ArgumentError` |

## Static JSON Export

Export the manifest as JSON to disk:

```bash
mix descripex.manifest MyApp.Funding MyApp.Risk
mix descripex.manifest --app my_app           # auto-discover annotated modules
mix descripex.manifest --pretty --output priv/manifest.json MyApp.Funding
```

Uses Elixir's built-in `JSON` module by default; add `jason ~> 1.4` as an optional dev dependency if you want `--pretty` formatting. Modules can also be configured via `config :descripex, manifest_modules: [...]`.

## Dogfooding

Descripex describes itself. The library's own modules use `api()` declarations and `Discoverable`:

```elixir
Descripex.describe()                     # Overview of Manifest, Describe, and MCP
Descripex.describe("mcp")                # Functions in MCP
Descripex.describe("mcp", :tools)        # Full detail for tools/1
```

## API Stability

From 1.0.0 this library follows [semantic versioning](https://semver.org). The
following surface is covered — a breaking change to it requires a major bump:

- `use Descripex` and the `api/2`, `api/3`, `emit_api/3` declaration macros,
  including the option set (`params`, `opts`, `returns`, `returns_example`,
  `errors`, `composes_with`, `schema`)
- the generated `__api__/0` and `__api__/1` and the shape of the `hints` map
  they and `@doc hints:` carry
- `Descripex.Manifest.build/1`, `Descripex.Describe.describe/1..3`,
  `Descripex.MCP.tools/1..2`, `use Descripex.Discoverable`,
  `Descripex.typeless_params/1`, `Descripex.normalize_for_doc_compare/1`
- the `mix descripex.manifest` task and its JSON output shape

**Not covered:** `Descripex.generate_doc/2`, `Descripex.build_hints/2`, and
`Descripex.enrich_with_specs/2`. These are public only because macro expansion
emits calls to them from the consuming module — they are the call target of
generated code, not a supported API to invoke directly. They may change in a
minor release; recompiling against the new version is enough.

Schemas *derived* from a `@spec` (rather than an explicit `schema:`) depend on
what [json_spec](https://hexdocs.pm/json_spec) can express. A json_spec upgrade
may turn a previously typeless property into a typed one; that widening is
treated as a minor change, and `Descripex.typeless_params/1` is the way to see
which params are affected.

## Documentation

Full documentation is available on [HexDocs](https://hexdocs.pm/descripex).

## Quality Gates

Run `mix doctor` as part of local/CI checks. This project enforces 100% `@doc`, `@spec`, and `@moduledoc` coverage.

## License

MIT
