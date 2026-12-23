# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerFormatterTest do
  @moduledoc """
  An app that sets `output_field_formatter` gets one casing for every key it
  sends and reads, and the generated client uses the same one.
  """
  use ExUnit.Case, async: false

  import AshKotlinMultiplatform.Test.Requests

  alias AshKotlinMultiplatform.Rpc.Codegen

  @writer %{id: 1, role: :writer}

  defp kotlin do
    {:ok, kotlin} = Codegen.generate_kotlin_code(:ash_kotlin_multiplatform)
    kotlin
  end

  for {formatter, key} <- [camel_case: "getBy", snake_case: "get_by", pascal_case: "GetBy"] do
    test "a single-record read is sent under a key the server reads, in #{formatter}" do
      serve_with_formatter(unquote(formatter))
      name = &AshRpc.FieldFormatter.format_field_name(&1, unquote(formatter))

      create = %{
        name.("action") => "create_author",
        name.("input") => %{name.("name") => "Ada"},
        name.("fields") => [name.("id")]
      }

      assert %{} = created = run(create)
      id = created[name.("data")][name.("id")]

      get = %{
        name.("action") => "fetch_author",
        unquote(key) => %{name.("id") => id},
        name.("fields") => [name.("name")]
      }

      assert run(get) == %{
               name.("success") => true,
               name.("data") => %{name.("name") => "Ada"}
             }

      assert kotlin() =~ ~s|put("#{unquote(key)}", ashRpcJson.encodeToJsonElement(config.getBy))|
    end
  end

  test "a request's own Tenant is ignored under :pascal_case" do
    serve_with_formatter(:pascal_case)
    tenant = "org-#{System.unique_integer([:positive])}"

    for {title, org} <- [{"Mine", tenant}, {"Foreign", tenant <> "-other"}] do
      params = %{
        "Action" => "create_note",
        "Input" => %{"Title" => title},
        "Fields" => ["Id"],
        "Tenant" => "somewhere-else"
      }

      assert %{"Success" => true} = run(params, actor: @writer, tenant: org)
    end

    list = %{"Action" => "list_notes", "Fields" => ["Title"], "Tenant" => tenant <> "-other"}

    assert %{"Data" => [%{"Title" => "Mine"}]} = run(list, actor: @writer, tenant: tenant)
  end

  test "the generated client reads the envelope, a page and a filter in the app's casing" do
    serve_with_formatter(:pascal_case)
    kotlin = kotlin()

    assert kotlin =~ ~r/@SerialName\("Success"\)\s+val success: Boolean/
    assert kotlin =~ ~r/@SerialName\("Data"\)\s+val data: T\?/
    assert kotlin =~ ~s(json["HasMore"])
    assert kotlin =~ ~s(element.jsonObject["Success"])
  end
end
