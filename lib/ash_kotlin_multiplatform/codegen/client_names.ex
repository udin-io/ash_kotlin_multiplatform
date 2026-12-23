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
  The field a client name stands for on `resource`, or `nil`.

  A name such as `sha256Sum` does not turn back into `sha256_sum` by its
  letters, so a request's name is looked up and never converted.
  """
  @spec original_field(module(), String.t()) :: atom() | nil
  def original_field(resource, client_name) do
    Manifest.manifest()
    |> AshRpc.Manifest.resource_lookup()
    |> Map.get(resource)
    |> Custom.client_field_names()
    |> Map.get(client_name)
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
