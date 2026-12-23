# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.MappingSource do
  @moduledoc """
  Tells `ash_rpc` how this library's DSL names things: which resources a client
  may see, the names it uses for their fields and inputs, and one entrypoint per
  `rpc_action`.

  `AshKotlinMultiplatform.Manifest.Transformers.DecorateManifest` hands this
  module to `AshRpc.Manifest.Decorator.decorate/3` while the manifest compiles.
  The code generators read the names back from the manifest, so the client sends
  the names the server knows.
  """

  @behaviour AshRpc.MappingSource

  alias AshKotlinMultiplatform.Codegen.TypeIntrospection
  alias AshKotlinMultiplatform.Manifest.Entrypoints
  alias AshKotlinMultiplatform.Resource.Info

  @namespace Entrypoints.namespace()

  @impl true
  def output_formatter, do: AshKotlinMultiplatform.output_field_formatter()

  @doc """
  A client may see a resource only when it uses `AshKotlinMultiplatform.Resource`.

  This is what stops a request from walking a public relationship into a
  resource the app never published.
  """
  @impl true
  def exposed_resource?(resource), do: Info.kotlin_multiplatform_resource?(resource)

  @impl true
  def field_names(resource),
    do: resource |> Info.kotlin_multiplatform_field_names() |> to_client_names()

  @impl true
  def argument_names(resource, action) do
    resource
    |> Info.kotlin_multiplatform_argument_names()
    |> Keyword.get(action, [])
    |> to_client_names()
  end

  @impl true
  def type_field_names(type) do
    if TypeIntrospection.interop_field_names?(type),
      do: to_client_names(type.interop_field_names())
  end

  @doc """
  One entrypoint per `rpc_action`. A `typed_query` has none, because no request
  names one.
  """
  @impl true
  def entrypoint(
        %{config: %{@namespace => %{rpc_action: rpc_action, domain: domain}}} = entrypoint
      ) do
    %AshRpc.Entrypoint{
      name: to_string(rpc_action.name),
      domain: domain,
      resource: entrypoint.resource,
      action: rpc_action.action,
      read_action: rpc_action.read_action,
      get?: rpc_action.get?,
      get_by: rpc_action.get_by,
      identities: rpc_action.identities,
      not_found_error?: rpc_action.not_found_error?,
      enable_filter?: rpc_action.enable_filter?,
      enable_sort?: rpc_action.enable_sort?,
      exposed_metadata_fields:
        AshRpc.Introspection.get_exposed_metadata_fields(rpc_action, entrypoint.action),
      metadata_field_names: to_client_names(rpc_action.metadata_field_names)
    }
  end

  def entrypoint(_typed_query), do: nil

  @doc """
  The fields of a money value, which the generated `AshMoney` class reads.

  Its type is a custom one with no field types of its own, and `ash_rpc` refuses
  such a type unless its fields are declared.
  """
  @impl true
  def custom_type_fields(AshMoney.Types.Money),
    do: [currency: [type: :string], amount: [type: :decimal]]

  def custom_type_fields(_type), do: nil

  @impl true
  def custom_type_fields_hint(type) do
    "Make #{inspect(type)} an `Ash.Type.NewType` over `:map` or `:struct` with a " <>
      "`fields` constraint, so each field has a type and a client name."
  end

  defp to_client_names(names),
    do: Map.new(names || [], fn {name, client_name} -> {name, to_string(client_name)} end)
end
