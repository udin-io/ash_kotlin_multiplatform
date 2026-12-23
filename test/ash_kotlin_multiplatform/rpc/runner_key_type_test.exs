# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerKeyTypeTest do
  @moduledoc """
  The answer to a request never depends on which names the VM has already made
  atoms of (#77).

  These cases are synchronous: `String.to_atom/1` here would otherwise change
  what a concurrent module sees.
  """
  use ExUnit.Case, async: false

  import AshKotlinMultiplatform.Test.Requests

  defp message_of(%{"errors" => [error | _]}), do: text(error)
  defp message_of(_response), do: ""

  test "an unknown page key is refused the same way when it is already an atom" do
    _ = String.to_atom("page_key_type_interned")

    for key <- ["page_key_type_interned", "page_key_type_fresh_zz"] do
      params = %{"action" => "list_authors", "page" => %{key => 1}, "fields" => ["id"]}

      assert message_of(run(params)) == "Unknown pagination keys: #{key}"
    end
  end

  describe "a known page key" do
    test "still reaches Ash as the atom the option is named with" do
      assert %{"success" => true} =
               run(%{"action" => "list_authors", "page" => %{"limit" => 2}, "fields" => ["id"]})
    end
  end

  describe "the page options" do
    test "are the five a client may name" do
      for {name, value} <- [
            {"after", "cursor"},
            {"before", "cursor"},
            {"count", true},
            {"limit", 2},
            {"offset", 0}
          ] do
        response =
          run(%{"action" => "list_authors", "page" => %{name => value}, "fields" => ["id"]})

        refute message_of(response) =~ "Unknown pagination keys",
               "#{name} was rejected as an unknown page option"
      end
    end

    # Ash declares it too, for its own use. A client's filter belongs in `filter`,
    # where the action's switch applies.
    test "do not include Ash's own filter" do
      params = %{"action" => "list_authors", "page" => %{"filter" => %{}}, "fields" => ["id"]}

      assert message_of(run(params)) == "Unknown pagination keys: filter"
    end
  end

  describe "an untyped map attribute" do
    test "comes back with every key a string, at every depth" do
      _ = String.to_atom("untyped_key_type_probe")

      assert %{"success" => true, "data" => data} =
               run(%{
                 "action" => "create_todo",
                 "input" => %{
                   "title" => "Key types",
                   "metadata" => %{
                     "untyped_key_type_probe" => 1,
                     "untyped_key_type_fresh_zz" => 2,
                     "nested" => %{"untyped_key_type_probe" => 3}
                   }
                 },
                 "fields" => ["id", "metadata"]
               })

      assert Enum.all?(Map.keys(data["metadata"]), &is_binary/1)
      assert Enum.all?(Map.keys(data["metadata"]["nested"]), &is_binary/1)
    end
  end
end
