# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Codegen.TypeIntrospection do
  @moduledoc """
  Questions the generators and the verifiers ask about an Ash type.

  These read live modules, not the manifest: a verifier runs while the domain
  compiles, before a manifest exists.
  """

  @doc "Whether `type` is an Ash resource with the embedded data layer."
  @spec embedded_resource?(term()) :: boolean()
  def embedded_resource?(type) when is_atom(type),
    do: Ash.Resource.Info.resource?(type) and Ash.Resource.Info.embedded?(type)

  def embedded_resource?(_type), do: false

  @doc "The members a union, or an array of unions, declares."
  @spec union_types(term(), keyword()) :: keyword()
  def union_types(Ash.Type.Union, constraints), do: Keyword.get(constraints, :types, [])

  def union_types({:array, Ash.Type.Union}, constraints),
    do: constraints |> Keyword.get(:items, []) |> Keyword.get(:types, [])

  def union_types(_type, _constraints), do: []

  @doc """
  The type under one `Ash.Type.NewType`, with the constraints the NewType adds.

  A NewType that declares `interop_field_names/0` becomes `instance_of` in the
  constraints, unless they name one already, so its field names stay reachable.
  Any other type comes back unchanged.
  """
  @spec unwrap_new_type(term(), keyword()) :: {term(), keyword()}
  def unwrap_new_type(type, constraints) when is_atom(type) do
    if Ash.Type.NewType.new_type?(type) do
      # `do_init/1` merges the NewType's own constraints in.
      # `Ash.Type.NewType.constraints/2` returns only the ones passed here for a
      # type that is not lazy.
      constraints =
        case type.do_init(constraints) do
          {:ok, merged} -> merged
          {:error, _reason} -> constraints
        end

      {Ash.Type.NewType.subtype_of(type), keep_field_names(type, constraints)}
    else
      {type, constraints}
    end
  end

  def unwrap_new_type(type, constraints), do: {type, constraints}

  defp keep_field_names(type, constraints) do
    if interop_field_names?(type),
      do: Keyword.put_new(constraints, :instance_of, type),
      else: constraints
  end

  @doc "Whether `module` declares `interop_field_names/0`, its own client names."
  @spec interop_field_names?(term()) :: boolean()
  def interop_field_names?(module) when is_atom(module) and not is_nil(module),
    do: Code.ensure_loaded?(module) and function_exported?(module, :interop_field_names, 0)

  def interop_field_names?(_module), do: false
end
