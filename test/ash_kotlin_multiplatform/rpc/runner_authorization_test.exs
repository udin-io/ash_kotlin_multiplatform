# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerAuthorizationTest do
  @moduledoc """
  Every request runs as the actor and in the tenant the server names, with the
  resource's policies. Each refusal sits beside the same request allowed.
  """
  use ExUnit.Case, async: true

  import AshKotlinMultiplatform.Test.Requests

  @writer %{id: 1, role: :writer}
  @reader %{id: 2, role: :reader}

  setup do
    tenant = "org-#{System.unique_integer([:positive])}"
    id = create!("First", tenant)
    %{tenant: tenant, other: tenant <> "-other", id: id, writer: [actor: @writer, tenant: tenant]}
  end

  defp create_params(title),
    do: %{
      "action" => "create_note",
      "input" => %{"title" => title, "review" => "good"},
      "fields" => ["id"]
    }

  defp create!(title, tenant) do
    assert %{"success" => true, "data" => %{"id" => id}} =
             run(create_params(title), actor: @writer, tenant: tenant)

    id
  end

  defp titles(tenant, extra \\ %{}) do
    params =
      Map.merge(%{"action" => "list_notes", "fields" => ["title"], "sort" => "title"}, extra)

    assert %{"success" => true, "data" => notes} = run(params, actor: @writer, tenant: tenant)
    Enum.map(notes, & &1["title"])
  end

  defp update(id),
    do: %{
      "action" => "update_note",
      "identity" => id,
      "input" => %{"title" => "Changed"},
      "fields" => ["title"]
    }

  defp delete(id), do: %{"action" => "delete_note", "identity" => id, "fields" => ["title"]}

  describe "a policy" do
    test "lets a writer create, update and delete", %{tenant: tenant, id: id, writer: writer} do
      assert %{"success" => true, "data" => %{"title" => "Changed"}} = run(update(id), writer)
      assert titles(tenant) == ["Changed"]

      assert %{"success" => true, "data" => %{"title" => "Changed"}} = run(delete(id), writer)
      assert titles(tenant) == []
    end

    for {who, actor} <- [{"a reader", @reader}, {"nobody", nil}] do
      test "refuses the three to #{who}, says only that, and changes nothing", context do
        opts = [actor: unquote(Macro.escape(actor)), tenant: context.tenant]

        for params <- [create_params("Second"), update(context.id), delete(context.id)] do
          assert error(run(params, opts)) == %{
                   "type" => "forbidden",
                   "message" => "forbidden",
                   "shortMessage" => "Forbidden",
                   "vars" => %{},
                   "fields" => [],
                   "path" => []
                 }
        end

        assert titles(context.tenant) == ["First"]
      end
    end

    test "decides a read and a generic action too", %{tenant: tenant} do
      list = %{"action" => "list_notes", "fields" => ["title"]}
      count = %{"action" => "count_notes"}

      assert %{"success" => true, "data" => [_note]} = run(list, actor: @reader, tenant: tenant)
      assert %{"success" => true, "data" => 1} = run(count, actor: @reader, tenant: tenant)

      for params <- [list, count] do
        assert %{"type" => "forbidden"} = error(run(params, tenant: tenant))
      end
    end
  end

  describe "a field policy" do
    test "sends the value to a writer and null to a reader", %{tenant: tenant} do
      params = %{"action" => "list_notes", "fields" => ["title", "review"]}

      assert %{"data" => [%{"review" => "good"}]} = run(params, actor: @writer, tenant: tenant)

      assert %{"data" => [%{"title" => "First", "review" => nil}]} =
               run(params, actor: @reader, tenant: tenant)
    end

    test "keeps a reader from finding a row by the hidden value", %{tenant: tenant} do
      params = %{
        "action" => "list_notes",
        "fields" => ["title"],
        "filter" => %{"review" => %{"eq" => "good"}}
      }

      assert %{"data" => [_note]} = run(params, actor: @writer, tenant: tenant)
      assert %{"data" => []} = run(params, actor: @reader, tenant: tenant)
    end
  end

  describe "the tenant" do
    test "a row of another tenant is not there to read, update or delete", context do
      foreign = create!("Foreign", context.other)

      get = %{"action" => "get_note", "getBy" => %{"id" => foreign}, "fields" => ["title"]}

      assert %{"success" => true, "data" => %{"title" => "Foreign"}} =
               run(get, actor: @writer, tenant: context.other)

      for params <- [get, update(foreign), delete(foreign)] do
        assert %{"type" => "not_found"} = error(run(params, context.writer))
      end

      assert titles(context.tenant) == ["First"]
      assert titles(context.other) == ["Foreign"]
    end

    test "is required, on a read and on a create", %{tenant: tenant} do
      for params <- [%{"action" => "list_notes", "fields" => ["title"]}, create_params("Second")] do
        assert %{"type" => "tenant_required", "message" => "Tenant required"} =
                 error(run(params, actor: @writer))

        assert %{"success" => true} = run(params, actor: @writer, tenant: tenant)
      end
    end

    # `ash_rpc` lets a request's tenant replace the server's, so the runner drops
    # it, under every key `ash_rpc` would read it from.
    for key <- [quote(do: "tenant"), quote(do: :tenant)] do
      test "a request's own #{Macro.to_string(key)} is ignored", context do
        create!("Foreign", context.other)
        key = unquote(key)

        assert titles(context.tenant, %{key => context.other}) == ["First"]

        params = Map.put(create_params("Mine"), key, context.other)
        assert %{"success" => true} = run(params, context.writer)

        assert titles(context.tenant) == ["First", "Mine"]
        assert titles(context.other) == ["Foreign"]
      end
    end

    test "a request's own tenant does not stand in for a missing one", %{tenant: tenant} do
      params = %{"action" => "list_notes", "fields" => ["title"], "tenant" => tenant}
      assert %{"type" => "tenant_required"} = error(run(params, actor: @writer))
    end

    test "a request's own tenant is ignored by a validation", context do
      foreign = create!("Foreign", context.other)
      params = foreign |> update() |> Map.put("tenant", context.other)

      assert %{"type" => "not_found"} = error(validate(params, context.writer))
      assert %{"success" => true} = validate(params, actor: @writer, tenant: context.other)
    end
  end

  describe "a name the client may not use" do
    # A private name and one that does not exist get the same answer, so the
    # answer does not say which names exist.
    for {place, params} <- [
          {"fields", quote(do: fn name -> %{"fields" => [name]} end)},
          {"a filter",
           quote(do: fn name -> %{"fields" => ["id"], "filter" => %{name => %{"eq" => "x"}}} end)},
          {"a sort", quote(do: fn name -> %{"fields" => ["id"], "sort" => name} end)}
        ] do
      test "is refused in #{place}, private or not there", %{writer: writer} do
        list = &(unquote(params).(&1) |> Map.put("action", "list_notes") |> run(writer))

        assert %{"success" => true} = list.("title")

        [secret, org, unknown] =
          for name <- ["secret", "org", "noSuchName"] do
            error = error(list.(name))

            assert %{"type" => "unknown_field", "vars" => %{"field" => ^name}} = error
            Map.drop(error, ["vars", "fields"])
          end

        assert secret == unknown
        assert org == unknown
      end
    end

    test "is refused in an input, and nothing is created", context do
      for name <- ["secret", "org", "noSuchName"] do
        params = put_in(create_params("Second"), ["input", name], "x")

        assert %{"type" => "unknown_input", "vars" => %{"field" => ^name}} =
                 error(run(params, context.writer))
      end

      assert titles(context.tenant) == ["First"]
    end

    test "is refused as an action", %{writer: writer} do
      for name <- ["read", "destroy", "no_such_action"] do
        assert %{"type" => "action_not_found"} =
                 error(run(%{"action" => name, "fields" => ["id"]}, writer))
      end
    end
  end

  # The client must not read "the action ran" and take the note for deleted.
  test "a destroy that raises before it deletes is an internal error", context do
    params = Map.put(delete(context.id), "action", "delete_note_raising")

    {response, log} = ExUnit.CaptureLog.with_log(fn -> run(params, context.writer) end)

    assert %{"type" => "internal_error", "errorId" => id} = error(response)
    refute Jason.encode!(response) =~ "hunter2"
    assert log =~ id
    assert log =~ "hunter2"
    assert titles(context.tenant) == ["First"]
  end

  test "a write sends its metadata beside the record", %{writer: writer} do
    assert run(create_params("Second") |> Map.put("fields", ["title"]), writer) == %{
             "success" => true,
             "data" => %{"title" => "Second"},
             "metadata" => %{"auditCode" => "A1"}
           }
  end

  test "a validation checks the input against the record it changes, and changes nothing",
       context do
    assert validate(update(context.id), context.writer) == %{"success" => true}

    invalid = put_in(update(context.id), ["input", "title"], nil)

    assert %{"type" => "required", "fields" => ["title"]} =
             error(validate(invalid, context.writer))

    assert titles(context.tenant) == ["First"]
  end
end
