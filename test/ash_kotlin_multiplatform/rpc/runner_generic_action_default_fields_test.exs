# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerGenericActionDefaultFieldsTest do
  @moduledoc """
  The `fields` a generated config starts with are the public attributes of what
  the action returns, not of the resource that owns the action (#88).
  """
  use ExUnit.Case, async: true

  import AshKotlinMultiplatform.Test.Requests

  test "an embedded resource return sends that resource's attributes" do
    assert %{"success" => true, "data" => data} =
             run_with_default_fields("summarize_book", %{
               "input" => %{"opts" => %{"label" => "Short"}}
             })

    assert data == %{"label" => "Short"}
  end

  test "a list of an embedded resource sends a list of its attributes" do
    assert %{"success" => true, "data" => data} = run_with_default_fields("summarize_all")

    assert data == [%{"label" => "One"}, %{"label" => "Two"}]
  end

  test "a :struct instance_of return sends that resource's attributes" do
    assert %{"success" => true, "data" => data} = run_with_default_fields("sample_author")

    assert data == %{
             "id" => "00000000-0000-0000-0000-000000000001",
             "name" => "Sample",
             "email" => "sample@example.com",
             "addressLine1" => nil,
             "sha256Sum" => nil
           }
  end

  # #92. `Secret` is in no `kotlin_rpc` block. The action's author chose to
  # return it, so the server sends it and the client reads it as JsonElement.
  # Nested selection still refuses to walk a relationship into it.
  test "an unpublished resource return sends that resource's attributes" do
    assert %{"success" => true, "data" => data} = run_with_default_fields("reveal_secret")

    assert data == %{
             "id" => "00000000-0000-0000-0000-000000000002",
             "body" => "hidden",
             "note" => nil,
             "authorId" => nil
           }
  end

  test "an unpublished resource return honours fields" do
    assert %{"success" => true, "data" => data} =
             run(%{"action" => "reveal_secret", "fields" => ["body"]})

    assert data == %{"body" => "hidden"}
  end

  test "a map with declared fields sends those fields" do
    assert %{"success" => true, "data" => data} = run_with_default_fields("tally_books")

    assert data == %{"bookCount" => 2, "topTitle" => "Kindred"}
  end

  test "a map with no declared fields is sent as it is" do
    assert %{"success" => true, "data" => data} = run_with_default_fields("raw_book_stats")

    assert data == %{"shelf_count" => 3}
  end

  test "a read still sends its own resource's attributes" do
    assert %{"success" => true, "data" => %{"id" => author_id}} =
             run(%{
               "action" => "create_author",
               "input" => %{"name" => "Default Read", "email" => "read@example.com"},
               "fields" => ["id"]
             })

    assert %{"success" => true, "data" => authors} = run_with_default_fields("list_authors")
    author = Enum.find(authors, &(&1["id"] == author_id))

    assert author == %{
             "id" => author_id,
             "name" => "Default Read",
             "email" => "read@example.com",
             "addressLine1" => nil,
             "sha256Sum" => nil
           }
  end
end
