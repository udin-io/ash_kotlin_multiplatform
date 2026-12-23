# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Codegen.DefaultFieldsTest do
  @moduledoc """
  The `fields` a generated function sends when the app picks none.
  """
  use ExUnit.Case, async: true

  alias AshKotlinMultiplatform.Codegen.DefaultFields
  alias AshKotlinMultiplatform.Manifest
  alias AshKotlinMultiplatform.Rpc.Runner
  alias AshKotlinMultiplatform.Test

  defp call(params), do: Runner.run_action(:ash_kotlin_multiplatform, params)

  describe "a record" do
    test "asks for its public attributes, by client name and in the order declared" do
      assert DefaultFields.for_action(Test.Event, :read) ==
               ["id", "name", "startsOn", "occurredAt", "recordedAt", "reminderAts"]
    end

    test "a field_names override names the field" do
      assert DefaultFields.for_action(Test.Author, :read) ==
               ["id", "name", "email", "addressLine1", "sha256Sum"]
    end

    test "leaves out private attributes, relationships, calculations and aggregates" do
      names =
        Test.Book
        |> DefaultFields.for_action(:read)
        |> Enum.flat_map(fn
          name when is_binary(name) -> [name]
          nested -> Map.keys(nested)
        end)

      assert "title" in names
      assert Enum.filter(names, &(&1 in ~w(privateMeta author editor editorId cover))) == []
    end

    test "names the fields of each embedded resource, however deep" do
      assert %{"meta" => ["isbn", "format", %{"edition" => ["number"]}]} in DefaultFields.for_action(
               Test.Book,
               :read
             )
    end

    test "names the fields of a typed map, keyword list and tuple" do
      fields = DefaultFields.for_action(Test.Todo, :read)

      assert %{"settings" => ["notify", "notifyByEmail"]} in fields
      assert %{"position" => ["x", "y"]} in fields
    end

    test "names every member of a union, and the fields of a member that has some" do
      assert %{"content" => ["text", %{"note" => ["body"]}, "blob"]} in DefaultFields.for_action(
               Test.Todo,
               :read
             )
    end

    test "names an untyped map bare, because its keys are data" do
      assert "metadata" in DefaultFields.for_action(Test.Todo, :read)
    end

    test "names a type's fields by its interop_field_names" do
      manifest = Test.MappingSource.PricedManifest

      assert ["id", %{"unitPrice" => ["currency", "amount"]}, %{"origin" => ["x", "posY"]}] =
               DefaultFields.for_action(Test.MappingSource.Priced, :read, manifest)
    end

    test "stops at a type it is already inside" do
      assert DefaultFields.for_action(
               Test.DefaultFields.Folder,
               :read,
               Test.DefaultFields.Manifest
             ) ==
               ["id", %{"root" => ["name", %{"twin" => ["label"]}]}]
    end
  end

  describe "a generic action" do
    test "asks for the fields of what it returns, not of the resource it is on" do
      assert DefaultFields.for_action(Test.Book, :summarize) == ["label"]
      assert DefaultFields.for_action(Test.Book, :summarize_all) == ["label"]

      assert DefaultFields.for_action(Test.Book, :sample_author) ==
               ["id", "name", "email", "addressLine1", "sha256Sum"]
    end

    test "asks for the declared fields of a map, struct, tuple or keyword list" do
      for action <- [:tally, :book_stats, :book_stats_all, :book_pair, :book_pairs, :book_options] do
        assert DefaultFields.for_action(Test.Book, action) == ["bookCount", "topTitle"]
      end
    end

    test "asks for every member of a union" do
      assert DefaultFields.for_action(Test.Book, :book_note) ==
               [%{"note" => ["label"]}, %{"tally" => ["bookCount", "topTitle"]}, "headline"]
    end

    test "asks for nothing when there is nothing to pick from" do
      assert DefaultFields.for_action(Test.Book, :raw_stats) == []
      assert DefaultFields.for_action(Test.Fault, :return_string) == []
    end
  end

  describe "the server accepts it" do
    test "for a record with an embedded field, a union and a struct" do
      assert %{"success" => true, "data" => data} =
               call(%{
                 "action" => "create_book",
                 "input" => %{
                   "title" => "Kindred",
                   "secretRef" => %{
                     "id" => "00000000-0000-0000-0000-000000000003",
                     "body" => "hidden"
                   }
                 },
                 "fields" => DefaultFields.for_action(Test.Book, :create)
               })

      assert %{"title" => "Kindred", "secretRef" => %{"body" => "hidden"}} = data
    end

    test "for a record with a typed map, a tuple and a union" do
      assert %{"success" => true, "data" => data} =
               call(%{
                 "action" => "create_todo",
                 "input" => %{"title" => "Ship it", "settings" => %{"notifyByEmail" => true}},
                 "fields" => DefaultFields.for_action(Test.Todo, :create)
               })

      assert data["settings"]["notifyByEmail"]
    end

    test "for every action that answers without input" do
      for name <- ~w(list_authors list_books summarize_all sample_author reveal_secret
                     tally_books raw_book_stats book_stats book_stats_all book_pair book_pairs
                     book_options book_options_all book_note book_notes) do
        entrypoint =
          Manifest.manifest() |> AshRpc.Manifest.entrypoint_lookup() |> Map.fetch!(name)

        fields = DefaultFields.for_action(entrypoint.resource, entrypoint.action)

        assert %{"success" => true} = call(%{"action" => name, "fields" => fields}),
               "#{name} refused #{inspect(fields)}"
      end
    end
  end

  test "to_kotlin/1 writes the list as Kotlin source" do
    assert DefaultFields.to_kotlin(["id", %{"meta" => ["isbn", %{"edition" => ["number"]}]}]) ==
             ~s|listOf("id", mapOf("meta" to listOf("isbn", mapOf("edition" to listOf("number")))))|

    assert DefaultFields.to_kotlin([]) == "emptyList()"
  end
end
