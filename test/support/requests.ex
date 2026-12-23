# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Test.Requests do
  @moduledoc """
  Sends what the generated client sends, and reads what it reads.

  A test that calls `serve/1` or `serve_with_formatter/1` writes application env,
  so its module must be `async: false`.
  """

  alias AshKotlinMultiplatform.Codegen.DefaultFields
  alias AshKotlinMultiplatform.Manifest
  alias AshKotlinMultiplatform.Rpc.Runner
  alias AshKotlinMultiplatform.Test.OverrideManifest

  @doc "Runs a request and returns the response."
  def run(params, opts \\ []), do: Runner.run_action(:ash_kotlin_multiplatform, params, opts)

  @doc "Checks a request without running its action."
  def validate(params, opts \\ []),
    do: Runner.validate_action(:ash_kotlin_multiplatform, params, opts)

  @doc """
  Runs `action` with the `fields` its generated config starts with.
  """
  def run_with_default_fields(action, params \\ %{}) do
    %{resource: resource, action: ash_action} =
      Manifest.manifest() |> AshRpc.Manifest.entrypoint_lookup() |> Map.fetch!(action)

    params
    |> Map.merge(%{
      "action" => action,
      "fields" => DefaultFields.for_action(resource, ash_action)
    })
    |> run()
  end

  @doc "The one error of a refused request."
  def error(response) do
    %{"success" => false, "errors" => [error]} = response
    error
  end

  @doc """
  The text a client shows: the message with each `%{name}` filled in from `vars`,
  as `AshRpcError.message` does in Kotlin.
  """
  def text(%{"message" => message, "vars" => vars}) do
    Regex.replace(~r/%\{(\w+)\}/, message, fn _place, name ->
      vars |> Map.fetch!(name) |> List.wrap() |> Enum.map_join(", ", &to_string/1)
    end)
  end

  @doc "Answers requests from another manifest until the test ends."
  def serve(manifest_module) do
    original = Application.fetch_env!(:ash_kotlin_multiplatform, :manifest)
    Application.put_env(:ash_kotlin_multiplatform, :manifest, manifest_module)

    ExUnit.Callbacks.on_exit(fn ->
      OverrideManifest.clear()
      Application.put_env(:ash_kotlin_multiplatform, :manifest, original)
    end)
  end

  @doc """
  Answers requests, and generates code, as an app compiled with this
  `output_field_formatter` does.
  """
  def serve_with_formatter(formatter) do
    manifest =
      AshKotlinMultiplatform.Test.Manifest
      |> Manifest.manifest()
      |> AshRpc.Manifest.redecorate(output_formatter: formatter)

    OverrideManifest.put(%{manifest: manifest})
    serve(OverrideManifest)
  end
end
