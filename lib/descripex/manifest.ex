defmodule Descripex.Manifest do
  @moduledoc """
  Introspects modules to build a JSON-serializable API manifest.

  Combines `Code.fetch_docs/1` and type spec introspection to assemble
  a complete description of every public function — docs, hints, specs, and
  signatures — suitable for agent discovery, validators, and API generation.

  ## Usage

      manifest = Descripex.Manifest.build([MyLib.Funding, MyLib.Risk])
      manifest.modules |> hd() |> Map.get(:functions) |> hd()
      # => %{name: "annualize", arity: 2, spec: "annualize(...) :: float()", ...}

  """

  use Descripex

  api(:build, "Build a complete API manifest from the given modules.",
    params: [modules: [kind: :value, description: "List of module atoms to introspect"]],
    returns: %{type: :map, description: "JSON-serializable manifest with version, generated_at, and modules keys"},
    returns_example: %{version: "1.0", generated_at: "2025-01-01T00:00:00Z", modules: []}
  )

  @spec build([module()]) :: map()
  def build(modules) when is_list(modules) do
    %{
      version: "1.0",
      generated_at: DateTime.to_iso8601(DateTime.utc_now()),
      modules: Enum.map(modules, &build_module/1)
    }
  end

  @spec build_module(module()) :: map()
  defp build_module(module) do
    %{description: description, namespace: namespace, docs: docs} = documentation(module)
    entries = if function_exported?(module, :__api__, 0), do: module.__api__(), else: []

    functions =
      if is_nil(docs) do
        Enum.map(entries, &api_function/1)
      else
        hints_by_arity =
          for entry <- entries,
              arity <- (entry.arity - entry.defaults)..entry.arity,
              into: %{} do
            {{entry.name, arity}, entry.hints}
          end

        single_name_hints =
          entries
          |> Enum.group_by(& &1.name)
          |> Map.new(fn
            {name, [entry]} -> {name, entry.hints}
            {name, _multiple} -> {name, nil}
          end)

        for function <- documented_functions(module, docs) do
          hints =
            Map.get(hints_by_arity, {function.name, function.arity}) ||
              Map.get(single_name_hints, function.name) ||
              function.hints

          %{function | hints: hints}
        end
      end

    %{
      module: inspect(module),
      namespace: namespace,
      description: description,
      functions: Enum.map(functions, &manifest_function/1)
    }
  end

  @spec manifest_function(map()) :: map()
  defp manifest_function(function) do
    %{function | name: Atom.to_string(function.name), hints: normalize_hints(function.hints)}
  end

  @spec api_function(map()) :: map()
  defp api_function(entry) do
    %{
      name: entry.name,
      arity: entry.arity,
      defaults: entry.defaults,
      signature: nil,
      description: entry.hints[:description],
      spec: entry[:spec],
      hints: entry.hints
    }
  end

  @doc false
  @spec documentation(module()) :: map()
  def documentation(module) do
    Code.ensure_loaded!(module)

    case Code.fetch_docs(module) do
      {:docs_v1, _, _, _, doc, meta, entries} ->
        docs = for {{:function, _, _}, _, _, visibility, _} = entry <- entries, visibility != :hidden, do: entry
        %{description: doc_text(doc), namespace: meta[:namespace], docs: docs}

      {:error, _} ->
        %{description: nil, namespace: nil, docs: nil}
    end
  end

  @doc false
  @spec documented_functions(module(), list() | nil) :: [map()]
  def documented_functions(_module, nil), do: []

  def documented_functions(module, docs) do
    specs = specs(module)

    for {{:function, name, arity}, _, signatures, doc, meta} <- docs do
      %{
        name: name,
        arity: arity,
        defaults: Map.get(meta, :defaults, 0),
        signature: List.first(signatures),
        description: doc_text(doc),
        spec: specs[{name, arity}],
        hints: Map.get(meta, :hints, %{})
      }
    end
  end

  @doc false
  @spec specs(module()) :: map()
  def specs(module) do
    case Code.Typespec.fetch_specs(module) do
      {:ok, specs} ->
        Map.new(specs, fn {{name, _} = key, clauses} ->
          {key, Enum.map_join(clauses, "\n", &Macro.to_string(Code.Typespec.spec_to_quoted(name, &1)))}
        end)

      :error ->
        %{}
    end
  end

  @spec doc_text(term()) :: String.t() | nil
  defp doc_text(%{"en" => text}) when is_binary(text), do: String.trim(text)
  defp doc_text(_), do: nil

  @spec normalize_hints(map()) :: map()
  defp normalize_hints(%{errors: errors} = hints) when is_list(errors) do
    normalize(%{hints | errors: Enum.map(errors, &normalize_error/1)})
  end

  defp normalize_hints(hints), do: normalize(hints)

  @spec normalize_error(term()) :: term()
  defp normalize_error(name) when is_atom(name), do: %{name: Atom.to_string(name)}

  defp normalize_error({name, description}) when is_atom(name) and is_binary(description),
    do: %{name: Atom.to_string(name), description: description}

  defp normalize_error(other), do: other

  @spec normalize(term()) :: term()
  defp normalize(value) when is_atom(value) or is_number(value), do: value
  defp normalize(value) when is_binary(value), do: if(String.valid?(value), do: value, else: inspect(value))
  defp normalize(value) when is_tuple(value), do: Enum.map(Tuple.to_list(value), &normalize/1)
  defp normalize([]), do: []

  defp normalize([_ | _] = list) do
    cond do
      List.improper?(list) -> inspect(list)
      Keyword.keyword?(list) -> normalize(Map.new(list))
      true -> Enum.map(list, &normalize/1)
    end
  end

  defp normalize(%_{} = struct) do
    case JSON.Encoder.impl_for(struct) do
      nil -> inspect(struct)
      _ -> struct |> JSON.encode!() |> JSON.decode!()
    end
  end

  defp normalize(map) when is_map(map) do
    Map.new(map, fn {key, value} -> {normalize_key(key), normalize(value)} end)
  end

  defp normalize(other), do: inspect(other)

  @spec normalize_key(term()) :: atom() | String.t()
  defp normalize_key(key) when is_atom(key) or is_binary(key), do: normalize(key)
  defp normalize_key(key), do: inspect(key)
end
