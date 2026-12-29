defmodule Mix.Tasks.Descripex.Manifest do
  @shortdoc "Export a JSON manifest of Descripex-annotated modules"

  @moduledoc """
  Writes a JSON manifest of Descripex-annotated modules to a file.

  The manifest is produced by `Descripex.Manifest.build/1` and contains
  version, timestamp, and full function metadata (docs, hints, specs,
  signatures) for every public function in the given modules.

  ## Usage

      # Explicit module list
      mix descripex.manifest MyApp.Funding MyApp.Risk

      # Auto-discover annotated modules in an application
      mix descripex.manifest --app my_app

      # Custom output path
      mix descripex.manifest --output priv/manifest.json MyApp.Funding

      # Pretty-printed JSON
      mix descripex.manifest --pretty MyApp.Funding

  ## Options

    * `--output` / `-o` — output file path (default: `api_manifest.json`)
    * `--pretty` — indent JSON for readability
    * `--app` — discover all modules in the given OTP app that export `__api__/0`

  ## Prerequisites

  None for default (compact) output — encoding uses the built-in `JSON` module
  (Elixir 1.18+). The `--pretty` flag uses the optional `jason` dependency when
  available; without it, `--pretty` falls back to compact JSON. Add
  `{:jason, "~> 1.4"}` to your deps to enable pretty-printing.

  ## Module Resolution Order

    1. Module names passed as CLI arguments
    2. `--app` flag (discovers modules exporting `__api__/0`)
    3. `config :descripex, :manifest_modules` application env

  """

  use Mix.Task

  @default_output "api_manifest.json"

  @doc "Run the manifest export task."
  @spec run([String.t()]) :: :ok
  def run(args) do
    {opts, module_args} =
      OptionParser.parse!(args,
        strict: [output: :string, pretty: :boolean, app: :string],
        aliases: [o: :output]
      )

    Mix.Task.run("app.config", [])

    modules = resolve_modules(module_args, opts)

    for module <- modules do
      if not is_atom(module) or not Code.ensure_loaded?(module), do: Mix.raise("Unknown module #{inspect(module)}")
    end

    manifest = Descripex.Manifest.build(modules)

    json = encode(manifest, opts[:pretty])

    output_path = opts[:output] || @default_output
    File.mkdir_p!(Path.dirname(output_path))
    File.write!(output_path, json)
    Mix.shell().info("Wrote manifest to #{output_path}")
  rescue
    error in [OptionParser.ParseError, File.Error] -> Mix.raise(Exception.message(error))
  end

  # Encodes the manifest. The native `JSON` module (Elixir 1.18+) keeps the
  # zero-dependency promise; `--pretty` has no native equivalent, so it falls
  # back to the optional `:jason` dependency when present. The module is bound
  # to a variable so the compiler can't statically resolve the `apply/3` call —
  # that avoids the "Jason.encode!/2 is undefined" warning in consumer projects
  # that don't depend on jason.
  @spec encode(map(), boolean() | nil) :: String.t()
  defp encode(manifest, true) do
    jason = Jason

    if Code.ensure_loaded?(jason) do
      # The variable-bound apply is deliberate — a direct `Jason.encode!` call
      # would re-introduce the compile warning this whole branch exists to avoid.
      # credo:disable-for-next-line Credo.Check.Refactor.Apply
      apply(jason, :encode!, [manifest, [pretty: true]])
    else
      Mix.shell().info("--pretty requires the optional :jason dependency; writing compact JSON")
      JSON.encode!(manifest)
    end
  end

  defp encode(manifest, _pretty), do: JSON.encode!(manifest)

  @spec resolve_modules([String.t()], keyword()) :: [module()]
  defp resolve_modules([_ | _] = names, _opts), do: Enum.map(names, &Module.concat([&1]))

  defp resolve_modules([], opts) do
    if app = opts[:app] do
      discover_modules(existing_app(app))
    else
      case Application.get_env(:descripex, :manifest_modules) do
        [_ | _] = modules ->
          modules

        _ ->
          Mix.raise("""
          No modules specified. Use one of:

            mix descripex.manifest MyApp.Funding MyApp.Risk
            mix descripex.manifest --app my_app
            config :descripex, manifest_modules: [MyApp.Funding, MyApp.Risk]
          """)
      end
    end
  end

  @spec existing_app(String.t()) :: atom()
  defp existing_app(name) do
    String.to_existing_atom(name)
  rescue
    ArgumentError -> Mix.raise("Unknown application :#{name}")
  end

  @spec discover_modules(atom()) :: [module()]
  defp discover_modules(app) do
    case Application.load(app) do
      :ok -> :ok
      {:error, {:already_loaded, ^app}} -> :ok
      {:error, _} -> Mix.raise("Unknown application :#{app}")
    end

    modules =
      case :application.get_key(app, :modules) do
        {:ok, modules} -> modules
        :undefined -> Mix.raise("Unknown application :#{app}")
      end

    modules
    |> Enum.filter(&(Code.ensure_loaded?(&1) and function_exported?(&1, :__api__, 0)))
    |> Enum.sort()
    |> case do
      [] -> Mix.raise("No Descripex-annotated modules found in application :#{app}")
      found -> found
    end
  end
end
