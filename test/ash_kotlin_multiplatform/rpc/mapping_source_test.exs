# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.MappingSourceTest do
  @moduledoc """
  The client names and entrypoints `ash_rpc` reads from the manifest.
  """
  use ExUnit.Case, async: true

  alias AshKotlinMultiplatform.Manifest
  alias AshKotlinMultiplatform.Test
  alias AshRpc.Manifest.Custom

  defp resource(module),
    do:
      Test.Manifest |> Manifest.manifest() |> AshRpc.Manifest.resource_lookup() |> Map.get(module)

  defp input_names(resource, action) do
    Test.Manifest
    |> Manifest.manifest()
    |> AshRpc.Manifest.action_lookup()
    |> Map.fetch!({resource, action})
    |> Custom.action_expected_input_keys()
  end

  defp entrypoint(name),
    do:
      Test.Manifest |> Manifest.manifest() |> AshRpc.Manifest.entrypoint_lookup() |> Map.get(name)

  # Built inside a test: a manifest module that fails to compile in
  # `test/support` would stop the whole suite.
  defp build(domain) do
    name = "AshKotlinMultiplatform.Test.MappingSource.Built#{System.unique_integer([:positive])}"

    [{module, _}] =
      Code.compile_string("""
      defmodule #{name} do
        use AshKotlinMultiplatform.Manifest,
          otp_app: :ash_kotlin_multiplatform,
          domains: [#{inspect(domain)}]
      end
      """)

    Manifest.manifest(module)
  end

  # Spark wraps what a transformer raises, so only the message is ours.
  defp compile_error(domain) do
    build(domain)
    flunk("#{inspect(domain)} compiled into a manifest")
  rescue
    error in [RuntimeError, Spark.Error.DslError] -> Exception.message(error)
  end

  describe "client names" do
    test "a field without an override takes the configured casing" do
      assert Custom.field_names(resource(Test.Event)).starts_on == "startsOn"
    end

    test "a field_names override wins" do
      assert Custom.field_names(resource(Test.Author)).address_line_1 == "addressLine1"
    end

    test "an argument_names override wins, and the other inputs take the casing" do
      assert input_names(Test.Author, :sign_up) == %{
               "anonymous" => :anonymous?,
               "penName" => :pen_name,
               "contactLine2" => :contact_line_2,
               "name" => :name,
               "email" => :email
             }
    end

    test "a type's interop_field_names win, and its other fields take the casing" do
      type =
        Test.MappingSource.PricedDomain
        |> build()
        |> AshRpc.Manifest.type_lookup()
        |> Map.fetch!(Test.MappingSource.Point)

      assert Custom.type_field_names(type) == %{pos_x: "x", pos_y: "posY"}
    end

    test "a money value has a currency and an amount" do
      type =
        Test.MappingSource.PricedDomain
        |> build()
        |> AshRpc.Manifest.type_lookup()
        |> Map.fetch!(AshMoney.Types.Money)

      assert Custom.type_field_names(type) == %{currency: "currency", amount: "amount"}
    end
  end

  describe "exposed resources" do
    test "a resource with the Kotlin extension is exposed" do
      assert Custom.exposed?(resource(Test.Author))
    end

    test "a resource without it is not, however public the relationship to it" do
      assert %{} = resource(Test.Secret)
      refute Custom.exposed?(resource(Test.Secret))
    end
  end

  describe "entrypoints" do
    test "there is one for each rpc_action, under the name a client sends" do
      names = Test.Manifest |> Manifest.manifest() |> AshRpc.Manifest.entrypoint_lookup()

      assert Enum.sort(Map.keys(names)) ==
               Enum.sort(Map.keys(Manifest.rpc_action_lookup(Test.Manifest)))
    end

    test "each names its domain, resource and action" do
      assert %{domain: Test.Domain, resource: Test.Author, action: :sign_up} =
               entrypoint("sign_up_author")
    end

    test "the rpc_action's own options reach it" do
      assert %{get_by: [:id], not_found_error?: true} = entrypoint("fetch_author")
      assert %{get_by: [:email], not_found_error?: false} = entrypoint("find_author")
      assert %{identities: [:unique_email]} = entrypoint("destroy_author_by_email")
      assert %{enable_filter?: false, enable_sort?: true} = entrypoint("list_books_unfiltered")
      assert %{enable_filter?: true, enable_sort?: false} = entrypoint("list_books_fixed_order")
      assert %{exposed_metadata_fields: [:registered_at]} = entrypoint("register_event_narrow")
    end

    test "an action that names no option keeps the defaults" do
      assert %{
               get?: false,
               get_by: [],
               identities: [:_primary_key],
               not_found_error?: true,
               enable_filter?: true,
               enable_sort?: true,
               exposed_metadata_fields: []
             } = entrypoint("update_todo")
    end

    test "a typed_query is not one, because a client never calls it by name" do
      names = Test.ScopedManifest |> Manifest.manifest() |> AshRpc.Manifest.entrypoint_lookup()

      assert Map.keys(names) == ["scoped_list_books"]
    end
  end

  describe "a contract that cannot be served fails to compile" do
    test "two inputs with one client name, naming the action" do
      message = compile_error(Test.MappingSource.ClashingDomain)

      assert message =~ ":rename"
      assert message =~ ~s(both map to "newTitle")
    end

    test "a published resource without the Kotlin extension, naming the fix" do
      message = compile_error(Test.MappingSource.UnextendedDomain)

      assert message =~ "AshKotlinMultiplatform.Test.Secret"
      assert message =~ "extensions: [AshKotlinMultiplatform.Resource]"
    end

    test "a struct with no declared fields, naming the action" do
      message = compile_error(Test.MappingSource.UntypedDomain)

      assert message =~ "measure_untyped"
      assert message =~ "argument :range"
    end
  end
end
