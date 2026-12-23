# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerRpcActionOptionsTest do
  @moduledoc """
  The `rpc_action` options that change what a request may carry, through
  `Runner.run_action/3` — the only entry point a client has.

  Without them a single-record read has no way to say which record it wants, and
  returns the whole table (#25).

  `fetch_author` and `find_author` use the plain `:read` action, so what they
  prove is the DSL wiring rather than Ash's own `get? true` — `get_author`
  (action `:by_id`) is the action-level path and is covered elsewhere.
  """
  use ExUnit.Case, async: true

  import AshKotlinMultiplatform.Test.Requests

  defp create_author(name, email) do
    assert %{"success" => true, "data" => author} =
             run(%{
               "action" => "create_author",
               "input" => %{"name" => name, "email" => email},
               "fields" => ["id"]
             })

    author["id"]
  end

  defp unique_email, do: "author-#{System.unique_integer([:positive])}@example.com"

  describe "get_by" do
    test "selects the one record the client named" do
      email = unique_email()
      id = create_author("Ursula Le Guin", email)
      _other = create_author("Octavia Butler", unique_email())

      assert %{"success" => true, "data" => author} =
               run(%{
                 "action" => "fetch_author",
                 "getBy" => %{"id" => id},
                 "fields" => ["id", "name"]
               })

      assert author == %{"id" => id, "name" => "Ursula Le Guin"}
    end

    test "returns one record rather than a list" do
      id = create_author("Ursula Le Guin", unique_email())

      assert %{"success" => true, "data" => data} =
               run(%{"action" => "fetch_author", "getBy" => %{"id" => id}, "fields" => ["id"]})

      refute is_list(data)
    end

    test "names the fields that are missing" do
      assert %{"type" => "missing_required_input", "fields" => ["id"]} =
               error(run(%{"action" => "fetch_author", "fields" => ["id"]}))
    end

    test "refuses a field the action did not configure" do
      id = create_author("Ursula Le Guin", unique_email())

      assert %{"type" => "unexpected_get_by_fields", "fields" => ["email"]} =
               error(
                 run(%{
                   "action" => "fetch_author",
                   "getBy" => %{"id" => id, "email" => "someone@example.com"},
                   "fields" => ["id"]
                 })
               )
    end

    # `Ash.Query.do_filter/2` reads a map operand as an operator expression, so
    # an unchecked getBy value turns an exact lookup into an arbitrary
    # predicate. The core rejects it; this proves the rejection reaches a client.
    test "refuses a non-scalar value" do
      assert %{"type" => "invalid_get_by"} =
               error(
                 run(%{
                   "action" => "fetch_author",
                   "getBy" => %{"id" => %{"gt" => "a"}},
                   "fields" => ["id"]
                 })
               )
    end

    test "refuses getBy on an action that configured none" do
      assert %{"type" => "get_by_not_supported"} =
               error(
                 run(%{
                   "action" => "list_authors",
                   "getBy" => %{"id" => "anything"},
                   "fields" => ["id"]
                 })
               )
    end
  end

  describe "not_found_error?" do
    test "true is an error when nothing matches" do
      assert %{"type" => "not_found"} =
               error(
                 run(%{
                   "action" => "fetch_author",
                   "getBy" => %{"id" => Ash.UUID.generate()},
                   "fields" => ["id"]
                 })
               )
    end

    test "false is a successful null when nothing matches" do
      assert %{"success" => true, "data" => nil} =
               run(%{
                 "action" => "find_author",
                 "getBy" => %{"email" => unique_email()},
                 "fields" => ["id"]
               })
    end

    test "false still returns the record when one matches" do
      email = unique_email()
      create_author("Ursula Le Guin", email)

      assert %{"success" => true, "data" => %{"name" => "Ursula Le Guin"}} =
               run(%{
                 "action" => "find_author",
                 "getBy" => %{"email" => email},
                 "fields" => ["name"]
               })
    end
  end

  describe "enable_filter? and enable_sort?" do
    test "both are accepted by default" do
      assert %{"success" => true} =
               run(%{
                 "action" => "list_books",
                 "fields" => ["title"],
                 "filter" => %{"title" => %{"eq" => "Dune"}},
                 "sort" => "title"
               })
    end

    # Rejected rather than dropped: a stale client that still sends `filter`
    # would otherwise be handed the whole table with no way to know it asked for
    # a subset.
    test "enable_filter? false refuses a filter" do
      assert %{"type" => "filter_not_supported"} =
               error(
                 run(%{
                   "action" => "list_books_unfiltered",
                   "fields" => ["id"],
                   "filter" => %{"title" => %{"eq" => "Dune"}}
                 })
               )
    end

    test "enable_filter? false still accepts a sort" do
      assert %{"success" => true} =
               run(%{"action" => "list_books_unfiltered", "fields" => ["id"], "sort" => "title"})
    end

    test "enable_sort? false refuses a sort" do
      assert %{"type" => "sort_not_supported"} =
               error(
                 run(%{
                   "action" => "list_books_fixed_order",
                   "fields" => ["id"],
                   "sort" => "title"
                 })
               )
    end

    test "enable_sort? false still accepts a filter" do
      assert %{"success" => true} =
               run(%{
                 "action" => "list_books_fixed_order",
                 "fields" => ["id"],
                 "filter" => %{"title" => %{"eq" => "Dune"}}
               })
    end

    # The switch covers a relationship inside `fields` too: a filter there
    # reveals which related rows match, as a top-level one does.
    for {option, value, type} <- [
          {"filter", quote(do: %{"title" => %{"eq" => "Dune"}}), "filter_not_supported"},
          {"sort", "title", "sort_not_supported"}
        ] do
      test "a #{option} on a relationship is refused where the switch is off" do
        fields = [
          "id",
          %{"books" => %{"fields" => ["title"], unquote(option) => unquote(value)}}
        ]

        assert %{"success" => true} = run(%{"action" => "list_authors", "fields" => fields})

        assert %{"type" => unquote(type)} =
                 error(run(%{"action" => "list_authors_plain", "fields" => fields}))
      end
    end
  end

  # #29. `Ash.Query.do_filter/2` reads a map operand as an operator
  # expression, so an unchecked identity value turns "destroy this record" into
  # "destroy the first record matching a predicate". The core refuses a
  # non-scalar value before it builds the filter; these prove the refusal
  # reaches a client and that nothing is destroyed.
  describe "a non-scalar identity value" do
    defp listed?(id) do
      assert %{"success" => true, "data" => authors} =
               run(%{"action" => "list_authors", "fields" => ["id"]})

      Enum.any?(authors, &(&1["id"] == id))
    end

    test "on the primary key is refused and destroys nothing" do
      id = create_author("Ursula Le Guin", unique_email())

      assert %{"type" => "invalid_identity"} =
               error(
                 run(%{
                   "action" => "destroy_author",
                   "identity" => %{"id" => %{"greaterThan" => ""}}
                 })
               )

      assert listed?(id)
    end

    # A bare identity value, not a map, goes straight to the primary key. A list
    # there reaches the scalar check; a map under a key fails the key match
    # first, so it does not.
    test "as a list for the primary key is refused, naming the key, and destroys nothing" do
      id = create_author("Ursula Le Guin", unique_email())

      assert %{"type" => "invalid_identity"} =
               error =
               error(run(%{"action" => "destroy_author", "identity" => [id]}))

      assert text(error) =~ "Non-scalar value provided for: id"
      assert listed?(id)
    end

    test "on a named identity is refused, naming the key, and destroys nothing" do
      id = create_author("Ursula Le Guin", unique_email())

      assert %{"type" => "invalid_identity"} =
               error =
               error(
                 run(%{
                   "action" => "destroy_author_by_email",
                   "identity" => %{"email" => %{"greaterThan" => ""}}
                 })
               )

      assert text(error) =~ "Non-scalar value provided for: email"
      assert listed?(id)
    end
  end
end
