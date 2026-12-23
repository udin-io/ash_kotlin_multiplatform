# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.UntypedMapKeyCasingTest do
  @moduledoc """
  An untyped map's keys are the app's data: they come back as they were sent, in
  both directions (#71, #76). A typed map declares its field names, so those take
  the client's casing.
  """
  use ExUnit.Case, async: true

  import AshKotlinMultiplatform.Test.Requests

  defp create_todo(input) do
    assert %{"success" => true, "data" => data} =
             run_with_default_fields("create_todo", %{
               "input" => Map.put(input, "title", "Casing")
             })

    data
  end

  describe "an untyped :map attribute" do
    test "keeps a snake_case key exactly as it was written" do
      data = create_todo(%{"metadata" => %{"created_by" => "ada", "retry_count" => 3}})

      assert data["metadata"] == %{"created_by" => "ada", "retry_count" => 3}
    end

    test "keeps a camelCase key exactly as it was written" do
      data = create_todo(%{"metadata" => %{"createdBy" => "ada"}})

      assert data["metadata"] == %{"createdBy" => "ada"}
    end

    test "keeps nested keys too" do
      data = create_todo(%{"metadata" => %{"outer_key" => %{"innerKey" => 1}}})

      assert data["metadata"] == %{"outer_key" => %{"innerKey" => 1}}
    end

    # A key that some other library has already made an atom of must not come back
    # as one, or the map mixes both kinds and does not encode the same way twice
    # (#81).
    test "a key matching an atom interned by an unrelated dependency still stays a string" do
      _ = String.to_atom("interned_probe_key")

      data = create_todo(%{"metadata" => %{"interned_probe_key" => "value"}})

      assert data["metadata"] == %{"interned_probe_key" => "value"}
    end

    test "the keys survive JSON encoding" do
      json =
        %{"metadata" => %{"created_by" => "ada"}}
        |> create_todo()
        |> Phoenix.json_library().encode!()

      assert json =~ ~s("created_by":"ada")
      refute json =~ "createdBy"
    end
  end

  describe "a typed map still has its declared field names formatted" do
    test "a declared snake_case field name is camelCased on the way out" do
      data = create_todo(%{"settings" => %{"notifyByEmail" => true}})

      assert data["settings"] == %{"notify" => nil, "notifyByEmail" => true}
      refute Map.has_key?(data["settings"], "notify_by_email")
    end
  end
end
