defmodule Descripex.MCPTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  alias Descripex.Test.AnnotatedFixture
  alias Descripex.Test.ErrorsFixture
  alias Descripex.Test.MultiArityFixture
  alias Descripex.Test.PerArityFixture
  alias Descripex.Test.PlainFixture
  alias Descripex.Test.SchemaFixture
  alias Descripex.Test.SpecTypedFixture
  alias Descripex.Test.SpecUnionFixture
  alias Descripex.Test.V1
  alias Descripex.Test.V2

  describe "tools/1 basic" do
    test "returns tool definitions for annotated module" do
      tools = Descripex.MCP.tools([AnnotatedFixture])
      assert length(tools) == 2

      names = Enum.map(tools, & &1.name)
      assert "annotated_fixture__add" in names
      assert "annotated_fixture__greet" in names
    end

    test "each tool has name, description, and inputSchema" do
      [tool | _] = Descripex.MCP.tools([AnnotatedFixture])

      assert is_binary(tool.name)
      assert is_binary(tool.description)
      assert is_map(tool.inputSchema)
      assert tool.inputSchema.type == "object"
      assert is_map(tool.inputSchema.properties)
      assert is_list(tool.inputSchema.required)
    end

    test "returns empty list for unannotated module" do
      assert Descripex.MCP.tools([PlainFixture]) == []
    end

    test "returns empty list for empty module list" do
      assert Descripex.MCP.tools([]) == []
    end
  end

  describe "tools/1 inputSchema" do
    test "params without defaults are required" do
      tools = Descripex.MCP.tools([AnnotatedFixture])
      add = Enum.find(tools, &(&1.name == "annotated_fixture__add"))

      assert "a" in add.inputSchema.required
      assert "b" in add.inputSchema.required
    end

    test "params with defaults are not required" do
      tools = Descripex.MCP.tools([AnnotatedFixture])
      greet = Enum.find(tools, &(&1.name == "annotated_fixture__greet"))

      assert "name" in greet.inputSchema.required
      refute "prefix" in greet.inputSchema.required
    end

    test "param descriptions flow into properties" do
      tools = Descripex.MCP.tools([AnnotatedFixture])
      add = Enum.find(tools, &(&1.name == "annotated_fixture__add"))

      assert add.inputSchema.properties.a["description"] == "First number"
      assert add.inputSchema.properties.b["description"] == "Second number"
    end

    test "schema annotations produce typed JSON Schema properties" do
      tools = Descripex.MCP.tools([SchemaFixture])
      calc = Enum.find(tools, &(&1.name == "schema_fixture__calculate"))

      # Params with schema: get JSON Schema type info
      assert calc.inputSchema.properties.value["type"] == "number"
      assert calc.inputSchema.properties.count["type"] == "integer"
      assert calc.inputSchema.properties.count["minimum"] == 1
    end

    test "opts are included as optional properties" do
      tools = Descripex.MCP.tools([SchemaFixture])
      calc = Enum.find(tools, &(&1.name == "schema_fixture__calculate"))

      # mode opt is present in properties
      assert Map.has_key?(calc.inputSchema.properties, :mode)
      assert calc.inputSchema.properties.mode["enum"] == ["normal", "fast", "precise"]

      # but not required
      refute "mode" in calc.inputSchema.required
    end

    test "spec-derived types fill kind:value params lacking an explicit schema:" do
      tools = Descripex.MCP.tools([SpecTypedFixture])
      place = Enum.find(tools, &(&1.name == "spec_typed_fixture__place"))
      props = place.inputSchema.properties

      # scalar float -> number; list -> array
      assert props.price["type"] == "number"
      assert props.tags["type"] == "array"
      # atom union -> string enum
      assert props.side["type"] == "string"
      assert props.side["enum"] == ["buy", "sell"]
      # descriptions still flow through alongside the derived type
      assert props.price["description"] == "Limit price"
    end

    test "plain atom() param emits type:string" do
      tools = Descripex.MCP.tools([SpecTypedFixture])
      tag = Enum.find(tools, &(&1.name == "spec_typed_fixture__tag"))

      assert tag.inputSchema.properties.id["type"] == "integer"
      assert tag.inputSchema.properties.label["type"] == "string"
    end

    test "no kind:value param property is description-only (regression)" do
      tools = Descripex.MCP.tools([SpecTypedFixture])

      for tool <- tools, {_name, prop} <- tool.inputSchema.properties do
        assert Map.has_key?(prop, "type") or Map.has_key?(prop, "enum"),
               "property #{inspect(prop)} in #{tool.name} is typeless (description-only)"
      end
    end

    test "schema-less opts get a typed property from their declared type:" do
      tools = Descripex.MCP.tools([SpecTypedFixture])
      cfg = Enum.find(tools, &(&1.name == "spec_typed_fixture__configure"))
      props = cfg.inputSchema.properties

      assert props.limit["type"] == "integer"
      assert props.mode["type"] == "string"
      assert props.verbose["type"] == "boolean"
      # opts are never required, and descriptions still flow through
      refute "limit" in cfg.inputSchema.required
      assert props.limit["description"] == "Max records"
    end

    test "no opts property is description-only (regression)" do
      tools = Descripex.MCP.tools([SpecTypedFixture])
      cfg = Enum.find(tools, &(&1.name == "spec_typed_fixture__configure"))

      for {name, prop} <- cfg.inputSchema.properties, name in [:limit, :mode, :verbose] do
        assert Map.has_key?(prop, "type") or Map.has_key?(prop, "enum"),
               "opt #{name} property #{inspect(prop)} is typeless (description-only)"
      end
    end

    test "explicit schema: on an opt still wins over type:-derived" do
      tools = Descripex.MCP.tools([SchemaFixture])
      calc = Enum.find(tools, &(&1.name == "schema_fixture__calculate"))

      # mode declares type: :atom AND schema: enum — the explicit enum is preserved
      assert calc.inputSchema.properties.mode["enum"] == ["normal", "fast", "precise"]
    end

    test "explicit schema: still wins over spec-derived type" do
      tools = Descripex.MCP.tools([SchemaFixture])
      calc = Enum.find(tools, &(&1.name == "schema_fixture__calculate"))

      # value/count declared schema: float()/pos_integer() — unchanged by spec fill
      assert calc.inputSchema.properties.value["type"] == "number"
      assert calc.inputSchema.properties.count["minimum"] == 1
    end

    test "nonempty_list(T) and [T, ...] emit the same array schema as [T]" do
      props = union_props()

      # [String.t()] — the form json_spec already supported, unchanged
      assert props.warm_paths == %{
               "type" => "array",
               "items" => %{"type" => "string"},
               "description" => "Warm paths"
             }

      # [String.t(), ...] folds to the same shape
      assert props.tags["type"] == "array"
      assert props.tags["items"] == %{"type" => "string"}

      # nonempty_list(atom() | String.t()) — non-empty fold AND union fold
      assert props.languages["type"] == "array"
      assert props.languages["items"] == %{"type" => "string"}
    end

    test "a union whose members agree emits that shared schema" do
      # atom() and String.t() both convert to {"type": "string"} — folding is
      # lossless because the members AGREE, not because one is wider.
      assert union_props().mode["type"] == "string"
    end

    test "a union whose members differ emits anyOf rather than picking one" do
      assert union_props().ratio["anyOf"] == [%{"type" => "integer"}, %{"type" => "string"}]
    end

    test "union forms json_spec already converts keep their exact output (regression)" do
      # These two must survive the per-member fold: their MEMBERS raise standalone
      # (`:buy` and `nil` are not convertible types), so a fold applied before the
      # whole-union attempt would silently regress both to typeless.
      side =
        [SpecTypedFixture]
        |> Descripex.MCP.tools()
        |> Enum.find(&(&1.name == "spec_typed_fixture__place"))
        |> then(& &1.inputSchema.properties.side)

      assert side["type"] == "string"
      assert side["enum"] == ["buy", "sell"]

      # String.t() | nil stays a bare string schema — json_spec itself discards
      # nullability, and the fold must not turn it into anyOf.
      assert union_props().label == %{"type" => "string", "description" => "Label"}
    end

    test "these forms work as a top-level param type, not only as a list element" do
      props = union_props()

      # mode/ratio/label are bare top-level unions; languages/tags are list elements
      assert Map.has_key?(props.mode, "type")
      assert Map.has_key?(props.ratio, "anyOf")
      assert Map.has_key?(props.label, "type")
    end

    test "no register/6 property is description-only (regression)" do
      for {name, prop} <- union_props() do
        assert Map.has_key?(prop, "type") or Map.has_key?(prop, "enum") or
                 Map.has_key?(prop, "anyOf"),
               "property #{name} #{inspect(prop)} is typeless (description-only)"
      end
    end

    test "module() and node() convert as the atom() aliases they are defined as" do
      props =
        [SpecUnionFixture]
        |> Descripex.MCP.tools()
        |> Enum.find(&(&1.name == "spec_union_fixture__load"))
        |> then(& &1.inputSchema.properties)

      # Elixir defines module() :: atom() and node() :: atom(); json_spec knows
      # neither name, so without the alias fold all three ship typeless.
      assert props.modules["type"] == "array"
      assert props.modules["items"] == %{"type" => "string"}
      assert props.target["type"] == "string"
      # module() | String.t() — members agree once module() is atom()
      assert props.origin["type"] == "string"
    end

    test "genuinely inexpressible types still skip without a guessed shape" do
      store =
        [SpecUnionFixture]
        |> Descripex.MCP.tools()
        |> Enum.find(&(&1.name == "spec_union_fixture__store"))

      props = store.inputSchema.properties

      # expressible — still typed
      assert props.key["type"] == "string"

      # a tuple and term() have no honest JSON Schema; description-only is correct
      assert props.handle == %{"description" => "Opaque handle"}
      assert props.anything == %{"description" => "Anything at all"}
    end

    test "function with no params has empty inputSchema" do
      tools = Descripex.MCP.tools([Descripex.Test.GammaWalls])
      calc = Enum.find(tools, &(&1.name == "gamma_walls__calculate"))

      assert calc.inputSchema.properties == %{}
      assert calc.inputSchema.required == []
    end
  end

  describe "tools/2 name_style" do
    test "short style uses last module segment" do
      tools = Descripex.MCP.tools([V1.Funding], name_style: :short)
      assert hd(tools).name == "funding__rate"
    end

    test "full style uses all module segments" do
      tools = Descripex.MCP.tools([V1.Funding], name_style: :full)
      assert hd(tools).name == "descripex__test_v1__funding__rate"
    end

    test "distinct names for same-named modules across namespaces" do
      tools = Descripex.MCP.tools([V1.Funding, V2.Funding], name_style: :full)
      names = Enum.map(tools, & &1.name)

      assert "descripex__test_v1__funding__rate" in names
      assert "descripex__test_v2__funding__rate" in names
    end
  end

  describe "tools/2 sanitize_names" do
    @punctuated ~S"""
    use Descripex
    api(:fetch, "Fetch.")
    def fetch, do: :ok
    api(:fetch!, "Fetch or raise.")
    def fetch!, do: :ok
    api(:valid, "Valid.")
    def valid, do: :ok
    api(:valid?, "Valid?")
    def valid?, do: true
    """

    test "names are kept verbatim when omitted or false" do
      for opts <- [[], [sanitize_names: false]] do
        assert function_names(@punctuated, opts) == ~w(fetch fetch! valid valid?)
      end
    end

    test "maps ! and ? to distinct suffixes without colliding" do
      opts = [sanitize_names: true, on_collision: :raise]
      assert function_names(@punctuated, opts) == ~w(fetch fetch_bang valid valid_q)
    end

    test "replaces every other disallowed character with an underscore" do
      body = ~S"""
      use Descripex
      api(:"a.b-c é", "Odd name.")
      def unquote(:"a.b-c é")(), do: :ok
      """

      assert function_names(body, []) == ["a.b-c é"]
      assert function_names(body, sanitize_names: true) == ["a_b-c__"]
    end

    test "leaves a 128-character name alone and caps longer ones deterministically" do
      prefix = "long_name_fixture__"
      exact = String.duplicate("a", 128 - String.length(prefix))
      functions = [exact, exact <> "b", exact <> "c"]
      body = Enum.map_join(functions, "\n", &"api(:#{&1}, \"Long.\")\ndef #{&1}, do: :ok")
      module = Module.concat(__MODULE__, "LongNameFixture")
      create_module(module, "use Descripex\n" <> body)

      names = tool_names([module], sanitize_names: true, on_collision: :raise)

      assert length(names) == 3
      assert (prefix <> exact) in names
      assert Enum.all?(names, &(&1 =~ ~r/\A[a-zA-Z0-9_-]{1,128}\z/))
      assert names == tool_names([module], sanitize_names: true)
    end
  end

  describe "tools/2 on_collision" do
    test "warns by default and still returns every tool" do
      {names, warning} = with_io(:stderr, fn -> tool_names([V1.Funding, V2.Funding], []) end)

      assert names == ["funding__rate", "funding__rate"]
      assert warning =~ ~s("funding__rate")
      assert warning =~ "name_style: :full"
      assert capture_io(:stderr, fn -> tool_names([V1.Funding, V2.Funding], on_collision: :warn) end) =~ "funding__rate"
    end

    test ":raise raises ArgumentError with the same hint" do
      error =
        assert_raise ArgumentError, fn ->
          Descripex.MCP.tools([V1.Funding, V2.Funding], on_collision: :raise)
        end

      assert error.message =~ ~s("funding__rate")
      assert error.message =~ "name_style: :full"
    end

    test "is silent when names are distinct" do
      # stderr capture is global, so other async modules may write to it too.
      warning = capture_io(:stderr, fn -> tool_names([V1.Funding, V2.Funding], name_style: :full) end)
      refute warning =~ "duplicate MCP tool name"
    end

    test "detects names that only collide after sanitization" do
      module = Module.concat(__MODULE__, "SanitizedCollision")

      create_module(module, ~S"""
      use Descripex
      api(:fetch!, "Fetch or raise.")
      def fetch!, do: :ok
      api(:fetch_bang, "Fetch bang.")
      def fetch_bang, do: :ok
      """)

      assert length(tool_names([module], on_collision: :raise)) == 2

      assert_raise ArgumentError, ~r/"sanitized_collision__fetch_bang"/, fn ->
        Descripex.MCP.tools([module], sanitize_names: true, on_collision: :raise)
      end
    end

    test "rejects invalid values even without a collision" do
      for value <- [:ignore, nil, "raise"] do
        assert_raise ArgumentError, ~r/:on_collision/, fn ->
          Descripex.MCP.tools([AnnotatedFixture], on_collision: value)
        end
      end
    end
  end

  describe "multi-module" do
    test "flattens tools from multiple modules" do
      tools = Descripex.MCP.tools([AnnotatedFixture, SchemaFixture])
      assert length(tools) == 3

      names = Enum.map(tools, & &1.name)
      assert "annotated_fixture__add" in names
      assert "annotated_fixture__greet" in names
      assert "schema_fixture__calculate" in names
    end
  end

  describe "multi-arity" do
    test "produces one tool per function (max arity)" do
      tools = Descripex.MCP.tools([MultiArityFixture])
      assert length(tools) == 1
      assert hd(tools).name == "multi_arity_fixture__greet"
    end
  end

  describe "required" do
    test "follows param_order, not map key order" do
      [tool] =
        tools_for(~S"""
        use Descripex
        api(:f, "F.", params: [z: [], b: [], y: [], a: [], x: [], c: []])
        def f(z, b, y, a, x, c), do: {z, b, y, a, x, c}
        """)

      assert tool.inputSchema.required == ~w(z b y a x c)
    end

    test "omits trailing params covered by explicit shorter arities" do
      [tool] = Descripex.MCP.tools([Descripex.Describe])

      assert tool.inputSchema.required == ["modules"]
      assert tool.inputSchema.properties |> Map.keys() |> Enum.sort() == [:func_name, :mod_or_short, :modules]
    end

    test "separate per-arity declarations keep their own required params" do
      {tools, warning} = with_io(:stderr, fn -> Descripex.MCP.tools([PerArityFixture]) end)
      assert [new2, new4, lookup2, lookup3] = tools
      assert warning =~ ~s("per_arity_fixture__new", "per_arity_fixture__lookup")

      assert new2.inputSchema.required == ["key", "value"]
      assert new4.inputSchema.required == ["a", "b", "c", "d"]
      assert lookup2.inputSchema.required == ["key"]
      assert lookup3.inputSchema.required == []
    end

    test "adjacent arities with separate declarations stay independent" do
      {[one, two], _warning} =
        with_io(:stderr, fn ->
          tools_for(~S"""
          use Descripex
          api(:f, "One.", params: [a: []])
          def f(a), do: a
          api(:f, "Two.", params: [a: [], b: []])
          def f(a, b), do: {a, b}
          """)
        end)

      assert one.inputSchema.required == ["a"]
      assert two.inputSchema.required == ["a", "b"]
    end

    test "an unhinted default is optional among several declarations of one name" do
      {[two, three], _warning} =
        with_io(:stderr, fn ->
          tools_for(~S"""
          use Descripex
          api(:f, "Two.", params: [a: [], b: []])
          def f(a, b \\ nil), do: {a, b}
          api(:f, "Three.", params: [a: [], b: [], c: []])
          def f(a, b, c), do: {a, b, c}
          """)
        end)

      assert two.inputSchema.required == ["a"]
      assert three.inputSchema.required == ["a", "b", "c"]
    end

    test "a sole declaration does not bridge an arity gap" do
      [tool] =
        tools_for(~S"""
        use Descripex
        api(:f, "F.", params: [a: [], b: [], c: []])
        def f(a), do: a
        def f(a, b, c), do: {a, b, c}
        """)

      assert tool.inputSchema.required == ["a", "b", "c"]
    end

    test "real defaults without a default: hint are optional" do
      [tool] =
        tools_for(~S"""
        use Descripex
        api(:f, "F.", params: [a: [], b: [], c: []])
        def f(a, b \\ 1, c \\ 2), do: {a, b, c}
        """)

      assert tool.inputSchema.required == ["a"]
    end

    test "a hinted leading default does not make the mandatory param after it optional" do
      [tool] =
        tools_for(~S"""
        use Descripex
        api(:f, "F.", params: [a: [default: 1], b: []])
        def f(a \\ 1, b), do: {a, b}
        """)

      assert tool.inputSchema.required == ["b"]
    end

    test "an undeclared trailing opts argument does not make declared params optional" do
      [tool] = Descripex.MCP.tools([SchemaFixture])
      assert tool.inputSchema.required == ["value", "count"]
    end
  end

  describe "inputSchema edge cases" do
    test "a param keeps its schema when an opt shares its name" do
      [tool] =
        tools_for(~S"""
        use Descripex
        api(:f, "F.",
          params: [id: [description: "Param", schema: integer()]],
          opts: [id: [description: "Opt", schema: String.t()], other: [type: :boolean]])
        def f(id, opts), do: {id, opts}
        """)

      assert tool.inputSchema.properties == %{
               id: %{"type" => "integer", "description" => "Param"},
               other: %{"type" => "boolean"}
             }

      assert tool.inputSchema.required == ["id"]
    end

    test "nil params and opts yield an empty schema, for Erlang modules too" do
      name = :descripex_mcp_nil_fixture
      entry = %{name: :ping, arity: 0, defaults: 0, param_order: [], hints: %{params: nil, opts: nil}}

      create_module(name, "def __api__, do: #{inspect([entry])}")

      for style <- [:short, :full] do
        assert Descripex.MCP.tools([name], name_style: style) == [
                 %{
                   name: "descripex_mcp_nil_fixture__ping",
                   description: "ping",
                   inputSchema: %{type: "object", properties: %{}, required: []}
                 }
               ]
      end

      assert Descripex.MCP.tools([:lists]) == []
    end

    test "boolean schemas become their object equivalents" do
      [tool] =
        tools_for(~S"""
        use Descripex
        opts = [params: [
          any: [schema: JSONSpec.from_type({:schema, true}), description: "Any"],
          never: [schema: JSONSpec.from_type({:schema, false}), description: "Never"]
        ]]
        emit_api(:f, "F.", opts)
        def f(any, never), do: {any, never}
        """)

      assert tool.inputSchema.properties == %{
               any: %{"description" => "Any"},
               never: %{"not" => %{}, "description" => "Never"}
             }
    end

    test "recursive from_type/2 refs are rebased onto the property" do
      [tool] =
        tools_for(~S"""
        use Descripex
        resolve = fn :node -> {:object, [
          %{name: "value", type: :integer, required: true},
          %{name: "children", type: {:list, {:ref, :node}}}
        ]} end
        tree = JSONSpec.from_type({:ref, :node}, resolve: resolve)
        forest = JSONSpec.from_type({:list, {:ref, :node}}, resolve: resolve)
        opts = [params: [tree: [schema: tree]], opts: [forest: [schema: forest]]]
        emit_api(:f, "F.", opts)
        def f(tree, opts), do: {tree, opts}
        """)

      %{tree: tree, forest: forest} = tool.inputSchema.properties

      assert tree["properties"]["children"]["items"] == %{"$ref" => "#/properties/tree"}
      assert forest["items"]["properties"]["children"]["items"] == %{"$ref" => "#/properties/forest/items"}
      refute Map.has_key?(tool.inputSchema, "$defs")
    end

    test "literal data containing a $ref key is preserved" do
      [tool] =
        tools_for(~S"""
        use Descripex
        data = %{"$ref" => "#"}
        schemas = [
          const: JSONSpec.from_type({:literal, data}),
          enum: %{"enum" => [data]},
          examples: %{"examples" => [data]},
          default: %{"default" => data}
        ]
        opts = [opts: Enum.map(schemas, fn {name, schema} -> {name, [schema: schema]} end)]
        emit_api(:f, "F.", opts)
        def f(opts), do: opts
        """)

      data = %{"$ref" => "#"}

      assert tool.inputSchema.properties == %{
               const: %{"const" => data},
               enum: %{"enum" => [data]},
               examples: %{"examples" => [data]},
               default: %{"default" => data}
             }
    end

    test "refs under fields named like data keywords are still rebased" do
      [tool] =
        tools_for(~S"""
        use Descripex
        resolve = fn :node -> {:object, [%{name: "default", type: {:ref, :node}}]} end
        opts = [params: [tree: [schema: JSONSpec.from_type({:ref, :node}, resolve: resolve)]]]
        emit_api(:f, "F.", opts)
        def f(tree), do: tree
        """)

      assert tool.inputSchema.properties.tree["properties"]["default"] == %{"$ref" => "#/properties/tree"}
    end

    test "property names are JSON Pointer escaped in rebased refs" do
      [tool] =
        tools_for(~S"""
        use Descripex
        resolve = fn :node -> {:object, [%{name: "next", type: {:ref, :node}}]} end
        opts = [opts: ["a~1b/c": [schema: JSONSpec.from_type({:ref, :node}, resolve: resolve)]]]
        emit_api(:f, "F.", opts)
        def f(opts), do: opts
        """)

      assert tool.inputSchema.properties[:"a~1b/c"]["properties"]["next"] == %{"$ref" => "#/properties/a~01b~1c"}
    end

    test "passed-through $defs resolve in place; schemas with an $id keep their refs" do
      [tool] =
        tools_for(~S"""
        use Descripex
        defs = %{"Id" => %{"type" => "integer"}}
        local = %{"anyOf" => [%{"$ref" => "#/$defs/Id"}, %{"$ref" => "#anchor"}], "$defs" => defs}
        own_root = %{"$id" => "https://example.com/id", "$ref" => "#/$defs/Id", "$defs" => defs}
        opts = [params: [local: [schema: JSONSpec.from_type({:schema, local})], own_root: [schema: own_root]]]
        emit_api(:f, "F.", opts)
        def f(local, own_root), do: {local, own_root}
        """)

      %{local: local, own_root: own_root} = tool.inputSchema.properties

      assert local["anyOf"] == [%{"$ref" => "#/properties/local/$defs/Id"}, %{"$ref" => "#anchor"}]
      assert local["$defs"]["Id"] == %{"type" => "integer"}
      assert own_root["$ref"] == "#/$defs/Id"
    end
  end

  describe "errors fixture" do
    test "module with errors produces valid tools" do
      tools = Descripex.MCP.tools([ErrorsFixture])
      assert length(tools) == 1

      tool = hd(tools)
      assert tool.name == "errors_fixture__verify"
      assert "payload" in tool.inputSchema.required
    end
  end

  describe "JSON serialization" do
    test "tool definitions are JSON-serializable" do
      tools = Descripex.MCP.tools([AnnotatedFixture, SchemaFixture, ErrorsFixture])
      assert {:ok, json} = Jason.encode(tools)
      assert is_binary(json)
    end

    test "schema-rich tools serialize correctly" do
      tools = Descripex.MCP.tools([SchemaFixture])
      {:ok, json} = Jason.encode(tools)
      decoded = Jason.decode!(json)

      calc = hd(decoded)
      assert calc["inputSchema"]["properties"]["value"]["type"] == "number"
    end
  end

  defp tool_names(modules, opts), do: modules |> Descripex.MCP.tools(opts) |> Enum.map(& &1.name)

  defp function_names(body, opts) do
    for tool <- tools_for(body, opts) do
      [_module, function] = String.split(tool.name, "__", parts: 2)
      function
    end
  end

  defp tools_for(body, opts \\ []) do
    name = Module.concat(__MODULE__, "Dynamic#{System.unique_integer([:positive])}")
    create_module(name, body)
    Descripex.MCP.tools([name], opts)
  end

  defp create_module(name, body) do
    Code.compile_string("defmodule #{inspect(name)} do\n@moduledoc false\n#{body}\nend")

    on_exit(fn ->
      :code.purge(name)
      :code.delete(name)
    end)
  end

  defp union_props do
    [SpecUnionFixture]
    |> Descripex.MCP.tools()
    |> Enum.find(&(&1.name == "spec_union_fixture__register"))
    |> then(& &1.inputSchema.properties)
  end
end
