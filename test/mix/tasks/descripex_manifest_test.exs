defmodule Mix.Tasks.Descripex.ManifestTest do
  use ExUnit.Case, async: false

  alias Mix.Tasks.Descripex.Manifest

  @moduletag tmp_dir: true

  setup %{tmp_dir: dir} do
    original = Application.fetch_env(:descripex, :manifest_modules)
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Process)

    on_exit(fn ->
      Mix.shell(shell)

      case original do
        {:ok, modules} -> Application.put_env(:descripex, :manifest_modules, modules)
        :error -> Application.delete_env(:descripex, :manifest_modules)
      end
    end)

    {:ok, output: Path.join(dir, "priv/manifest.json")}
  end

  describe "run/1 with explicit modules" do
    test "writes manifest JSON to the specified output path", %{output: output} do
      Manifest.run([
        "Descripex.Manifest",
        "--output",
        output
      ])

      assert_received {:mix_shell, :info, ["Wrote manifest to " <> ^output]}
      manifest = output |> File.read!() |> Jason.decode!()
      assert manifest["version"] == "1.0"
      assert is_binary(manifest["generated_at"])
      assert length(manifest["modules"]) == 1
    end

    test "writes multiple modules", %{output: output} do
      Manifest.run([
        "Descripex.Manifest",
        "Descripex.Describe",
        "--output",
        output
      ])

      manifest = output |> File.read!() |> Jason.decode!()
      assert length(manifest["modules"]) == 2

      names = Enum.map(manifest["modules"], & &1["module"])
      assert "Descripex.Manifest" in names
      assert "Descripex.Describe" in names
    end

    test "--pretty produces indented JSON", %{output: output} do
      Manifest.run([
        "Descripex.Manifest",
        "--pretty",
        "--output",
        output
      ])

      json = File.read!(output)
      assert json =~ "\n"
      assert json =~ "  "
      assert {:ok, _} = Jason.decode(json)
    end

    test "--pretty without Jason loads runtime config and writes compact JSON", %{tmp_dir: dir, output: output} do
      File.write!(Path.join(dir, "mix.exs"), """
      defmodule Export.MixProject do
        use Mix.Project
        def project, do: [app: :export_fixture, prune_code_paths: false, version: "0.1.0"]
      end
      """)

      File.mkdir_p!(Path.join(dir, "config"))

      File.write!(Path.join(dir, "config/runtime.exs"), """
      import Config
      config :descripex, manifest_modules: [String]
      """)

      {log, status} =
        System.cmd(
          "elixir",
          ["-pa", Mix.Project.compile_path(), "-S", "mix", "descripex.manifest", "--pretty", "-o", output],
          cd: dir,
          stderr_to_stdout: true
        )

      assert status == 0, log
      assert log =~ "writing compact JSON"
      json = File.read!(output)
      refute json =~ "\n"
      assert [%{"module" => "String"}] = JSON.decode!(json)["modules"]
    end

    test "compact JSON by default (no --pretty)", %{output: output} do
      Manifest.run([
        "Descripex.Manifest",
        "--output",
        output
      ])

      json = File.read!(output)
      lines = String.split(json, "\n", trim: true)
      assert length(lines) == 1
    end
  end

  describe "run/1 with --app flag" do
    test "discovers annotated modules in the :descripex app", %{output: output} do
      Manifest.run([
        "--app",
        "descripex",
        "--output",
        output
      ])

      manifest = output |> File.read!() |> Jason.decode!()
      assert manifest["modules"] != []

      module_names = Enum.map(manifest["modules"], & &1["module"])
      assert module_names == Enum.sort(module_names)
      assert "Descripex.Manifest" in module_names
      assert "Descripex.Describe" in module_names
    end

    test "raises with clear message for unknown app name", %{output: output} do
      assert_raise Mix.Error, ~r/Unknown application :nonexistent_app_xyz/, fn ->
        Manifest.run([
          "--app",
          "nonexistent_app_xyz",
          "--output",
          output
        ])
      end
    end

    test "raises when app has no annotated modules", %{output: output} do
      assert_raise Mix.Error, ~r/No Descripex-annotated modules found/, fn ->
        Manifest.run([
          "--app",
          "logger",
          "--output",
          output
        ])
      end
    end
  end

  describe "run/1 with config fallback" do
    test "reads from :descripex, :manifest_modules config", %{output: output} do
      Application.put_env(:descripex, :manifest_modules, [Descripex.Manifest])

      Manifest.run(["--output", output])

      manifest = output |> File.read!() |> Jason.decode!()
      assert length(manifest["modules"]) == 1
      assert hd(manifest["modules"])["module"] == "Descripex.Manifest"
    end
  end

  describe "run/1 error cases" do
    test "rejects existing non-application atoms" do
      assert_raise Mix.Error, ~r/Unknown application :ok/, fn -> Manifest.run(["--app", "ok"]) end
    end

    test "rejects invalid options and unknown modules" do
      assert_raise Mix.Error, ~r/--unknown/, fn -> Manifest.run(["--unknown"]) end
      assert_raise Mix.Error, ~r/Unknown module Missing.Example/, fn -> Manifest.run(["Missing.Example"]) end
    end

    test "reports write failures", %{tmp_dir: dir} do
      assert_raise Mix.Error, ~r/could not write/, fn -> Manifest.run(["Descripex.Manifest", "-o", dir]) end
    end

    test "rejects empty configured modules", %{output: output} do
      Application.put_env(:descripex, :manifest_modules, [])
      assert_raise Mix.Error, ~r/No modules specified/, fn -> Manifest.run(["-o", output]) end
      refute File.exists?(output)
    end

    test "raises when no modules specified and no config" do
      Application.delete_env(:descripex, :manifest_modules)

      assert_raise Mix.Error, ~r/No modules specified/, fn ->
        Manifest.run(["--output", "/dev/null"])
      end
    end
  end

  describe "run/1 output alias" do
    test "-o works as alias for --output", %{output: output} do
      Manifest.run([
        "Descripex.Manifest",
        "-o",
        output
      ])

      assert File.exists?(output)
      assert {:ok, _} = output |> File.read!() |> Jason.decode()
    end
  end
end
