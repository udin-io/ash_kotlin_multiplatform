# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerUnionDefaultFieldsTest do
  @moduledoc """
  The `fields` a generated config starts with name every member of a union a
  generic action returns, and the answer holds the active one (#96).
  """
  use ExUnit.Case, async: true

  import AshKotlinMultiplatform.Test.Requests

  defp note(member),
    do: run_with_default_fields("book_note", %{"input" => %{"member" => member}})

  test "an embedded resource member sends that resource's attributes" do
    assert note("note") ==
             %{"success" => true, "data" => %{"note" => %{"label" => "Noted"}}}
  end

  test "a typed map member sends its declared fields" do
    assert note("tally") ==
             %{
               "success" => true,
               "data" => %{"tally" => %{"bookCount" => 2, "topTitle" => "Kindred"}}
             }
  end

  test "a scalar member sends the value" do
    assert note("headline") == %{"success" => true, "data" => %{"headline" => "Front page"}}
  end

  test "a list of unions sends every item, each by its own member" do
    assert run_with_default_fields("book_notes") ==
             %{
               "success" => true,
               "data" => [
                 %{"note" => %{"label" => "Noted"}},
                 %{"tally" => %{"bookCount" => 2, "topTitle" => "Kindred"}},
                 %{"headline" => "Front page"}
               ]
             }
  end

  test "naming every member keeps working" do
    for member <- ["note", "tally", "headline"] do
      explicit =
        run(%{
          "action" => "book_note",
          "input" => %{"member" => member},
          "fields" => [
            %{"note" => ["label"]},
            %{"tally" => ["bookCount", "topTitle"]},
            "headline"
          ]
        })

      assert explicit == note(member)
    end
  end

  test "a list of unions with every member named keeps working" do
    explicit =
      run(%{
        "action" => "book_notes",
        "fields" => [
          %{"note" => ["label"]},
          %{"tally" => ["bookCount", "topTitle"]},
          "headline"
        ]
      })

    assert explicit == run_with_default_fields("book_notes")
  end
end
