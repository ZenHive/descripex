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

  """

  use Descripex

  # Keywords holding literal data, where a "$ref" key is not a reference.
  @data_keywords ~w(const enum examples default)
  # Keywords mapping arbitrary names (possibly "const" or "default") to schemas.
  @named_schema_keywords ~w(properties patternProperties dependentSchemas $defs definitions)

  api(:tools, "Convert Descripex-annotated modules into MCP tool definitions.",
    params: [
      modules: [kind: :value, description: "List of module atoms to convert"],
      opts: [kind: :value, default: [], description: "Options: name_style (:short | :full)"]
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
  @spec tools([module()], keyword()) :: [map()]
  def tools(modules, opts \\ []) when is_list(modules) do
    name_style = Keyword.get(opts, :name_style, :short)

    Enum.flat_map(modules, fn module ->
      build_module_tools(module, name_style)
    end)
  end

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
