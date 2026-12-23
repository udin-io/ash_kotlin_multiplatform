# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Manifest.Transformers.BuildManifest do
  @moduledoc """
  Builds one app-wide `%Ash.Info.Manifest{}` from every domain's `kotlin_rpc`
  block and persists it as `:manifest`. It also persists the `kotlin_rpc`
  resources as `:rpc_resources`, which
  `AshKotlinMultiplatform.Manifest.published_resources/1` reads.
  `AshKotlinMultiplatform.Manifest.Transformers.DecorateManifest` runs next and
  adds the client's names.

  ## Only public fields

  `ash_rpc` serves every field, relationship, calculation and aggregate the
  manifest holds, and never looks at `public?` itself. So the generator's
  `include_private_*?` options must stay off: with one on, a client could select
  what the resource keeps private.

  ## Why every module is forced to compile

  Ash builds the manifest from modules that are loaded. Under parallel
  compilation one of them may not be ready, and it is then missing with no
  warning. `Code.ensure_compiled!/1` before generating, and again over the
  finished manifest, removes the race. The second pass reads the manifest,
  because relationships and embedded resources reach modules that no `kotlin_rpc`
  block names.

  The first pass compiles every resource of every domain, not only the
  `kotlin_rpc` ones. A type can be reached only through a resource no
  `kotlin_rpc` block names: compiling just the published ones dropped
  `Test.SecretNote` in 6 of 6 edits to it (#84), and the generated file then
  lacked its class.
  """

  use Spark.Dsl.Transformer

  alias AshKotlinMultiplatform.Manifest.Entrypoints
  alias Spark.Dsl.Transformer

  @impl true
  def after?(AshKotlinMultiplatform.Manifest.Transformers.DecorateManifest), do: false
  def after?(_), do: true

  @impl true
  def transform(dsl_state) do
    otp_app = Transformer.get_persisted(dsl_state, :otp_app)
    domains = Transformer.get_persisted(dsl_state, :domains) || Ash.Info.domains(otp_app)

    rpc_resources = Entrypoints.rpc_resources(domains)
    domains |> resources_to_compile() |> Enum.each(&Code.ensure_compiled!/1)

    {:ok, manifest} =
      Ash.Info.Manifest.Generator.generate(
        otp_app: otp_app,
        action_entrypoints: Entrypoints.action_entrypoints(domains, rpc_resources)
      )

    ensure_all_modules_compiled(manifest)

    {:ok,
     dsl_state
     |> Transformer.persist(:manifest, manifest)
     |> Transformer.persist(:rpc_resources, rpc_resources)}
  end

  @doc false
  # Every resource of every domain, and every kotlin_rpc resource. Public only
  # so a test can pin the list: the race it prevents did not reproduce inside
  # ExUnit.
  def resources_to_compile(domains) do
    domains
    |> Enum.flat_map(&Ash.Domain.Info.resources/1)
    |> Enum.concat(Entrypoints.rpc_resources(domains))
    |> Enum.uniq()
  end

  defp ensure_all_modules_compiled(%Ash.Info.Manifest{resources: resources, types: types}) do
    Enum.each(resources, fn %Ash.Info.Manifest.Resource{module: module} ->
      if is_atom(module) and not is_nil(module), do: Code.ensure_compiled!(module)
    end)

    Enum.each(types, fn
      %Ash.Info.Manifest.Type{kind: :embedded_resource, module: module} when is_atom(module) ->
        if not is_nil(module), do: Code.ensure_compiled!(module)

      _ ->
        :ok
    end)
  end
end
