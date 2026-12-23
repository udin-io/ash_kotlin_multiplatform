# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Manifest.Transformers.DecorateManifest do
  @moduledoc """
  Adds the client's names to the manifest `BuildManifest` persisted, and persists
  the result.

  `AshRpc.Manifest.Decorator.decorate/3` does the work, with
  `AshKotlinMultiplatform.Rpc.MappingSource` for the names. It writes under
  `custom.ash_rpc`, where the code generators and `ash_rpc`'s request path both
  read them back. It raises for a contract nobody could serve: two inputs with one
  client name, or a struct with no declared fields.

  Two mistakes are checked here first, because `ash_rpc`'s message for them names
  our mapping source and not the app's own code: one client-facing name taken by
  two actions, and an `rpc_action` on a resource without the Kotlin extension.
  """

  use Spark.Dsl.Transformer

  alias AshKotlinMultiplatform.Manifest.Entrypoints
  alias AshKotlinMultiplatform.Rpc.MappingSource
  alias AshRpc.Manifest.Decorator
  alias Spark.Dsl.Transformer

  @namespace Entrypoints.namespace()

  @impl true
  def after?(AshKotlinMultiplatform.Manifest.Transformers.BuildManifest), do: true
  def after?(_), do: false

  @impl true
  def transform(dsl_state) do
    case Transformer.get_persisted(dsl_state, :manifest) do
      nil ->
        {:ok, dsl_state}

      manifest ->
        ensure_unique_names!(manifest.entrypoints, :rpc_action)
        ensure_unique_names!(manifest.entrypoints, :typed_query)
        ensure_exposed!(manifest.entrypoints)

        {:ok,
         Transformer.persist(dsl_state, :manifest, Decorator.decorate(manifest, MappingSource))}
    end
  end

  # `ash_rpc` serves no fields of a resource it does not expose. A generic action
  # is fine: its answer is typed by what it returns.
  defp ensure_exposed!(entrypoints) do
    for %{config: %{@namespace => %{rpc_action: %{name: name}}}} = entrypoint <- entrypoints,
        entrypoint.action.type != :action,
        not MappingSource.exposed_resource?(entrypoint.resource) do
      raise Spark.Error.DslError,
        module: entrypoint.resource,
        path: [:kotlin_rpc, :rpc_action],
        message: """
        rpc_action #{inspect(name)} publishes #{inspect(entrypoint.resource)}, which does not \
        use the Kotlin extension. Add it to the resource:

            use Ash.Resource, extensions: [AshKotlinMultiplatform.Resource]
        """
    end
  end

  # Two operations with one name is a request nobody can route. The DSL cannot
  # catch it: the names are in different domains' kotlin_rpc blocks, and no
  # verifier sees more than one domain.
  defp ensure_unique_names!(entrypoints, key) do
    named =
      for %{config: %{@namespace => %{^key => %{name: name}}}} = entrypoint <- entrypoints,
          do: {to_string(name), entrypoint}

    for {name, [first, second | _]} <- Enum.group_by(named, &elem(&1, 0), &elem(&1, 1)) do
      raise Spark.Error.DslError,
        module: __MODULE__,
        path: [:kotlin_rpc, key],
        message: """
        Two #{key} entries claim the client-facing name #{inspect(name)}:

          #{inspect(first.resource)}.#{first.action.name}
          #{inspect(second.resource)}.#{second.action.name}

        The name a client sends must be unique across every domain in the
        manifest, not just within one kotlin_rpc block.
        """
    end
  end
end
