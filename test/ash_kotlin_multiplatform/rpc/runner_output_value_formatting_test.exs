# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerOutputValueFormattingTest do
  @moduledoc """
  A value is sent as its Ash type says, in a record, a list and a page (#71).

  The assertions read the encoded JSON, because a value the encoder refuses looks
  fine as an Elixir term. `Phoenix.json_library/0` is what the controller uses.
  """
  use ExUnit.Case, async: true

  alias AshKotlinMultiplatform.Rpc.Runner

  defp run(params), do: Runner.run_action(:ash_kotlin_multiplatform, params)

  defp encode(response), do: Phoenix.json_library().encode!(response)

  defp decode(response), do: response |> encode() |> Phoenix.json_library().decode!()

  describe "a vector attribute" do
    test "encodes as a JSON array of numbers, not as its packed binary" do
      response =
        run(%{
          "action" => "create_todo",
          "input" => %{"title" => "Index me", "embedding" => [0.25, -1.5, 3.0]},
          "fields" => ["embedding"]
        })

      assert %{"success" => true, "data" => %{"embedding" => embedding}} = decode(response)
      assert embedding == [0.25, -1.5, 3.0]
    end

    test "the response encodes at all" do
      response =
        run(%{
          "action" => "create_todo",
          "input" => %{"title" => "Index me", "embedding" => [0.25, -1.5, 3.0]},
          "fields" => ["embedding"]
        })

      json = encode(response)

      assert json =~ ~s("embedding":[0.25,-1.5,3.0])
    end

    test "a nil vector stays null rather than becoming an empty object" do
      response =
        run(%{
          "action" => "create_todo",
          "input" => %{"title" => "No vector"},
          "fields" => ["embedding"]
        })

      assert %{"success" => true, "data" => %{"embedding" => nil}} = decode(response)
    end
  end

  describe "multi-record reads keep their field-name formatting" do
    setup do
      for name <- ["Ada Lovelace", "Grace Hopper"] do
        run(%{
          "action" => "create_author",
          "input" => %{"name" => name, "email" => "#{name}@example.com"}
        })
      end

      :ok
    end

    test "every record in a list read is formatted, not just the first" do
      response = run(%{"action" => "list_authors", "fields" => ["id", "name", "bookCount"]})

      assert %{"success" => true, "data" => records} = decode(response)
      assert length(records) >= 2

      for record <- records do
        assert Enum.sort(Map.keys(record)) == ["bookCount", "id", "name"]
      end
    end

    test "every record inside a page read is formatted too" do
      response =
        run(%{
          "action" => "keyset_authors",
          "fields" => ["id", "name"],
          "page" => %{"limit" => 2}
        })

      assert %{"success" => true, "data" => page} = decode(response)
      assert %{"hasMore" => _, "results" => results} = page
      assert length(results) == 2

      for record <- results do
        assert Enum.sort(Map.keys(record)) == ["id", "name"]
      end
    end
  end
end
