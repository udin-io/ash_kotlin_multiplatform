# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Manifest.BuildManifestTest do
  @moduledoc """
  What `BuildManifest` puts on the DSL state, read back the way a consumer reads
  it: through `Spark.Dsl.Extension.get_persisted/3` on a compiled module.
  """
  use ExUnit.Case, async: true

  alias AshKotlinMultiplatform.Manifest.Transformers.BuildManifest
  alias AshKotlinMultiplatform.Test

  defp manifest, do: AshKotlinMultiplatform.Manifest.manifest(Test.Manifest)

  describe "the persisted manifest" do
    test "is an %Ash.Info.Manifest{}" do
      assert %Ash.Info.Manifest{} = manifest()
    end

    test "carries every resource named in a kotlin_rpc block" do
      modules = Enum.map(manifest().resources, & &1.module)

      for resource <- [Test.Author, Test.Book, Test.Event, Test.Todo, Test.User] do
        assert resource in modules,
               "#{inspect(resource)} is in a kotlin_rpc block but not in the manifest"
      end
    end

    test "carries a resource that is only reachable through a relationship" do
      # Test.Secret is published to no rpc_action. It is reachable only by
      # walking Author.secrets, so its presence proves reachability ran.
      modules = Enum.map(manifest().resources, & &1.module)
      assert Test.Secret in modules
    end
  end

  describe "entrypoints" do
    test "one per rpc_action, carrying the rpc_action and its domain" do
      entrypoint = entrypoint_named(:list_todos)

      assert entrypoint.resource == Test.Todo
      assert entrypoint.action.name == :read
      assert entrypoint.config.ash_kotlin_multiplatform.domain == Test.Domain
      assert entrypoint.config.ash_kotlin_multiplatform.rpc_action.name == :list_todos
      assert is_nil(Map.get(entrypoint.config.ash_kotlin_multiplatform, :typed_query))
    end

    test "two rpc_actions on one resource and action produce two distinct entrypoints" do
      list = entrypoint_named(:list_todos)
      get = entrypoint_named(:get_todo)

      assert list.resource == get.resource
      assert list.action.name == get.action.name
      refute list == get

      assert list.config.ash_kotlin_multiplatform.rpc_action.name == :list_todos
      assert get.config.ash_kotlin_multiplatform.rpc_action.name == :get_todo
    end
  end

  # `ash_rpc` serves whatever the manifest holds, so a private name in it is a
  # private field a client can read.
  describe "private fields" do
    test "none has a client name, on any resource" do
      named =
        for {module, resource} <- AshRpc.Manifest.resource_lookup(manifest()),
            name <- Map.keys(AshRpc.Manifest.Custom.field_names(resource)),
            do: {module, name}

      assert {Test.Book, :author} in named
      assert for({module, name} <- named, not public?(module, name), do: {module, name}) == []
    end

    defp public?(module, name), do: Ash.Resource.Info.field(module, name).public?
  end

  describe "resources compiled before generating" do
    # Ash's reachability walk skips a resource that is not loaded yet. Under
    # parallel compilation, compiling only the kotlin_rpc resources first left
    # `SecretNote` out of `manifest.types` in 6 of 6 edits to `secret_note.ex`:
    # it is reached only through `Secret`, which no kotlin_rpc block names
    # (#84). The race did not reproduce inside ExUnit, so this pins the list.
    test "include every domain resource, not only the kotlin_rpc ones" do
      compiled = BuildManifest.resources_to_compile([Test.Domain])

      assert Test.Secret in compiled
      assert Test.Vault in compiled
      assert Test.Todo in compiled
    end
  end

  defp entrypoint_named(name) do
    Enum.find(manifest().entrypoints, fn entrypoint ->
      case entrypoint.config do
        %{ash_kotlin_multiplatform: %{rpc_action: %{name: ^name}}} -> true
        _ -> false
      end
    end) || flunk("no entrypoint for rpc_action #{inspect(name)}")
  end
end
