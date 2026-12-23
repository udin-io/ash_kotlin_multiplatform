# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Codegen.DefaultFields do
  @moduledoc """
  The `fields` a generated function sends when the app picks none.

  The server answers only with fields a request names, and refuses an empty list
  or a nested value with no fields of its own. So each generated config defaults
  to the record's public attributes, with a selection inside each embedded
  resource, typed map and union member.

  Relationships, calculations and aggregates stay out: they cost a query, and
  the app asks for them by name.
  """

  alias Ash.Info.Manifest.Type
  alias AshKotlinMultiplatform.Manifest
  alias AshRpc.Manifest.Custom

  @type selection :: [String.t() | %{String.t() => selection()}]

  @doc """
  The default selection of `action_name` on `resource`, in client names.

  A generic action selects from what it returns. `[]` means the action returns
  nothing with fields to pick, such as a string or an untyped map.
  """
  @spec for_action(module(), atom(), module()) :: selection()
  def for_action(resource, action_name, manifest_module \\ Manifest.manifest_module()) do
    manifest = Manifest.manifest(manifest_module)

    lookups = %{
      resources: AshRpc.Manifest.resource_lookup(manifest),
      types: AshRpc.Manifest.type_lookup(manifest)
    }

    case Manifest.action!(manifest_module, resource, action_name) do
      %{type: :action, returns: returns} -> fields_of(returns, [], lookups) || []
      _reads_or_writes -> resource_fields(resource, [], lookups)
    end
  end

  @doc """
  Writes a selection as a Kotlin expression.

      iex> AshKotlinMultiplatform.Codegen.DefaultFields.to_kotlin(["id", %{"meta" => ["isbn"]}])
      ~s|listOf("id", mapOf("meta" to listOf("isbn")))|
  """
  @spec to_kotlin(selection()) :: String.t()
  def to_kotlin([]), do: "emptyList()"

  def to_kotlin(selection) do
    entries =
      Enum.map_join(selection, ", ", fn
        name when is_binary(name) ->
          inspect(name)

        nested ->
          [{name, fields}] = Map.to_list(nested)
          "mapOf(#{inspect(name)} to #{to_kotlin(fields)})"
      end)

    "listOf(#{entries})"
  end

  # The selection inside a value of this type, or `nil` for one that takes none.
  # `[]` means it needs one and there is nothing left to pick, so the field that
  # holds it is left out. `path` holds the types we are inside, so a type that
  # contains itself ends.
  defp fields_of(nil, _path, _lookups), do: nil

  defp fields_of(%Type{kind: :array, item_type: item}, path, lookups),
    do: fields_of(item, path, lookups)

  defp fields_of(%Type{kind: :type_ref, module: module}, path, lookups) do
    if module in path do
      []
    else
      lookups.types
      |> AshRpc.Introspection.named_type_definition(module)
      |> fields_of([module | path], lookups)
    end
  end

  defp fields_of(%Type{kind: kind} = type, path, lookups)
       when kind in [:resource, :embedded_resource],
       do: type |> Type.effective_resource() |> resource_fields(path, lookups)

  defp fields_of(%Type{kind: :union, members: members} = type, path, lookups) do
    names = Custom.type_member_names(type)
    select(members, names, path, lookups)
  end

  defp fields_of(%Type{kind: kind} = type, path, lookups)
       when kind in [:map, :struct, :keyword, :tuple] do
    resource = Type.effective_module(type)

    cond do
      # `ash_rpc` has fields for it, and today's server sends it whole.
      Custom.custom_type?(type) ->
        nil

      Map.has_key?(lookups.resources, resource) ->
        resource_fields(resource, path, lookups)

      Type.has_fields?(type) ->
        type |> Type.get_fields() |> select(Custom.type_field_names(type), path, lookups)

      true ->
        nil
    end
  end

  defp fields_of(%Type{}, _path, _lookups), do: nil

  # A resource the manifest gives no client names is one a request cannot name
  # the fields of.
  defp resource_fields(resource, path, lookups) do
    manifest_resource = Map.get(lookups.resources, resource)

    if resource in path do
      []
    else
      resource
      |> Ash.Resource.Info.public_attributes()
      |> Enum.map(&%{name: &1.name, type: manifest_resource.fields[&1.name].type})
      |> select(Custom.field_names(manifest_resource), [resource | path], lookups)
    end
  end

  defp select(entries, names, path, lookups) do
    Enum.flat_map(entries, fn %{name: name, type: type} ->
      case {names[name], fields_of(type, path, lookups)} do
        {nil, _fields} -> []
        {client_name, nil} -> [client_name]
        {_client_name, []} -> []
        {client_name, fields} -> [%{client_name => fields}]
      end
    end)
  end
end
