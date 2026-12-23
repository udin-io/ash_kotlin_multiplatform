# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Codegen.ClientNames do
  @moduledoc """
  The names a generated client reads and sends, read from the manifest.

  The server matches the names in a request against the same manifest, so a name
  in the generated Kotlin cannot differ from the one the server knows.
  """

  alias AshKotlinMultiplatform.Manifest
  alias AshKotlinMultiplatform.Resource.Info
  alias AshRpc.Manifest.Custom

  @doc """
  The client name of a resource's field or relationship.

  A resource the manifest holds no client names for is one no request reaches.
  Its filter type is generated all the same, so its fields take the name they
  would have.
  """
  @spec field(module(), atom()) :: String.t()
  def field(resource, name) do
    manifest = Manifest.manifest()

    manifest
    |> AshRpc.Manifest.resource_lookup()
    |> Map.get(resource)
    |> Custom.field_names()
    |> Map.get_lazy(name, fn ->
      Info.client_field_name(resource, name, AshRpc.Manifest.output_formatter(manifest))
    end)
  end

  @doc """
  The client names of an action's inputs, by argument and attribute name.
  """
  @spec inputs(module(), atom()) :: %{atom() => String.t()}
  def inputs(resource, action_name) do
    resource
    |> Manifest.action!(action_name)
    |> Custom.action_expected_input_keys()
    |> Map.new(fn {client_name, name} -> {name, client_name} end)
  end

  @doc """
  The client names of the metadata an `rpc_action` exposes, by metadata name.
  """
  @spec metadata(atom()) :: %{atom() => String.t()}
  def metadata(rpc_action_name) do
    Manifest.manifest()
    |> AshRpc.Manifest.entrypoint_lookup()
    |> Map.get(to_string(rpc_action_name))
    |> Custom.entrypoint_metadata_field_names()
  end

  @doc """
  How the manifest's formatter writes a name that belongs to the protocol:
  `:get_by`, `:has_more`, `:success`.
  """
  @spec wire(atom() | String.t()) :: String.t()
  def wire(name) do
    AshRpc.FieldFormatter.format_field_name(
      name,
      AshRpc.Manifest.output_formatter(Manifest.manifest())
    )
  end

  @doc """
  The `@SerialName` line that goes above a Kotlin property for a protocol name,
  or `""` when the two are the same.
  """
  @spec serial_name(String.t(), atom()) :: String.t()
  def serial_name(property, name) do
    wire_name = wire(name)
    if wire_name == property, do: "", else: "@SerialName(\"#{wire_name}\")\n    "
  end

  @doc """
  A Kotlin property for a client name: `{annotation, property_name}`.

  Kotlin properties are always camelCase, so a client name in another casing
  goes in a `@SerialName` on the line above.
  """
  @spec property(String.t()) :: {String.t(), String.t()}
  def property(client_name) do
    property = AshRpc.Case.snake_to_camel_case(client_name)

    if client_name == property,
      do: {"", property},
      else: {"@SerialName(\"#{client_name}\")\n    ", property}
  end
end
