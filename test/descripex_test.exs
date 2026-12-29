defmodule DescripexTest do
  use ExUnit.Case, async: true

  # Mix disables docs after test_helper runs. Compile docs on an isolated BEAM
  # so asynchronous tests never change the VM-wide compiler options.
  setup_all do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"-pa" | :code.get_path()]})
    on_exit(fn -> :peer.stop(peer) end)
    Process.register(peer, __MODULE__.Docs)
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:elixir])
    :ok
  end

  defp compile_and_fetch_docs(code) do
    [{_module, binary}] = :peer.call(__MODULE__.Docs, Code, :compile_string, [code])
    {:ok, {_, [{~c"Docs", docs_bin}]}} = :beam_lib.chunks(binary, [~c"Docs"])
    :erlang.binary_to_term(docs_bin)
  end

  defp find_func_doc(docs, name, arity) do
    {:docs_v1, _, _, _, _, _, func_docs} = docs

    Enum.find(func_docs, fn
      {{:function, ^name, ^arity}, _, _, _, _} -> true
      _ -> false
    end)
  end

  defp contract_literal(doc_text) do
    case Regex.run(
           ~r/```elixir\n# descripex:contract\n(?<contract>[\s\S]*?)\n```/,
           doc_text,
           capture: :all_names
         ) do
      [contract] -> contract
      nil -> flunk("Expected descripex contract block in doc text:\n#{doc_text}")
    end
  end

  defp parse_contract(doc_text) do
    literal = contract_literal(doc_text)
    assert {:ok, ast} = Code.string_to_quoted(literal)
    {contract, _binding} = Code.eval_quoted(ast, [], __ENV__)
    contract
  end

  defp moduledoc_text(docs) do
    {:docs_v1, _, _, _, moduledoc, _, _} = docs

    case moduledoc do
      %{"en" => text} -> text
      :none -> nil
      :hidden -> false
    end
  end

  describe "self-describing library (dogfooding)" do
    test "__descripex_modules__/0 returns annotated modules" do
      assert Descripex.__descripex_modules__() == [Descripex.Manifest, Descripex.Describe, Descripex.MCP]
    end

    test "describe/0 returns Level 1 overview of Manifest and Describe" do
      overview = Descripex.describe()

      assert length(overview) == 3
      modules = Enum.map(overview, & &1.module)
      assert Descripex.Manifest in modules
      assert Descripex.Describe in modules
      assert Descripex.MCP in modules

      for entry <- overview do
        assert entry.annotated? == true
      end
    end

    test "describe(:manifest) returns Level 2 for Manifest" do
      funcs = Descripex.describe(:manifest)

      build = Enum.find(funcs, &(&1.name == :build))
      assert build
      assert build.arity == 1
    end

    test "describe(:describe) returns Level 2 for Describe" do
      funcs = Descripex.describe(:describe)

      desc = Enum.find(funcs, &(&1.name == :describe))
      assert desc
      assert desc.arity == 3
      assert desc.defaults == 0
    end

    test "describe(:manifest, :build) returns Level 3 detail" do
      detail = Descripex.describe(:manifest, :build)

      assert detail.name == :build
      assert detail.arity == 1
      assert detail.description =~ "Build a complete API manifest"
      assert detail.params.modules.kind == :value
      assert detail.returns.type == :map
      assert detail.returns_example == %{version: "1.0", generated_at: "2025-01-01T00:00:00Z", modules: []}
    end

    test "describe(:describe, :describe) returns Level 3 detail with all params" do
      detail = Descripex.describe(:describe, :describe)

      assert detail.name == :describe
      assert detail.arity == 3
      assert detail.params.modules.kind == :value
      assert detail.params.mod_or_short.kind == :value
      assert detail.params.func_name.kind == :value
      assert detail.errors == [argument_error: "Raised when short name is not found or is ambiguous"]
    end

    test "Manifest.__api__/0 returns entry for :build with hints and spec" do
      entries = Descripex.Manifest.__api__()

      assert length(entries) == 1
      build = hd(entries)
      assert build.name == :build
      assert build.arity == 1
      assert is_binary(build.spec)
      assert build.hints.description =~ "Build a complete API manifest"
      assert build.hints.params.modules.kind == :value
    end

    test "Describe.__api__/0 returns entry for :describe with 3 params" do
      entries = Descripex.Describe.__api__()

      assert length(entries) == 1
      desc = hd(entries)
      assert desc.name == :describe
      assert desc.arity == 3
      assert desc.defaults == 0
      assert is_binary(desc.spec)
      assert Map.has_key?(desc.hints.params, :modules)
      assert Map.has_key?(desc.hints.params, :mod_or_short)
      assert Map.has_key?(desc.hints.params, :func_name)
    end

    test "root __api__ stubs return empty data" do
      assert Descripex.__api__() == []
      assert Descripex.__api__(:anything) == nil
    end

    test "Describe.__api__(:describe) param_order preserves declaration order" do
      entry = Descripex.Describe.__api__(:describe)
      assert entry.param_order == [:modules, :mod_or_short, :func_name]
    end
  end

  describe "param_order in __api__" do
    test "param_order lists declared positional params in order, including defaults" do
      [{mod, _}] =
        Code.compile_string("""
        defmodule ParamOrderBasic do
          use Descripex

          api :greet, "Greet someone.",
            params: [
              name: [kind: :value, description: "Name"],
              enthusiasm: [kind: :value, default: 1, description: "Exclamation count"]
            ]

          def greet(name, enthusiasm \\\\ 1), do: "Hello \#{name}" <> String.duplicate("!", enthusiasm)
        end
        """)

      entry = mod.__api__(:greet)
      assert entry.param_order == [:name, :enthusiasm]
    after
      :code.purge(ParamOrderBasic)
      :code.delete(ParamOrderBasic)
    end

    test "param_order is [] for a function with no declared params" do
      [{mod, _}] =
        Code.compile_string("""
        defmodule ParamOrderNone do
          use Descripex

          api :ping, "Health check."

          def ping, do: :pong
        end
        """)

      entry = mod.__api__(:ping)
      assert entry.param_order == []
    after
      :code.purge(ParamOrderNone)
      :code.delete(ParamOrderNone)
    end

    test "named args ordered by param_order round-trip to the correct positional slots" do
      # Params declared in non-alphabetical order. Map.keys/1 on hints.params would
      # return hash order and swap the arguments; param_order must not.
      [{mod, _}] =
        Code.compile_string("""
        defmodule ParamOrderDispatch do
          use Descripex

          api :list, "List records.",
            params: [
              project_name: [kind: :value, description: "Project name"],
              status: [kind: :value, description: "Status filter"]
            ]

          def list(project_name, status), do: {project_name, status}
        end
        """)

      entry = mod.__api__(:list)
      assert entry.param_order == [:project_name, :status]

      # Simulate an MCP/JSON tool call: named args mapped onto positional apply/3.
      named = %{status: "pending", project_name: "rexex"}
      args = Enum.map(entry.param_order, &Map.fetch!(named, &1))

      assert apply(mod, :list, args) == {"rexex", "pending"}
    after
      :code.purge(ParamOrderDispatch)
      :code.delete(ParamOrderDispatch)
    end

    test "param_order coexists with the unchanged hints.params map" do
      [{mod, _}] =
        Code.compile_string("""
        defmodule ParamOrderCoexist do
          use Descripex

          api :add, "Add numbers.",
            params: [
              a: [kind: :value, description: "First"],
              b: [kind: :value, description: "Second"]
            ]

          def add(a, b), do: a + b
        end
        """)

      entry = mod.__api__(:add)
      assert entry.param_order == [:a, :b]
      # hints.params remains a map keyed by param name (backward compatible)
      assert is_map(entry.hints.params)
      assert entry.hints.params.a.kind == :value
      assert entry.hints.params.b.kind == :value
    after
      :code.purge(ParamOrderCoexist)
      :code.delete(ParamOrderCoexist)
    end
  end

  describe "emit_api/3 for variable opts" do
    test "declares apis from a for-comprehension with variable opts" do
      [{mod, _}] =
        Code.compile_string("""
        defmodule EmitApiForComp do
          use Descripex

          for {fname, fdesc} <- [{:alpha, "Alpha function."}, {:beta, "Beta function."}] do
            api_opts = [params: [x: [kind: :value, description: "X value"]]]
            emit_api(fname, fdesc, api_opts)
            def unquote(fname)(x), do: x
          end
        end
        """)

      alpha = mod.__api__(:alpha)
      assert alpha.name == :alpha
      assert alpha.param_order == [:x]
      assert alpha.hints.description == "Alpha function."
      assert alpha.hints.params.x.kind == :value

      beta = mod.__api__(:beta)
      assert beta.name == :beta
      assert beta.param_order == [:x]
      assert beta.hints.description == "Beta function."
    after
      :code.purge(EmitApiForComp)
      :code.delete(EmitApiForComp)
    end

    test "api/3 directs variable opts to emit_api/3" do
      assert_raise ArgumentError, ~r/emit_api\/3/, fn ->
        Code.compile_string("""
        defmodule ApiVarOptsFail do
          use Descripex

          for {fname, fdesc} <- [{:alpha, "Alpha."}] do
            api_opts = [params: [x: [kind: :value, description: "X value"]]]
            api(fname, fdesc, api_opts)
            def unquote(fname)(x), do: x
          end
        end
        """)
      end
    end

    test "emit_api/3 and api/3 emit identical @doc text and hints for literal opts" do
      api_docs =
        compile_and_fetch_docs("""
        defmodule ApiLiteral do
          use Descripex

          api :run, "Run the thing.",
            params: [n: [kind: :value, description: "How many"]],
            opts: [verbose: [type: :boolean, description: "Chatty"]],
            returns: %{type: :integer, description: "Count"}

          def run(n, opts \\\\ []), do: {n, opts}
        end
        """)

      emit_docs =
        compile_and_fetch_docs("""
        defmodule EmitLiteral do
          use Descripex

          run_opts = [
            params: [n: [kind: :value, description: "How many"]],
            opts: [verbose: [type: :boolean, description: "Chatty"]],
            returns: %{type: :integer, description: "Count"}
          ]

          emit_api(:run, "Run the thing.", run_opts)

          def run(n, opts \\\\ []), do: {n, opts}
        end
        """)

      {_, _, _, %{"en" => api_text}, %{hints: api_hints}} = find_func_doc(api_docs, :run, 2)
      {_, _, _, %{"en" => emit_text}, %{hints: emit_hints}} = find_func_doc(emit_docs, :run, 2)

      assert emit_text == api_text
      assert emit_hints == api_hints
    end

    test "compile-time validation fires for emit_api/3 (wrong param name raises)" do
      assert_raise CompileError, fn ->
        Code.compile_string("""
        defmodule EmitBadParam do
          use Descripex

          o = [params: [wrong_name: [kind: :value, description: "X"]]]
          emit_api(:run, "Run.", o)

          def run(actual_name), do: actual_name
        end
        """)
      end
    end

    test "emit_api/3 rejects a literal keyword-list opts, steering to api/3" do
      assert_raise ArgumentError, ~r/use api\/3 instead/, fn ->
        Code.compile_string("""
        defmodule EmitLiteralReject do
          use Descripex

          emit_api(:run, "Run.", params: [n: [kind: :value, description: "N"]])

          def run(n), do: n
        end
        """)
      end
    end
  end

  describe "doc generation from api macro" do
    test "generates @doc with description and params" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenBasic do
          use Descripex, namespace: "/test"

          api :hello, "Says hello.",
            params: [
              name: [kind: :value, description: "Name to greet"]
            ],
            returns: %{type: :string, description: "Greeting"}

          def hello(name), do: "Hello \#{name}"
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :hello, 1)

      # Doc generated from api() metadata
      assert doc_text =~ "Says hello."
      assert doc_text =~ "## Parameters"
      assert doc_text =~ "`name` - Name to greet"
      assert doc_text =~ "## Returns"
      assert doc_text =~ "Greeting"

      # Hints also present in metadata
      assert %{hints: hints} = metadata
      assert hints.description == "Says hello."
      assert hints.params.name.kind == :value
      assert hints.returns.type == :string
    end

    test "generates @doc with opts section" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenOpts do
          use Descripex

          api :search, "Search items.",
            params: [
              items: [kind: :exchange_data, description: "List of items"]
            ],
            opts: [
              threshold: [type: :float, default: 2.0, description: "Threshold"]
            ]

          def search(items, opts \\\\ []) do
            threshold = Keyword.get(opts, :threshold, 2.0)
            Enum.filter(items, & &1 > threshold)
          end
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :search, 2)

      assert doc_text =~ "Search items."
      assert doc_text =~ "## Parameters"
      assert doc_text =~ "`items` - List of items"
      assert doc_text =~ "## Options"
      assert doc_text =~ "`threshold` - Threshold (default: `2.0`)"

      assert %{hints: hints} = metadata
      assert hints.opts.threshold.type == :float
    end

    test "escapes curly braces in descriptions to avoid ExDoc IAL warnings" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenBraces do
          use Descripex

          api :parse, "Returns `{:ok, result}` or {:error, reason}.",
            params: [
              data: [kind: :value, description: "Raw data with `{key, value}` pairs and {bare} braces"]
            ],
            returns: %{type: :tuple, description: "{:ok, %{current, history}} or `{:error, :invalid}`"}

          def parse(data), do: {:ok, data}
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :parse, 1)

      # Bare braces outside backticks are escaped
      assert doc_text =~ "\\{:error, reason\\}"
      assert doc_text =~ "\\{bare\\}"
      assert doc_text =~ "\\{:ok, %\\{current, history\\}\\}"

      # Braces inside backticks are preserved as-is
      assert doc_text =~ "`{:ok, result}`"
      assert doc_text =~ "`{key, value}`"
      assert doc_text =~ "`{:error, :invalid}`"

      # EarmarkParser produces no warnings on the escaped doc
      assert {:ok, _ast, []} = EarmarkParser.as_ast(doc_text)

      # Hints still contain raw (unescaped) descriptions
      assert metadata.hints.description == "Returns `{:ok, result}` or {:error, reason}."

      assert metadata.hints.params.data.description ==
               "Raw data with `{key, value}` pairs and {bare} braces"

      assert metadata.hints.returns.description ==
               "{:ok, %{current, history}} or `{:error, :invalid}`"
    end

    test "description-only api generates minimal doc" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenMinimal do
          use Descripex

          api :noop, "Does nothing."

          def noop, do: :ok
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :noop, 0)

      assert doc_text =~ "Does nothing."
      assert doc_text =~ "```elixir"
      assert doc_text =~ "# descripex:contract"
      assert parse_contract(doc_text) == %{}
      assert %{hints: %{description: "Does nothing."}} = metadata
    end

    test "appends parseable contract block after human-readable sections" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenContract do
          use Descripex

          api :price, "Quote a price.",
            params: [
              symbol: [kind: :value, description: "Symbol"],
              orderbook: [kind: :exchange_data, description: "Order book snapshot"]
            ],
            opts: [
              depth: [type: :pos_integer, default: 10, description: "Book depth"]
            ],
            returns: %{type: :tuple, description: "{:ok, %{bid, ask}}"},
            errors: [:timeout, not_found: "Symbol not available"]

          def price(_symbol, _orderbook, _opts \\\\ []), do: {:ok, %{bid: 1.0, ask: 1.1}}
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :price, 3)
      contract = parse_contract(doc_text)

      assert doc_text =~ "## Parameters"
      assert doc_text =~ "## Options"
      assert doc_text =~ "## Returns"
      assert doc_text =~ "## Errors"
      assert doc_text =~ "```elixir"
      assert doc_text =~ "# descripex:contract"
      assert {:ok, _ast, []} = EarmarkParser.as_ast(doc_text)

      {errors_pos, _} = :binary.match(doc_text, "## Errors")
      {contract_pos, _} = :binary.match(doc_text, "# descripex:contract")
      assert contract_pos > errors_pos

      refute Map.has_key?(contract, :description)
      assert contract.params.symbol.kind == :value
      assert contract.params.orderbook.kind == :exchange_data
      assert contract.opts.depth.type == :pos_integer
      assert contract.returns.type == :tuple
      assert contract.errors == [:timeout, not_found: "Symbol not available"]

      assert metadata.hints.description == "Quote a price."
    end

    test "renders returns_example in doc text, hints, and contract" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenReturnsExample do
          use Descripex

          api :quote, "Quote funding rate.",
            returns: %{type: :tuple, description: "{:ok, %{rate: float()}}"},
            returns_example: {:ok, %{rate: 10.95}}

          def quote, do: {:ok, %{rate: 10.95}}
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :quote, 0)
      contract = parse_contract(doc_text)

      assert doc_text =~ "## Returns"
      assert doc_text =~ "\\{:ok, %\\{rate: float()\\}\\} (`tuple`)"
      assert doc_text =~ "### Example"
      assert doc_text =~ "```elixir\n{:ok, %{rate: 10.95}}\n```"
      assert {:ok, _ast, []} = EarmarkParser.as_ast(doc_text)

      assert metadata.hints.returns_example == {:ok, %{rate: 10.95}}
      assert contract.returns_example == {:ok, %{rate: 10.95}}
    end

    test "renders returns section when only returns_example is provided" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenReturnsExampleOnly do
          use Descripex

          api :fetch, "Fetch data.",
            returns_example: {:error, :timeout}

          def fetch, do: {:error, :timeout}
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :fetch, 0)
      contract = parse_contract(doc_text)

      assert doc_text =~ "## Returns"
      assert doc_text =~ "### Example"
      assert doc_text =~ "```elixir\n{:error, :timeout}\n```"
      assert metadata.hints.returns_example == {:error, :timeout}
      assert contract.returns_example == {:error, :timeout}
    end

    test "does not render returns example when returns_example is absent" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenNoReturnsExample do
          use Descripex

          api :sum, "Add numbers.",
            returns: %{type: :integer, description: "Sum result"}

          def sum, do: 3
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :sum, 0)
      contract = parse_contract(doc_text)

      assert doc_text =~ "## Returns"
      refute doc_text =~ "### Example"
      refute Map.has_key?(metadata.hints, :returns_example)
      refute Map.has_key?(contract, :returns_example)
    end

    test "renders composes_with in doc text, hints, and contract" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenComposesWith do
          use Descripex

          api :execute, "Execute operation.",
            params: [
              input: [kind: :value, description: "Input"]
            ],
            composes_with: [:normalize, :persist]

          def execute(input), do: persist(normalize(input))
          def normalize(input), do: input
          def persist(input), do: {:ok, input}
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :execute, 1)
      contract = parse_contract(doc_text)

      assert doc_text =~ "## Composes With"
      assert doc_text =~ "  * `normalize`"
      assert doc_text =~ "  * `persist`"
      assert metadata.hints.composes_with == [:normalize, :persist]
      assert contract.composes_with == [:normalize, :persist]
    end
  end

  describe "manual @doc coexistence with api()" do
    test "manual @doc after api() overwrites doc text but preserves hints metadata" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocCoexistManual do
          use Descripex

          api :imbalance!, "Calculate orderbook imbalance (raises on error).",
            params: [
              orderbook: [kind: :exchange_data, description: "Orderbook data"],
              depth: [kind: :value, default: 10, description: "Depth levels"]
            ],
            returns: %{type: :float, description: "Imbalance ratio"}

          @doc "Bang variant of `imbalance/2`. Returns the float directly or raises on error."
          def imbalance!(orderbook, _depth \\\\ 10), do: orderbook[:ratio] || raise "no data"
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :imbalance!, 2)

      # Slot 4: manual @doc text wins (overwrites api()-generated text)
      assert doc_text == "Bang variant of `imbalance/2`. Returns the float directly or raises on error."
      refute doc_text =~ "## Parameters"
      refute doc_text =~ "## Returns"

      # Slot 5: hints metadata from api() survives untouched
      assert %{hints: hints} = metadata
      assert hints.description == "Calculate orderbook imbalance (raises on error)."
      assert hints.params.orderbook.kind == :exchange_data
      assert hints.params.depth.kind == :value
      assert hints.params.depth.default == 10
      assert hints.returns.type == :float
    end

    test "api() without subsequent manual @doc writes both slots" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocCoexistDefault do
          use Descripex

          api :ping, "Health check.",
            returns: %{type: :atom, description: "Always :pong"}

          def ping, do: :pong
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :ping, 0)

      # Slot 4: api()-generated text (has sections)
      assert doc_text =~ "Health check."
      assert doc_text =~ "## Returns"

      # Slot 5: hints metadata
      assert %{hints: hints} = metadata
      assert hints.description == "Health check."
      assert hints.returns.type == :atom
    end
  end

  describe "compile-time validation" do
    test "function with defaults compiles and validates" do
      docs =
        compile_and_fetch_docs("""
        defmodule ValidDefaults do
          use Descripex

          api :greet, "Greet with configurable excitement.",
            params: [
              name: [kind: :value, description: "Name"],
              enthusiasm: [kind: :value, default: 1, description: "Exclamation count"]
            ]

          def greet(name, enthusiasm \\\\ 1) do
            "Hello \#{name}" <> String.duplicate("!", enthusiasm)
          end
        end
        """)

      {_, _, _, _, metadata} = find_func_doc(docs, :greet, 2)

      assert %{hints: %{params: params}} = metadata
      assert Map.has_key?(params, :name)
      assert Map.has_key?(params, :enthusiasm)
    end

    test "multi-clause function validates against clause with named params" do
      docs =
        compile_and_fetch_docs("""
        defmodule ValidMultiClause do
          use Descripex

          api :process, "Process a list.",
            params: [
              items: [kind: :value, description: "Items to process"]
            ]

          def process([]), do: []
          def process(items) when is_list(items), do: items
        end
        """)

      {_, _, _, _, metadata} = find_func_doc(docs, :process, 1)

      assert %{hints: %{params: %{items: _}}} = metadata
    end

    test "multi-arity function validates against matching arity clause" do
      docs =
        compile_and_fetch_docs("""
        defmodule ValidMultiArity do
          use Descripex

          api :fetch, "Fetch by list.",
            params: [
              list: [kind: :value, description: "List of items"]
            ]

          def fetch(list) when is_list(list), do: list
          def fetch(map, key) when is_map(map), do: Map.get(map, key)
        end
        """)

      # api() attaches hints to the immediately following def (arity 1)
      {_, _, _, _, metadata} = find_func_doc(docs, :fetch, 1)
      assert %{hints: %{params: %{list: _}}} = metadata
    end

    test "multi-arity with different param names at same position compiles" do
      docs =
        compile_and_fetch_docs("""
        defmodule ValidMultiArityDiffNames do
          use Descripex

          api :convert, "Convert a map.",
            params: [
              map: [kind: :value, description: "Map to convert"],
              key: [kind: :value, description: "Key to extract"]
            ]

          def convert(list) when is_list(list), do: list
          def convert(map, key) when is_map(map), do: Map.get(map, key)
        end
        """)

      # api() attaches hints to the immediately following def (arity 1)
      # but validates declared params against arity-2 clause successfully
      {_, _, _, _, metadata} = find_func_doc(docs, :convert, 1)
      assert %{hints: %{params: %{map: _, key: _}}} = metadata
    end

    test "multi-arity reports max arity in __api__/0" do
      [{mod, _}] =
        Code.compile_string("""
        defmodule MultiArityApi do
          use Descripex

          api :process, "Process data.",
            params: [
              data: [kind: :value, description: "Data input"]
            ]

          def process(data) when is_list(data), do: data
          def process(data, opts) when is_list(data), do: {data, opts}
        end
        """)

      [entry] = mod.__api__()
      assert entry.name == :process
      assert entry.arity == 2
    after
      :code.purge(MultiArityApi)
      :code.delete(MultiArityApi)
    end

    test "multi-arity with defaults still validates correctly" do
      docs =
        compile_and_fetch_docs("""
        defmodule MultiArityDefaults do
          use Descripex

          api :greet, "Greet someone.",
            params: [
              name: [kind: :value, description: "Name to greet"]
            ]

          def greet(name, enthusiasm \\\\ 1) do
            "Hello \#{name}" <> String.duplicate("!", enthusiasm)
          end
        end
        """)

      {_, _, _, _, metadata} = find_func_doc(docs, :greet, 2)
      assert %{hints: %{params: %{name: _}}} = metadata
    end

    test "namespace appears in moduledoc metadata" do
      docs =
        compile_and_fetch_docs("""
        defmodule ValidNamespace do
          @moduledoc "Test module."
          use Descripex, namespace: "/testing"

          api :ping, "Ping."
          def ping, do: :pong
        end
        """)

      {:docs_v1, _, _, _, _, moduledoc_meta, _} = docs
      assert moduledoc_meta[:namespace] == "/testing"
    end

    test "raises CompileError for missing function" do
      assert_raise CompileError, ~r/api declaration for :missing has no matching def/, fn ->
        Code.compile_string("""
        defmodule InvalidMissing do
          use Descripex

          api :missing, "Missing function.",
            params: [x: [kind: :value, description: "X"]]

          def other_func(x), do: x
        end
        """)
      end
    after
      :code.purge(InvalidMissing)
      :code.delete(InvalidMissing)
    end

    test "raises CompileError for param name mismatch" do
      assert_raise CompileError, ~r/api :add param :x .* doesn't match def param :a/, fn ->
        Code.compile_string("""
        defmodule InvalidParamName do
          use Descripex

          api :add, "Add numbers.",
            params: [
              x: [kind: :value, description: "First"],
              y: [kind: :value, description: "Second"]
            ]

          def add(a, b), do: a + b
        end
        """)
      end
    after
      :code.purge(InvalidParamName)
      :code.delete(InvalidParamName)
    end

    test "composes_with validates when referenced functions exist in module" do
      docs =
        compile_and_fetch_docs("""
        defmodule ValidComposesWith do
          use Descripex

          api :execute, "Execute operation.",
            composes_with: [:normalize, :persist]

          def execute(input), do: persist(normalize(input))
          def normalize(input), do: input
          def persist(input), do: {:ok, input}
        end
        """)

      {_, _, _, _, metadata} = find_func_doc(docs, :execute, 1)
      assert metadata.hints.composes_with == [:normalize, :persist]
    end

    test "raises CompileError when composes_with references missing function" do
      assert_raise CompileError,
                   ~r/api :execute composes_with function :missing has no matching def in module/,
                   fn ->
                     Code.compile_string("""
                     defmodule InvalidComposesWithMissing do
                       use Descripex

                       api :execute, "Execute operation.",
                         composes_with: [:missing]

                       def execute(input), do: input
                     end
                     """)
                   end
    after
      :code.purge(InvalidComposesWithMissing)
      :code.delete(InvalidComposesWithMissing)
    end

    test "raises CompileError when composes_with contains non-atom entry" do
      assert_raise CompileError,
                   ~r/api :execute composes_with entries must be atoms, got: "normalize"/,
                   fn ->
                     Code.compile_string("""
                     defmodule InvalidComposesWithType do
                       use Descripex

                       api :execute, "Execute operation.",
                         composes_with: ["normalize"]

                       def execute(input), do: input
                     end
                     """)
                   end
    after
      :code.purge(InvalidComposesWithType)
      :code.delete(InvalidComposesWithType)
    end
  end

  defp compile_warnings(body) do
    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      Code.compile_string(
        """
        defmodule ApiDiagnostics do
          use Descripex
          #{body}
        end
        """,
        "diagnostics.ex"
      )
    end)
  after
    :code.purge(ApiDiagnostics)
    :code.delete(ApiDiagnostics)
  end

  describe "api declaration diagnostics" do
    test "a pattern does not hide a mismatch with a named clause" do
      for pattern <- ["[]", "_empty"] do
        clauses = """
        def run(#{pattern}, :empty), do: []
        def run(items, :full), do: items
        """

        warning = compile_warnings(~s|api(:run, "Run", params: [wrong: []])| <> "\n" <> clauses)
        assert warning =~ "api :run param :wrong at position 0 doesn't match def param :items"
        assert warning =~ "diagnostics.ex:3"
        refute compile_warnings(~s|api(:run, "Run", params: [items: []])| <> "\n" <> clauses) =~ "diagnostics.ex"
      end
    end

    test "unnamed patterns and ignored aliases remain wildcards" do
      refute compile_warnings("""
             api(:run, "Run", params: [items: []])
             def run([]), do: []
             def run(%{} = _user), do: :map
             def run(_), do: :other
             """) =~ "diagnostics.ex"
    end

    test "all named clauses still reject a mismatch" do
      assert_raise CompileError, ~r/api :run param :wrong .* doesn't match def param :items/, fn ->
        compile_warnings("""
        api(:run, "Run", params: [wrong: []])
        def run(items) when is_list(items), do: items
        def run(value), do: value
        """)
      end
    end

    test "destructured aliases on either side warn only on mismatches" do
      for arg <- ["%{id: id} = user", "user = %{id: id}", "%{id: id} = %{a: _} = user"] do
        definition = "def run(#{arg}), do: {id, user}"
        warning = compile_warnings(~s|api(:run, "Run", params: [id: []])| <> "\n" <> definition)
        assert warning =~ "api :run param :id at position 0 doesn't match def param :user"
        assert warning =~ "diagnostics.ex:3"
        refute compile_warnings(~s|api(:run, "Run", params: [user: []])| <> "\n" <> definition) =~ "diagnostics.ex"
      end
    end

    test "a bodiless head supplies names missing from the implementation clauses" do
      refute compile_warnings(~S"""
             api(:run, "R", params: [items: [], opts: []])
             def run(items, opts \\ [])
             def run([], _), do: 1
             def run([_ | _] = l, _), do: l
             """) =~ "diagnostics.ex"
    end

    test "default dispatchers cannot supply synthetic parameter names" do
      definition = ~S|def run(a, b, c \\ nil), do: {a, b, c}|

      refute compile_warnings(~s|api(:run, "Run", params: [a: [], b: [], c: []])| <> "\n" <> definition) =~
               "diagnostics.ex"

      for {params, expected} <- [
            {"x0: []", ":x0 at position 0 doesn't match def param :a"},
            {"a: [], x1: []", ":x1 at position 1 doesn't match def param :b"}
          ] do
        error =
          assert_raise CompileError, fn ->
            compile_warnings(~s|api(:run, "Run", params: [#{params}])| <> "\n" <> definition)
          end

        assert error.description =~ expected
      end
    end

    test "only repeated declarations for the same arity warn at the later api line" do
      warning =
        compile_warnings("""
        api(:run, "Empty")
        def run([]), do: []
        api(:run, "Other")
        def run(items), do: items
        """)

      assert warning =~ "duplicate api() declaration for run/1"
      assert warning =~ "diagnostics.ex:5"

      refute compile_warnings("""
             api(:new, "Two")
             def new(a, b), do: {a, b}
             api(:new, "Four")
             def new(a, b, c, d), do: {a, b, c, d}
             """) =~ "diagnostics.ex"
    end
  end

  describe "declaration binding" do
    alias Descripex.Test.PerArityFixture

    test "keeps separate contracts, real defaults and declaration order" do
      entries = PerArityFixture.__api__()

      assert Enum.map(entries, &{&1.name, &1.arity, &1.defaults}) ==
               [{:new, 2, 0}, {:new, 4, 0}, {:lookup, 2, 1}, {:lookup, 3, 0}]

      [pair, four, _, scoped] = entries
      assert pair.param_order == [:key, :value]
      assert four.param_order == [:a, :b, :c, :d]
      assert PerArityFixture.__api__(:new) == four
      assert PerArityFixture.__api__(:lookup) == scoped

      docs = Code.fetch_docs(PerArityFixture)
      assert find_func_doc(docs, :new, 3) == nil
      rows = docs |> moduledoc_text() |> String.split("\n") |> Enum.filter(&String.starts_with?(&1, "| `"))

      assert rows ==
               Enum.map(entries, fn entry ->
                 "| `#{entry.name}` | #{entry.arity} | #{entry.hints.description} | - |"
               end)

      for entry <- entries do
        {_, _, _, %{"en" => prose}, %{hints: hints}} = find_func_doc(docs, entry.name, entry.arity)
        assert String.starts_with?(prose, entry.hints.description)
        assert hints == Descripex.normalize_for_doc_compare(entry.hints)
      end
    end

    test "reports excess params at the declaration even with a larger overload" do
      error =
        assert_raise CompileError, ~r/declares 2 params but def run\/1 accepts only 1/, fn ->
          Code.compile_string("""
          defmodule ExcessParams do
            use Descripex
            api(:run, "One", params: [x: [], y: []])
            def run(x), do: x
            api(:run, "Two")
            def run(x, y), do: {x, y}
          end
          """)
        end

      assert error.line == 3
    end

    test "stacked declarations warn at the overwritten line and bind later definitions" do
      {entries, warning} =
        ExUnit.CaptureIO.with_io(:stderr, fn ->
          [{module, _}] =
            Code.compile_string(
              """
              defmodule StackedApi do
                use Descripex
                api(:one, "One")
                api(:two, "Two")
                def one(x, y \\\\ nil), do: {x, y}
                def two, do: 2
              end
              """,
              "stacked.ex"
            )

          module.__api__()
        end)

      assert warning =~ "stacked api() overwrites the unconsumed @doc for :one"
      assert warning =~ "stacked.ex:3"
      assert [%{name: :one, arity: 2, defaults: 1}, %{name: :two, arity: 0}] = entries
    after
      :code.purge(StackedApi)
      :code.delete(StackedApi)
    end

    test "binds child_spec generated before the declaration" do
      docs =
        compile_and_fetch_docs("""
        defmodule GeneratedChild do
          use Descripex
          use GenServer
          @impl true
          def init(state), do: {:ok, state}
          api(:child_spec, "Build a child.", params: [init_arg: []])
        end
        """)

      assert {_, _, _, _, %{hints: %{description: "Build a child."}}} = find_func_doc(docs, :child_spec, 1)
    end

    test "a private helper before a definition leaves other declarations' arities intact" do
      docs =
        compile_and_fetch_docs("""
        defmodule HelperBefore do
          use Descripex
          api(:run, "One")
          defp helper(x), do: x
          def run(x), do: helper(x)
          api(:run, "Two")
          def run(x, y), do: {x, y}
        end
        """)

      assert {_, _, _, _, %{hints: %{description: "One"}}} = find_func_doc(docs, :run, 1)
      assert {_, _, _, _, %{hints: %{description: "Two"}}} = find_func_doc(docs, :run, 2)
      assert moduledoc_text(docs) =~ "| `run` | 1 | One |"
    end

    test "unbound declarations share only the arities left after direct matches" do
      docs =
        compile_and_fetch_docs("""
        defmodule UnclaimedArities do
          use Descripex
          def run(x), do: x
          def run(x, y, z), do: {x, y, z}
          api(:run, "One")
          @doc "Helper"
          def unrelated, do: :ok
          api(:run, "Two")
          def run(x, y), do: {x, y}
          api(:run, "Three")
        end
        """)

      for {arity, description} <- [{1, "One"}, {2, "Two"}, {3, "Three"}] do
        assert {_, _, _, _, %{hints: %{description: ^description}}} = find_func_doc(docs, :run, arity)
      end
    end

    test "a single declaration covers arities separated by a private helper" do
      docs =
        compile_and_fetch_docs("""
        defmodule HelperBetween do
          use Descripex
          api(:run, "Both")
          def run(x), do: helper(x)
          defp helper(x), do: x
          def run(x, y), do: {x, y}
        end
        """)

      for arity <- 1..2 do
        assert {_, _, _, _, %{hints: %{description: "Both"}}} = find_func_doc(docs, :run, arity)
      end

      assert moduledoc_text(docs) =~ "| `run` | 2 | Both |"
    end

    test "rejects unexpected compiler doc rows" do
      assert_raise CompileError, ~r/unexpected compiler doc entry for run\/0/, fn ->
        compile_and_fetch_docs("""
        defmodule UnexpectedDoc do
          use Descripex
          api(:run, "Run")
          def run, do: :ok
          {set, _} = :elixir_module.data_tables(__MODULE__)
          :ets.insert(set, {{:function, :run, 0}, :unexpected})
        end
        """)
      end
    end

    test "evaluates descriptions and options once" do
      Code.compile_string("""
      defmodule SingleEvaluation do
        use Descripex
        api(:ping, (send(self(), :ping); "Ping"))
        def ping, do: :pong
        api(:run, (send(self(), :description); "Run"),
          params: [x: [default: (send(self(), :param); nil)]], opts: [flag: [default: nil]])
        def run(x), do: x
        emit_api(:other, (send(self(), :other); "Other"), (send(self(), :opts); []))
        def other, do: :ok
      end
      """)

      for tag <- [:ping, :description, :param, :other, :opts] do
        assert_received ^tag
        refute_received ^tag
      end
    after
      :code.purge(SingleEvaluation)
      :code.delete(SingleEvaluation)
    end

    test "renders explicit nil defaults in both sections" do
      prose =
        Descripex.generate_doc("Run",
          params: [x: [description: "Input", default: nil]],
          opts: [flag: [description: "Flag", default: nil]]
        )

      assert prose =~ "`x` - Input (default: `nil`)"
      assert prose =~ "`flag` - Flag (default: `nil`)"
    end

    test "namespace works without imported if and empty modules keep their docs" do
      docs =
        compile_and_fetch_docs("""
        defmodule EmptyApi do
          import Kernel, except: [if: 2]
          use Descripex, namespace: "/empty"
          @moduledoc "Empty."
        end
        """)

      assert moduledoc_text(docs) == "Empty."
      assert {:docs_v1, _, _, _, _, %{namespace: "/empty"}, _} = docs
    end
  end

  describe "multi-arity BEAM docs chunk behavior" do
    test "all arities have hints in BEAM docs chunk for 2-arity function" do
      docs =
        compile_and_fetch_docs("""
        defmodule MultiArityHintsChunk do
          use Descripex

          api :greet, "Say hello.",
            params: [
              name: [kind: :value, description: "Name"],
              opts: [kind: :value, default: [], description: "Options"]
            ]

          def greet(name), do: greet(name, [])
          def greet(name, opts), do: "Hello \#{name} \#{inspect(opts)}"
        end
        """)

      for arity <- 1..2 do
        {_, _, _, _, meta} = find_func_doc(docs, :greet, arity)
        assert %{hints: %{params: %{name: _}}} = meta, "greet/#{arity} missing hints"
      end
    end

    test "all arities have hints in BEAM docs chunk for 3-arity function" do
      docs =
        compile_and_fetch_docs("""
        defmodule MultiArityHints3 do
          use Descripex

          api :greet, "Say hello.",
            params: [
              name: [kind: :value, description: "Name"],
              greeting: [kind: :value, default: "Hello", description: "Greeting prefix"],
              opts: [kind: :value, default: [], description: "Options"]
            ]

          @doc "Greets someone."
          def greet(name), do: greet(name, "Hello", [])
          def greet(name, greeting), do: greet(name, greeting, [])
          def greet(name, greeting, _opts), do: "\#{greeting} \#{name}"
        end
        """)

      for arity <- 1..3 do
        {_, _, _, _, meta} = find_func_doc(docs, :greet, arity)
        assert %{hints: hints} = meta, "greet/#{arity} missing hints in metadata"
        assert hints.description == "Say hello."
        assert hints.params.name.kind == :value
      end
    end

    test "__api__/0 reports max arity with correct hints for true multi-arity" do
      [{mod, _}] =
        Code.compile_string("""
        defmodule MultiArityApiHints do
          use Descripex

          api :greet, "Say hello.",
            params: [
              name: [kind: :value, description: "Name"],
              opts: [kind: :value, default: [], description: "Options"]
            ]

          def greet(name), do: greet(name, [])
          def greet(name, opts), do: "Hello \#{name} \#{inspect(opts)}"
        end
        """)

      [entry] = mod.__api__()
      assert entry.name == :greet
      assert entry.arity == 2
      assert entry.hints.description == "Say hello."
      assert entry.hints.params.name.kind == :value
      assert entry.hints.params.opts.kind == :value
    after
      :code.purge(MultiArityApiHints)
      :code.delete(MultiArityApiHints)
    end
  end

  describe "moduledoc API Functions table generation" do
    test "appends API Functions table to existing moduledoc text" do
      docs =
        compile_and_fetch_docs("""
        defmodule ModuledocTableAppend do
          @moduledoc "Public API for quote helpers."
          use Descripex

          api :quote, "Returns a quote.",
            params: [
              symbol: [kind: :value, description: "Asset symbol"],
              snapshot: [kind: :exchange_data, description: "Orderbook snapshot"]
            ]

          def quote(_symbol, _snapshot), do: {:ok, 1.0}

          api :ping, "Health check."
          def ping, do: :pong
        end
        """)

      text = moduledoc_text(docs)

      assert text =~ "Public API for quote helpers."
      assert text =~ "## API Functions"
      assert text =~ "| Function | Arity | Description | Param Kinds |"
      assert text =~ "| `quote` | 2 | Returns a quote. | `symbol: value`, `snapshot: exchange_data` |"
      assert text =~ "| `ping` | 0 | Health check. | - |"
    end

    test "preserves namespace metadata when appending API Functions table" do
      docs =
        compile_and_fetch_docs("""
        defmodule ModuledocNamespacePreserved do
          @moduledoc "Namespaced module."
          use Descripex, namespace: "/testing"

          api :ping, "Ping."
          def ping, do: :pong
        end
        """)

      {:docs_v1, _, _, _, _, moduledoc_meta, _} = docs
      text = moduledoc_text(docs)

      assert moduledoc_meta[:namespace] == "/testing"
      assert text =~ "Namespaced module."
      assert text =~ "## API Functions"
      assert text =~ "| `ping` | 0 | Ping. | - |"
    end

    test "leaves @moduledoc false unchanged" do
      docs =
        compile_and_fetch_docs("""
        defmodule ModuledocHiddenPreserved do
          @moduledoc false
          use Descripex

          api :ping, "Ping."
          def ping, do: :pong
        end
        """)

      assert moduledoc_text(docs) == false
    end

    test "generates table when moduledoc is nil" do
      docs =
        compile_and_fetch_docs("""
        defmodule ModuledocNilGetsTable do
          @moduledoc nil
          use Descripex

          api :ping, "Ping."
          def ping, do: :pong
        end
        """)

      text = moduledoc_text(docs)

      assert is_binary(text)
      assert text =~ "## API Functions"
      assert text =~ "| `ping` | 0 | Ping. | - |"
    end
  end

  describe "schema option" do
    @tag :schema
    test "schema: in params produces JSON Schema in hints" do
      docs =
        compile_and_fetch_docs("""
        defmodule SchemaBasicParams do
          use Descripex

          api :add, "Add two numbers.",
            params: [
              a: [kind: :value, description: "First number", schema: float()],
              b: [kind: :value, description: "Second number", schema: integer()]
            ]

          def add(a, b), do: a + b
        end
        """)

      {_, _, _, _, metadata} = find_func_doc(docs, :add, 2)

      assert %{hints: hints} = metadata
      assert hints.params.a.schema == %{"type" => "number"}
      assert hints.params.b.schema == %{"type" => "integer"}
    end

    @tag :schema
    test "schema: in opts produces JSON Schema in hints" do
      docs =
        compile_and_fetch_docs("""
        defmodule SchemaOpts do
          use Descripex

          api :fetch, "Fetch data.",
            params: [
              id: [kind: :value, description: "Record ID", schema: String.t()]
            ],
            opts: [
              limit: [type: :integer, default: 10, description: "Max results", schema: pos_integer()]
            ]

          def fetch(_id, _opts \\\\ []), do: {:ok, []}
        end
        """)

      {_, _, _, _, metadata} = find_func_doc(docs, :fetch, 2)

      assert %{hints: hints} = metadata
      assert hints.params.id.schema == %{"type" => "string"}
      assert hints.opts.limit.schema == %{"type" => "integer", "minimum" => 1}
    end

    @tag :schema
    test "complex schema types: maps, lists, enums" do
      docs =
        compile_and_fetch_docs("""
        defmodule SchemaComplex do
          use Descripex

          api :process, "Process data.",
            params: [
              items: [kind: :value, description: "Item list", schema: [String.t()]],
              side: [kind: :value, description: "Trade side", schema: :buy | :sell],
              config: [kind: :value, description: "Config map", schema: %{name: String.t(), count: integer()}]
            ]

          def process(_items, _side, _config), do: :ok
        end
        """)

      {_, _, _, _, metadata} = find_func_doc(docs, :process, 3)

      assert %{hints: hints} = metadata
      assert hints.params.items.schema == %{"type" => "array", "items" => %{"type" => "string"}}
      assert hints.params.side.schema == %{"type" => "string", "enum" => ["buy", "sell"]}

      assert hints.params.config.schema == %{
               "type" => "object",
               "properties" => %{
                 "name" => %{"type" => "string"},
                 "count" => %{"type" => "integer"}
               },
               "required" => ["name", "count"],
               "additionalProperties" => false
             }
    end

    @tag :schema
    test "params without schema: are backwards compatible" do
      docs =
        compile_and_fetch_docs("""
        defmodule SchemaBackcompat do
          use Descripex

          api :ping, "Health check.",
            params: [
              target: [kind: :value, description: "Target host"]
            ]

          def ping(_target), do: :pong
        end
        """)

      {_, _, _, _, metadata} = find_func_doc(docs, :ping, 1)

      assert %{hints: hints} = metadata
      refute Map.has_key?(hints.params.target, :schema)
    end

    @tag :schema
    test "unconvertible map fields survive runtime enrichment and are reported" do
      alias Descripex.Test.SchemaUnconvertible

      entry = SchemaUnconvertible.__api__(:store)
      refute Map.has_key?(entry.hints.params.words, :schema)

      assert [%{function: :store, param: :words, reason: :unconvertible, spec_type: type}] =
               Descripex.typeless_params([SchemaUnconvertible])

      assert type =~ "non_neg_integer()"
    end

    test "literal schemas use the spec conversion pipeline across all sections" do
      docs =
        compile_and_fetch_docs("""
        defmodule SchemaParity do
          use Descripex
          api(:run, "Run.", params: [id: [schema: integer() | String.t()], mod: [schema: module()]],
            opts: [tags: [schema: nonempty_list(atom() | String.t())],
                   uuid: [schema: %{"type" => "string", "format" => "uuid"}]],
            returns: %{schema: [module(), ...]})
          def run(_id, _mod, _opts), do: []
        end
        """)

      {_, _, _, _, %{hints: hints}} = find_func_doc(docs, :run, 3)
      string = %{"type" => "string"}
      array = %{"type" => "array", "items" => string}
      assert hints.params.id.schema == %{"anyOf" => [%{"type" => "integer"}, string]}
      assert hints.params.mod.schema == string
      assert hints.opts.tags.schema == array
      assert hints.opts.uuid.schema == %{"type" => "string", "format" => "uuid"}
      assert hints.returns.schema == array
    end

    test "dynamic sections and details coexist with literal schemas" do
      docs =
        compile_and_fetch_docs("""
        defmodule SchemaDynamic do
          use Descripex
          @shared_params [id: [kind: :value]]
          details = [type: :integer]
          api(:run, "Run.", params: @shared_params, opts: [limit: details, mode: [schema: atom() | String.t()]],
            returns: %{schema: %{"items" => %{"type" => "integer"}}})
          def run(_id, _opts), do: []
        end
        """)

      {_, _, _, _, %{hints: hints}} = find_func_doc(docs, :run, 2)
      assert hints.params.id.kind == :value
      assert hints.opts.limit.type == :integer
      assert hints.opts.mode.schema == %{"type" => "string"}
      assert hints.returns.schema == %{"items" => %{"type" => "integer"}}
    end

    test "invalid type reports the api call site" do
      error =
        assert_raise CompileError, ~r/cannot convert schema: pid\(\)/, fn ->
          Code.compile_string(
            """
            defmodule SchemaInvalid do
              use Descripex
              api(:run, "Run.", returns: %{schema: pid()})
            end
            """,
            "invalid_schema.ex"
          )
        end

      assert error.file == "invalid_schema.ex"
      assert error.line == 3
    end

    @tag :schema
    test "schema appears in __api__/0 output" do
      [{mod, _}] =
        Code.compile_string("""
        defmodule SchemaApiIntrospect do
          use Descripex

          api :calc, "Calculate.",
            params: [
              value: [kind: :value, description: "Input value", schema: float()]
            ]

          def calc(_value), do: 0.0
        end
        """)

      [entry] = mod.__api__()
      assert entry.hints.params.value.schema == %{"type" => "number"}
    after
      :code.purge(SchemaApiIntrospect)
      :code.delete(SchemaApiIntrospect)
    end

    @tag :schema
    test "__api__/0 hints and the doc chunk diverge on spec-injected schema, reconciled by normalize_for_doc_compare/1" do
      # AnnotatedFixture.add/2 has schema-less params with @spec add(number(), number()):
      # __api__/0 enriches them with spec-derived schemas at runtime, but the
      # compile-time doc chunk does not. Pins Option B (the asymmetry is intentional)
      # AND the normalizer contract. Uses an on-disk fixture because runtime spec
      # enrichment needs Code.Typespec.fetch_specs/1, which returns :error for
      # Code.compile_string modules (no persisted spec chunk).
      alias Descripex.Test.AnnotatedFixture

      api_hints = AnnotatedFixture.__api__(:add).hints

      {:docs_v1, _, _, _, _, _, func_docs} = Code.fetch_docs(AnnotatedFixture)

      {_, _, _, _, metadata} =
        Enum.find(func_docs, fn
          {{:function, :add, 2}, _, _, _, _} -> true
          _ -> false
        end)

      meta_hints = metadata.hints

      # Asymmetry: __api__/0 gained the spec-derived schema, the doc chunk did not.
      assert api_hints.params.a.schema == %{"type" => "number"}
      refute Map.has_key?(meta_hints.params.a, :schema)
      refute api_hints == meta_hints

      # Normalizer reconciles: equal once schema is stripped from both surfaces.
      assert Descripex.normalize_for_doc_compare(api_hints) ==
               Descripex.normalize_for_doc_compare(meta_hints)
    end

    @tag :schema
    test "normalize_for_doc_compare/1 strips author-declared schemas from params, opts, and returns" do
      # Author-declared schemas are indistinguishable from spec-injected ones, so
      # the normalizer drops them too — documenting that it is a blanket strip.
      # Hand-built in the post-conversion hints shape (schema values are already
      # JSON Schema maps), since `schema: float()` syntax only works in the macro.
      hints = %{
        description: "Fetch data.",
        params: %{id: %{kind: :value, description: "Record ID", schema: %{"type" => "string"}}},
        opts: %{
          limit: %{
            type: :integer,
            default: 10,
            description: "Max results",
            schema: %{"type" => "integer", "minimum" => 1}
          }
        },
        returns: %{type: :float, description: "Result", schema: %{"type" => "number"}}
      }

      normalized = Descripex.normalize_for_doc_compare(hints)

      refute Map.has_key?(normalized.params.id, :schema)
      refute Map.has_key?(normalized.opts.limit, :schema)
      refute Map.has_key?(normalized.returns, :schema)

      # Non-schema fields are untouched.
      assert normalized.params.id.description == "Record ID"
      assert normalized.opts.limit.type == :integer
      assert normalized.returns.type == :float
    end

    @tag :schema
    test "normalize_for_doc_compare/1 is a no-op on hints with no params/opts/returns" do
      hints = Descripex.build_hints("Just a description.", [])
      assert Descripex.normalize_for_doc_compare(hints) == hints
    end

    @tag :schema
    test "schema: in returns produces JSON Schema in hints" do
      docs =
        compile_and_fetch_docs("""
        defmodule SchemaReturns do
          use Descripex

          api :calc, "Calculate.",
            params: [
              value: [kind: :value, description: "Input"]
            ],
            returns: %{type: :float, description: "Result", schema: float()}

          def calc(_value), do: 0.0
        end
        """)

      {_, _, _, _, metadata} = find_func_doc(docs, :calc, 1)

      assert %{hints: hints} = metadata
      assert hints.returns.schema == %{"type" => "number"}
      assert hints.returns.type == :float
      assert hints.returns.description == "Result"
    end

    @tag :schema
    test "returns without schema: is backwards compatible" do
      docs =
        compile_and_fetch_docs("""
        defmodule SchemaReturnsBackcompat do
          use Descripex

          api :ping, "Ping.",
            returns: %{type: :atom, description: "Always :pong"}

          def ping, do: :pong
        end
        """)

      {_, _, _, _, metadata} = find_func_doc(docs, :ping, 0)

      assert %{hints: hints} = metadata
      refute Map.has_key?(hints.returns, :schema)
      assert hints.returns.type == :atom
    end

    @tag :schema
    test "returns schema appears in __api__/0 output" do
      [{mod, _}] =
        Code.compile_string("""
        defmodule SchemaReturnsApi do
          use Descripex

          api :calc, "Calculate.",
            params: [
              value: [kind: :value, description: "Input"]
            ],
            returns: %{type: :float, description: "Result", schema: float()}

          def calc(_value), do: 0.0
        end
        """)

      [entry] = mod.__api__()
      assert entry.hints.returns.schema == %{"type" => "number"}
    after
      :code.purge(SchemaReturnsApi)
      :code.delete(SchemaReturnsApi)
    end

    @tag :schema
    test "schema appears in contract block" do
      docs =
        compile_and_fetch_docs("""
        defmodule SchemaContract do
          use Descripex

          api :calc, "Calculate.",
            params: [
              value: [kind: :value, description: "Input", schema: number()]
            ],
            returns: %{type: :float, description: "Result"}

          def calc(_value), do: 0.0
        end
        """)

      {_, _, _, %{"en" => doc_text}, _} = find_func_doc(docs, :calc, 1)

      contract = parse_contract(doc_text)
      assert contract.params.value.schema == %{"type" => "number"}
    end

    @tag :schema
    test "returns schema appears in contract block" do
      docs =
        compile_and_fetch_docs("""
        defmodule SchemaReturnsContract do
          use Descripex

          api :calc, "Calculate.",
            params: [
              value: [kind: :value, description: "Input"]
            ],
            returns: %{type: :float, description: "Result", schema: float()}

          def calc(_value), do: 0.0
        end
        """)

      {_, _, _, %{"en" => doc_text}, _} = find_func_doc(docs, :calc, 1)

      contract = parse_contract(doc_text)
      assert contract.returns.schema == %{"type" => "number"}
    end
  end

  describe "spec conversion edge cases" do
    alias Descripex.Test.SpecEdgeFixture

    test "empty map schemas match spec conversion and nil leaves inference enabled" do
      hints = SpecEdgeFixture.__api__(:empty_maps).hints
      assert hints.params.inferred.schema == %{"type" => "object", "properties" => %{}, "additionalProperties" => false}
      assert hints.params.explicit.schema == hints.params.inferred.schema
      refute Map.has_key?(hints.returns, :schema)
    end

    test "an unbounded var stays unconstrained alongside a variable named var" do
      params = SpecEdgeFixture.__api__(:unbounded).hints.params
      refute Map.has_key?(params.free, :schema)
      assert params.constrained.schema == %{"type" => "integer"}
      assert Enum.any?(Descripex.typeless_params([SpecEdgeFixture]), &match?(%{param: :free, reason: :no_type_info}, &1))
    end

    test "named args and bounded variables resolve, recursive bounds terminate" do
      params = SpecEdgeFixture.__api__(:bind).hints.params
      assert params.a.schema == %{"type" => "number"}
      assert params.b.schema == %{"type" => "string"}
      assert params.c.schema == %{"type" => "array", "items" => params.b.schema}
      refute Map.has_key?(SpecEdgeFixture.__api__(:recursive).hints.params.tree, :schema)
    end

    test "overloads retain both signatures and combine only fully typed positions" do
      entry = SpecEdgeFixture.__api__(:pick)

      assert String.split(entry.spec, "\n") == [
               "pick(integer(), atom(), integer(), atom()) :: :ok",
               "pick(String.t(), String.t(), term(), {atom(), integer()}) :: :ok"
             ]

      params = entry.hints.params
      assert params.id.schema == %{"anyOf" => [%{"type" => "integer"}, %{"type" => "string"}]}
      assert params.label.schema == %{"type" => "string"}
      refute Map.has_key?(params.data, :schema)
      refute Map.has_key?(params.handle, :schema)
    end

    test "nullable and list unions convert, exchange data and explicit schemas stay out of diagnostics" do
      params = SpecEdgeFixture.__api__(:parse).hints.params
      assert params.nullable.schema == %{"anyOf" => [%{"type" => "integer"}, %{"type" => "string"}]}
      assert params.labels.schema == %{"type" => "array", "items" => %{"type" => "string"}}
      assert params.fetched.schema == %{"type" => "integer"}
      refute Map.has_key?(params.unknown, :schema)
      assert params.uuid.schema == %{"type" => "string", "format" => "uuid"}

      assert Map.new(Descripex.typeless_params([SpecEdgeFixture]), &{&1.param, &1.reason}) == %{
               free: :no_type_info,
               opaque: :unconvertible,
               unrestricted: :no_type_info,
               wildcard: :no_type_info,
               tree: :unconvertible,
               data: :no_type_info,
               handle: :unconvertible
             }
    end

    test "every supported opt type maps to its schema and unsupported types stay bare" do
      opts = SpecEdgeFixture.__api__(:configure).hints.opts

      assert Map.new(opts, fn {key, value} -> {key, value[:schema]} end) == %{
               atom: %{"type" => "string"},
               binary: %{"type" => "string"},
               boolean: %{"type" => "boolean"},
               float: %{"type" => "number"},
               integer: %{"type" => "integer"},
               map: %{"type" => "object"},
               neg_integer: %{"type" => "integer", "maximum" => -1},
               non_neg_integer: %{"type" => "integer", "minimum" => 0},
               number: %{"type" => "number"},
               pos_integer: %{"type" => "integer", "minimum" => 1},
               string: %{"type" => "string"},
               list: nil,
               list_or_map: nil,
               tuple: nil,
               unknown: nil
             }
    end
  end

  describe "typeless_params/1" do
    alias Descripex.Test.SpecTypedFixture
    alias Descripex.Test.SpecUnionFixture

    test "a module whose every kind:value param is typed reports nothing" do
      assert Descripex.typeless_params([SpecTypedFixture]) == []
    end

    test "a param whose @spec type json_spec cannot express is reported as :unconvertible" do
      handle =
        [SpecUnionFixture]
        |> Descripex.typeless_params()
        |> Enum.find(&(&1.param == :handle))

      assert handle.module == SpecUnionFixture
      assert handle.function == :store
      assert handle.arity == 3
      assert handle.reason == :unconvertible
      assert handle.spec_type == "{module(), keyword()}"
    end

    test "term()/any() is reported as :no_type_info, not :unconvertible" do
      anything =
        [SpecUnionFixture]
        |> Descripex.typeless_params()
        |> Enum.find(&(&1.param == :anything))

      # Nothing to advertise — skipping is correct, so it must NOT land in the
      # actionable class a CI gate would fail on.
      assert anything.reason == :no_type_info
      assert anything.spec_type == "term()"
    end

    test "a function with no @spec is reported as :no_spec with a nil spec_type" do
      value =
        [SpecUnionFixture]
        |> Descripex.typeless_params()
        |> Enum.find(&(&1.param == :value))

      assert value.function == :untyped
      assert value.reason == :no_spec
      assert value.spec_type == nil
    end

    test "params rescued by the list/union folds are absent" do
      reported =
        [SpecUnionFixture]
        |> Descripex.typeless_params()
        |> Enum.map(& &1.param)

      for param <- [:warm_paths, :languages, :tags, :mode, :label, :ratio] do
        refute param in reported
      end
    end

    test "a module without __api__/0 contributes nothing" do
      assert Descripex.typeless_params([Descripex.Test.NoDocs]) == []
    end

    test "the actionable class is filterable for a CI gate" do
      actionable =
        [SpecTypedFixture]
        |> Descripex.typeless_params()
        |> Enum.filter(&(&1.reason == :unconvertible))

      assert actionable == []
    end
  end

  describe "errors metadata" do
    test "atom errors render in doc and are included in hints" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenErrors do
          use Descripex

          api :divide, "Divide two numbers.",
            params: [
              a: [kind: :value, description: "Numerator"],
              b: [kind: :value, description: "Denominator"]
            ],
            errors: [:division_by_zero],
            returns: %{type: :float, description: "Result"}

          def divide(_a, 0), do: {:error, :division_by_zero}
          def divide(a, b), do: {:ok, a / b}
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :divide, 2)

      assert doc_text =~ "## Errors"
      assert doc_text =~ "  * `:division_by_zero`"
      assert {:ok, _ast, []} = EarmarkParser.as_ast(doc_text)
      assert %{hints: hints} = metadata
      assert hints.errors == [:division_by_zero]
    end

    test "no errors section is rendered when errors are not declared" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenNoErrors do
          use Descripex

          api :ping, "Ping."

          def ping, do: :pong
        end
        """)

      {_, _, _, %{"en" => doc_text}, _metadata} = find_func_doc(docs, :ping, 0)

      refute doc_text =~ "## Errors"
    end

    test "keyword errors render descriptions in doc and keep keyword hints" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenKeywordErrors do
          use Descripex

          api :find, "Find record.",
            errors: [not_found: "Record does not exist"]

          def find(_id), do: {:error, :not_found}
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :find, 1)

      assert doc_text =~ "## Errors"
      assert doc_text =~ "  * `:not_found` - Record does not exist"
      assert %{hints: hints} = metadata
      assert hints.errors == [not_found: "Record does not exist"]
    end

    test "mixed atom and keyword errors render in order and preserve hints" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenMixedErrors do
          use Descripex

          api :fetch, "Fetch record.",
            errors: [:timeout, not_found: "Record does not exist"]

          def fetch(_id), do: {:error, :timeout}
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :fetch, 1)

      assert doc_text =~ "## Errors"
      assert doc_text =~ "  * `:timeout`"
      assert doc_text =~ "  * `:not_found` - Record does not exist"
      assert doc_text =~ ~r/  \* `:timeout`\n  \* `:not_found` - Record does not exist/
      assert %{hints: hints} = metadata
      assert hints.errors == [:timeout, not_found: "Record does not exist"]
    end

    test "keyword error descriptions with braces are escaped and hints stay raw" do
      docs =
        compile_and_fetch_docs("""
        defmodule DocGenErrorBraces do
          use Descripex

          api :parse, "Parse input.",
            errors: [parse_error: "Returns {:error, reason}"]

          def parse(_input), do: {:error, :parse_error}
        end
        """)

      {_, _, _, %{"en" => doc_text}, metadata} = find_func_doc(docs, :parse, 1)

      assert doc_text =~ "  * `:parse_error` - Returns \\{:error, reason\\}"
      assert {:ok, _ast, []} = EarmarkParser.as_ast(doc_text)
      assert metadata.hints.errors == [parse_error: "Returns {:error, reason}"]
    end
  end
end
