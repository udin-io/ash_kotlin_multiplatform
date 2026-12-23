# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerManifestSourceTest do
  @moduledoc """
  Requests are answered from the compiled manifest, not from the live domain.

  A manifest that agrees with the live domain would pass either way, so these
  tests serve one that disagrees: it is scoped to one domain, which names no
  `list_todos` at all.

  Synchronous, because each test repoints that config key and every other test
  reads it. ExUnit runs synchronous modules after the asynchronous ones.
  """
  use ExUnit.Case, async: false

  import AshKotlinMultiplatform.Test.Requests

  alias AshKotlinMultiplatform.Test

  describe "a manifest scoped to one domain" do
    setup do
      serve(Test.ScopedManifest)
    end

    test "an rpc_action it does not name is action_not_found" do
      error = error(run(%{"action" => "list_todos"}))
      assert error["type"] == "action_not_found"
      assert text(error) == "RPC action list_todos not found"
    end

    # The other half of the claim above. Without it the first test passes on a
    # request path that answers `action_not_found` to everything.
    test "an rpc_action it does name runs, though no configured domain declares it" do
      refute Test.ScopedDomain in Ash.Info.domains(:ash_kotlin_multiplatform)

      assert %{"success" => true, "data" => books} =
               run(%{"action" => "scoped_list_books", "fields" => ["id"]})

      assert is_list(books)
    end
  end

  # `Book.editor` is `public? false`. `Book.author` points at the same resource.
  describe "a private relationship" do
    for {what, private, public} <- [
          {"select", quote(do: %{"fields" => [%{"editor" => ["name"]}]}),
           quote(do: %{"fields" => [%{"author" => ["name"]}]})},
          {"filter by",
           quote(
             do: %{"fields" => ["id"], "filter" => %{"editor" => %{"name" => %{"eq" => "x"}}}}
           ),
           quote(
             do: %{"fields" => ["id"], "filter" => %{"author" => %{"name" => %{"eq" => "x"}}}}
           )},
          {"sort by", quote(do: %{"fields" => ["id"], "sort" => "editor.name"}),
           quote(do: %{"fields" => ["id"], "sort" => "title"})}
        ] do
      test "is nothing a request can #{what}, and the public one beside it is" do
        list = &run(Map.put(&1, "action", "list_books"))

        assert %{"type" => "unknown_field"} = error(list.(unquote(private)))
        assert %{"success" => true} = list.(unquote(public))
      end
    end
  end
end
