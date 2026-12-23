# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerUnionReadSelectionTest do
  @moduledoc """
  A read that selects a union attribute's nested member fields gets those
  fields, not `null`.

  A union member matched by the wrong name comes back `null` from a single record
  and drops out of a list, with no error. The fix is in `ash_rpc`, so this test
  guards its version.
  """
  use ExUnit.Case, async: false

  alias AshKotlinMultiplatform.Rpc.Runner
  alias AshKotlinMultiplatform.Test.Book
  alias AshKotlinMultiplatform.Test.UnionNote

  setup do
    Ash.create!(Book, %{
      title: "Kindred",
      extra: %Ash.Union{type: :note, value: %UnionNote{label: "Read me"}}
    })

    :ok
  end

  test "a read selecting a union member's nested fields returns them" do
    assert %{"success" => true, "data" => data} =
             Runner.run_action(:ash_kotlin_multiplatform, %{
               "action" => "list_books",
               "fields" => ["title", %{"extra" => [%{"note" => ["label"]}]}]
             })

    assert Enum.find(data, &(&1["title"] == "Kindred")) ==
             %{"title" => "Kindred", "extra" => %{"note" => %{"label" => "Read me"}}}
  end
end
