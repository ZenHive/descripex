defmodule Descripex.Describe do
  @moduledoc """
  Progressive disclosure for Descripex-powered libraries.

  Three levels of detail, each driven by a single `describe` function:

      describe(modules)                         # Level 1: library overview
      describe(modules, mod_or_short)           # Level 2: module functions
      describe(modules, mod_or_short, func)     # Level 3: function detail

  The first argument is always the module list. The second accepts a full module
  atom (`MyLib.Funding`), a short name string (`"funding"`), or the same short
  name as an atom (`:funding`). Short names are derived from the last segment of
  the module name, downcased and underscored.

  Short names are **strings**, not atoms: they are labels derived from a
  caller-supplied module list, so interning them would grow the atom table on
  input this library does not control. Lookup normalizes whatever form the caller
  passes, so `:funding` and `"funding"` are interchangeable as arguments.

  ## Examples

      modules = [MyLib.Funding, MyLib.Risk]

      Descripex.Describe.describe(modules)
      # => [%{module: MyLib.Funding, short_name: "funding", ...}, ...]

      Descripex.Describe.describe(modules, "funding")
      # => [%{name: :annualize, arity: 2, ...}, ...]

      Descripex.Describe.describe(modules, "funding", :annualize)
      # => %{name: :annualize, arity: 2, params: %{...}, ...}

  """

  use Descripex

  alias Descripex.Manifest

  # --- Level 1: Library overview ---

  api(:describe, "Progressive disclosure — call with 1, 2, or 3 args for increasing detail.",
    params: [
      modules: [kind: :value, description: "List of module atoms to introspect"],
      mod_or_short: [kind: :value, description: "Full module atom, or short name as string or atom, to drill into"],
      func_name: [kind: :value, description: "Function name atom for Level 3 detail"]
    ],
    returns: %{
      type: :list_or_map,
      description: "Level 1: [module_summary], Level 2: [function_summary], Level 3: function_detail | nil"
    },
    errors: [argument_error: "Raised when short name is not found or is ambiguous"]
  )

  @spec describe([module()]) :: [map()]
  def describe(modules) when is_list(modules) do
    Enum.map(modules, &module_summary/1)
  end

  # --- Level 2: Module functions ---

  @doc """
  Return the function list for a specific module.

  The second argument can be a full module atom, or a short name as a string or
  an atom. Raises `ArgumentError` if the short name is not found or is ambiguous.
  """
  @spec describe([module()], module() | atom() | String.t()) :: [map()]
  def describe(modules, mod_or_short) when is_list(modules) and (is_atom(mod_or_short) or is_binary(mod_or_short)) do
    module = resolve_module(modules, mod_or_short)
    Enum.map(entries(module), &summary/1)
  end

  # --- Level 3: Function detail ---

  @doc """
  Return full detail for a specific function in a module.

  Returns `nil` if the function is not found in the module.
  """
  @spec describe([module()], module() | atom() | String.t(), atom()) :: map() | nil
  def describe(modules, mod_or_short, func_name)
      when is_list(modules) and (is_atom(mod_or_short) or is_binary(mod_or_short)) and is_atom(func_name) do
    module = resolve_module(modules, mod_or_short)

    case Enum.find(entries(module), &(&1.name == func_name)) do
      nil ->
        nil

      entry ->
        hints = entry.hints

        Map.merge(summary(entry), %{
          params: hints[:params],
          opts: hints[:opts],
          returns: hints[:returns],
          returns_example: hints[:returns_example],
          errors: hints[:errors],
          composes_with: hints[:composes_with]
        })
    end
  end

  @spec module_summary(module()) :: map()
  defp module_summary(module) do
    info = Manifest.documentation(module)
    annotated? = function_exported?(module, :__api__, 0)
    functions = if annotated?, do: module.__api__(), else: info.docs || []

    %{
      module: module,
      short_name: short_name(module),
      namespace: info.namespace,
      description: info.description,
      function_count: length(functions),
      annotated?: annotated?
    }
  end

  @spec entries(module()) :: [map()]
  defp entries(module) do
    Code.ensure_loaded!(module)

    if function_exported?(module, :__api__, 0) do
      specs = Manifest.specs(module)

      for entry <- module.__api__() do
        spec = Map.get(specs, {entry.name, entry.arity}, entry[:spec])
        Map.merge(entry, %{description: entry.hints[:description], spec: spec})
      end
    else
      Manifest.documented_functions(module, Manifest.documentation(module).docs)
    end
  end

  @spec summary(map()) :: map()
  defp summary(entry), do: Map.take(entry, [:name, :arity, :defaults, :description, :spec])

  # --- Short name resolution ---

  defp resolve_module(modules, mod_or_short) do
    if mod_or_short in modules do
      mod_or_short
    else
      # Normalize whichever form the caller passed (`:funding` / `"funding"`) to the
      # string domain short names live in, then compare derived strings.
      target = to_string(mod_or_short)
      matches = Enum.filter(modules, fn mod -> short_name(mod) == target end)

      case matches do
        [single] ->
          single

        [] ->
          available = Enum.map(modules, &short_name/1)

          raise ArgumentError,
                "no module found for short name #{inspect(mod_or_short)}. " <>
                  "Available: #{inspect(available)}"

        multiple ->
          raise ArgumentError,
                "ambiguous short name #{inspect(mod_or_short)} matches multiple modules: " <>
                  "#{inspect(multiple)}"
      end
    end
  end

  # Pure string derivation. Short names are labels over a caller-supplied module
  # list, so they stay in the string domain: interning them would grow the atom
  # table on input this library does not control, and `String.to_existing_atom/1`
  # is not a sound substitute (nothing guarantees a module's underscored short
  # name was ever written as a literal atom in the running system before its
  # first `describe/1` call).
  defp short_name(module) do
    module
    |> Atom.to_string()
    |> String.split(".")
    |> List.last()
    |> Macro.underscore()
  end
end
