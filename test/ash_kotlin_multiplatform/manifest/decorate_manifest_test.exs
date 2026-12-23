# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Manifest.DecorateManifestTest do
  @moduledoc """
  The persisted manifest holds the names a client sends, and refuses two
  operations with one name.
  """
  use ExUnit.Case, async: true

  alias AshKotlinMultiplatform.Manifest
  alias AshKotlinMultiplatform.Test

  defp entrypoints,
    do: Test.Manifest |> Manifest.manifest() |> AshRpc.Manifest.entrypoint_lookup()

  describe "the requests a manifest answers" do
    test "are the rpc_actions of the DSL, under their client-facing names" do
      declared =
        Test.Domain
        |> AshKotlinMultiplatform.Rpc.Info.kotlin_rpc()
        |> Enum.flat_map(& &1.rpc_actions)
        |> MapSet.new(&to_string(&1.name))

      assert MapSet.new(Map.keys(entrypoints())) == declared
    end

    test "are two when one action is published twice" do
      assert %{"list_todos" => list, "get_todo" => get} = entrypoints()

      assert {list.resource, list.action} == {get.resource, get.action}
      refute list == get
    end

    test "do not include a typed query, which only names a list of fields" do
      names = Test.ScopedManifest |> Manifest.manifest() |> AshRpc.Manifest.entrypoint_lookup()

      assert Map.keys(names) == ["scoped_list_books"]
    end
  end

  describe "the :domains option" do
    test "scopes the manifest to exactly the domains named" do
      modules = Test.ScopedManifest |> Manifest.manifest() |> Map.fetch!(:resources)
      modules = Enum.map(modules, & &1.module)

      assert Test.Book in modules
      refute Test.Todo in modules
    end
  end

  # The manifest is the first place that sees both domains, so each manifest is
  # compiled inside its test: one in `test/support` would stop the whole suite.
  describe "one name claimed by two domains" do
    test "two rpc_actions claiming the same name raise, naming both" do
      assert_raise Spark.Error.DslError, ~r/create_thing/, fn ->
        Code.compile_string("""
        defmodule AshKotlinMultiplatform.Test.PutUniqueGuard.RpcActionManifest do
          use AshKotlinMultiplatform.Manifest,
            otp_app: :ash_kotlin_multiplatform,
            domains: [
              AshKotlinMultiplatform.Test.PutUniqueGuard.RpcActionDomainOne,
              AshKotlinMultiplatform.Test.PutUniqueGuard.RpcActionDomainTwo
            ]
        end
        """)
      end
    end

    test "two typed_queries claiming the same name raise, naming both" do
      assert_raise Spark.Error.DslError, ~r/thing_titles/, fn ->
        Code.compile_string("""
        defmodule AshKotlinMultiplatform.Test.PutUniqueGuard.TypedQueryManifest do
          use AshKotlinMultiplatform.Manifest,
            otp_app: :ash_kotlin_multiplatform,
            domains: [
              AshKotlinMultiplatform.Test.PutUniqueGuard.TypedQueryDomainOne,
              AshKotlinMultiplatform.Test.PutUniqueGuard.TypedQueryDomainTwo
            ]
        end
        """)
      end
    end
  end
end
