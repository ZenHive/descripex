defmodule Descripex.MCP do
  @moduledoc """
  Converts Descripex-annotated modules into MCP tool definitions.

  Each `api()`-annotated function becomes an MCP tool with `name`, `description`,
  and `inputSchema` (JSON Schema). Functions without `api()` annotations are skipped.

  ## Usage

      tools = Descripex.MCP.tools([MyLib.Funding, MyLib.Risk])
      # => [%{name: "funding__annualize", description: "...", inputSchema: %{...}}, ...]

  Tool names use the module's short name (last segment, underscored) joined to
  the function name with a double underscore. Use `name_style: :full` for
  fully-qualified names.

      Descripex.MCP.tools([MyLib.Funding], name_style: :full)
      # => [%{name: "my_lib__funding__annualize", ...}]

  ## Client-safe names

  Elixir names such as `fetch!` and `valid?` are kept verbatim by default, but
  many MCP clients reject them. `sanitize_names: true` makes every name match
  `^[a-zA-Z0-9_-]{1,128}$`: `!` becomes `_bang`, `?` becomes `_q`, any other
  disallowed character becomes `_`, and a name over 128 characters is cut and
  given a hash suffix derived from the original name.

      Descripex.MCP.tools([MyLib.Store], sanitize_names: true)
      # => [%{name: "store__fetch", ...}, %{name: "store__fetch_bang", ...}]

  ## Name collisions

  Tools can end up sharing a name: modules with the same short name, one function
  declared separately for several arities, or distinct names that sanitize alike.
  All tools are still returned, with a warning listing the shared names. Pass
  `on_collision: :raise` to raise `ArgumentError` instead. `name_style: :full`
  resolves collisions between modules, not those between arities.

  """

  use Descripex

  # Keywords holding literal data, where a "$ref" key is not a reference.
  @data_keywords ~w(const enum examples default)
  # Keywords mapping arbitrary names (possibly "const" or "default") to schemas.
  @named_schema_keywords ~w(properties patternProperties dependentSchemas $defs definitions)

  @max_name_length 128
  @hash_range 0x1_0000_0000

  api(:tools, "Convert Descripex-annotated modules into MCP tool definitions.",
    params: [
      modules: [kind: :value, description: "List of module atoms to convert"],
      opts: [
        kind: :value,
        default: [],
        description:
          "Options: name_style (:short | :full), sanitize_names (boolean, default false), on_collision (:warn | :raise, default :warn)"
      ]
    ],
    returns: %{type: :list, description: "List of MCP tool definition maps with name, description, and inputSchema"},
    returns_example: [
      %{
        name: "funding__annualize",
        description: "Annualize a per-period funding rate.",
        inputSchema: %{type: "object", properties: %{}, required: []}
      }
    ]
  )

  @spec tools([module()]) :: [map()]
  @spec tools([module()],
          name_style: :short | :full,
          sanitize_names: boolean(),
          on_collision: :warn | :raise
        ) :: [map()]
  def tools(modules, opts \\ []) when is_list(modules) do
    name_style = Keyword.get(opts, :name_style, :short)
    sanitize? = Keyword.get(opts, :sanitize_names, false)
    on_collision = opts |> Keyword.get(:on_collision, :warn) |> validate_on_collision!()

    tools =
      modules
      |> Enum.flat_map(&build_module_tools(&1, name_style))
      |> sanitize_names(sanitize?)

    report_collisions(tools, on_collision)
    tools
  end

  defp validate_on_collision!(value) when value in [:warn, :raise], do: value

  defp validate_on_collision!(value) do
    raise ArgumentError, "invalid :on_collision option: expected :warn or :raise, got: #{inspect(value)}"
  end

  defp sanitize_names(tools, false), do: tools
  defp sanitize_names(tools, true), do: Enum.map(tools, &%{&1 | name: sanitize_name(&1.name)})

  defp sanitize_name(name) do
    name
    |> String.replace("!", "_bang")
    |> String.replace("?", "_q")
    |> String.replace(~r/[^a-zA-Z0-9_-]/u, "_")
    |> cap_length(name)
  end

  defp cap_length(sanitized, _original) when byte_size(sanitized) <= @max_name_length, do: sanitized

  # Hashing the original keeps long names apart even when they sanitize alike.
  # Two salted 32-bit hashes make 64 bits without depending on `:crypto`.
  defp cap_length(sanitized, original) do
    hash = <<:erlang.phash2({0, original}, @hash_range)::32, :erlang.phash2({1, original}, @hash_range)::32>>
    suffix = "_" <> Base.encode16(hash, case: :lower)
    binary_part(sanitized, 0, @max_name_length - byte_size(suffix)) <> suffix
  end

  defp report_collisions(tools, on_collision) do
    names = Enum.map(tools, & &1.name)

    case Enum.uniq(names -- Enum.uniq(names)) do
      [] -> :ok
      duplicates -> duplicates |> collision_message() |> report_collision(on_collision)
    end
  end

  defp collision_message(duplicates) do
    "duplicate MCP tool name(s): #{Enum.map_join(duplicates, ", ", &inspect/1)}. " <>
      "Pass `name_style: :full` to distinguish modules that share a short name."
  end

  defp report_collision(message, :warn), do: IO.warn(message)
  defp report_collision(message, :raise), do: raise(ArgumentError, message)

  defp build_module_tools(module, name_style) do
    Code.ensure_loaded!(module)

    if function_exported?(module, :__api__, 0) do
      module_prefix = module_name(module, name_style)
      entries = module.__api__()
      declarations = Enum.frequencies_by(entries, & &1.name)

      Enum.map(entries, fn entry ->
        build_tool(entry, module_prefix, min_arity(module, entry, declarations[entry.name]))
      end)
    else
      []
    end
  end

  # A sole declaration covers every public arity of its name, so each contiguous
  # shorter arity is a legal call. With several declarations a shorter arity may
  # belong to a different contract; only the entry's own default arguments count.
  defp min_arity(module, %{name: name, arity: arity}, 1) do
    shorter = Enum.take_while((arity - 1)..0//-1, &function_exported?(module, name, &1))
    arity - length(shorter)
  end

  defp min_arity(_module, entry, _declarations), do: entry.arity - entry.defaults

  defp build_tool(entry, module_prefix, min_arity) do
    hints = entry.hints
    params = hints[:params] || %{}

    %{
      name: "#{module_prefix}__#{entry.name}",
      description: hints[:description] || Atom.to_string(entry.name),
      inputSchema: %{
        type: "object",
        # A param wins over a same-named opt: `required` refers to the param.
        properties: build_properties(Map.merge(hints[:opts] || %{}, params)),
        required: required_params(entry.param_order, params, min_arity)
      }
    }
  end

  # Params with a declared `default:` already account for some of the omittable
  # arguments, so at most `min_arity` of the remaining ones are mandatory.
  defp required_params(param_order, params, min_arity) do
    param_order
    |> Enum.filter(&(is_map_key(params, &1) and not is_map_key(params[&1], :default)))
    |> Enum.take(min_arity)
    |> Enum.map(&Atom.to_string/1)
  end

  defp build_properties(details_by_name) do
    Map.new(details_by_name, fn {name, details} -> {name, build_property(name, details)} end)
  end

  defp build_property(name, details) do
    schema = details[:schema] |> schema_object() |> rebase_refs(property_pointer(name))

    case details[:description] do
      nil -> schema
      description -> Map.put(schema, "description", description)
    end
  end

  # RFC 6901 token escaping first, then URI fragment encoding (which keeps `~`).
  defp property_pointer(name) do
    token = name |> Atom.to_string() |> String.replace("~", "~0") |> String.replace("/", "~1")
    "#/properties/" <> URI.encode(token, &URI.char_unreserved?/1)
  end

  # Boolean schemas cannot carry a description, so use their object equivalents.
  defp schema_object(schema) when schema in [nil, true], do: %{}
  defp schema_object(false), do: %{"not" => %{}}
  defp schema_object(schema) when is_map(schema), do: schema

  # `JSONSpec.from_type/2` points `$ref` at the root of the schema it generated,
  # which is no longer the document root once nested under `properties`. A schema
  # with its own `$id` stays its own root.
  defp rebase_refs(%{"$id" => id} = schema, _pointer) when is_binary(id), do: schema

  defp rebase_refs(schema, pointer) when is_map(schema) and not is_struct(schema) do
    Map.new(schema, fn
      {"$ref", "#"} -> {"$ref", pointer}
      {"$ref", "#/" <> path} -> {"$ref", "#{pointer}/#{path}"}
      {key, value} when key in @data_keywords -> {key, value}
      {key, %{} = schemas} when key in @named_schema_keywords -> {key, rebase_named(schemas, pointer)}
      {key, value} -> {key, rebase_refs(value, pointer)}
    end)
  end

  defp rebase_refs(schemas, pointer) when is_list(schemas), do: Enum.map(schemas, &rebase_refs(&1, pointer))
  defp rebase_refs(value, _pointer), do: value

  defp rebase_named(schemas, pointer) do
    Map.new(schemas, fn {name, schema} -> {name, rebase_refs(schema, pointer)} end)
  end

  defp module_name(module, :short), do: module |> module_segments() |> List.last() |> Macro.underscore()
  defp module_name(module, :full), do: module |> module_segments() |> Enum.join("_") |> Macro.underscore()

  # `Module.split/1` raises on Erlang module atoms such as `:lists`.
  defp module_segments(module) do
    module |> Atom.to_string() |> String.replace_prefix("Elixir.", "") |> String.split(".")
  end
end
