# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerMetadataFieldsTest do
  @moduledoc """
  The generated client sends `metadataFields`. It can only narrow what the DSL
  exposes: a withheld name and a name that does not exist get the same error, so
  the answer does not say which of the two it was.
  """
  use ExUnit.Case, async: true

  import AshKotlinMultiplatform.Test.Requests

  @registered_at "2026-01-01T00:00:00Z"

  # `register_event` exposes both metadata fields. `register_event_narrow` runs
  # the same action and exposes only `registered_at`.
  defp register(action, params \\ %{}) do
    run(
      Map.merge(
        %{"action" => action, "input" => %{"name" => "Launch"}, "fields" => ["name"]},
        params
      )
    )
  end

  test "a subset request returns that subset, beside the record" do
    assert register("register_event", %{"metadataFields" => ["registeredAt"]}) == %{
             "success" => true,
             "data" => %{"name" => "Launch"},
             "metadata" => %{"registeredAt" => @registered_at}
           }
  end

  test "an absent or null parameter returns everything the DSL exposes" do
    both = %{"registeredAt" => @registered_at, "confirmationCode" => "AKM-1"}

    assert register("register_event")["metadata"] == both
    assert register("register_event", %{"metadataFields" => nil})["metadata"] == both

    assert register("register_event_narrow")["metadata"] == %{"registeredAt" => @registered_at}
  end

  test "an empty list returns no metadata" do
    response = register("register_event", %{"metadataFields" => []})

    assert %{"success" => true} = response
    refute Map.has_key?(response, "metadata")
  end

  test "a withheld name is refused as a name that does not exist is" do
    withheld =
      error(register("register_event_narrow", %{"metadataFields" => ["confirmationCode"]}))

    unknown = error(register("register_event_narrow", %{"metadataFields" => ["noSuchName"]}))

    assert withheld["fields"] == ["confirmationCode"]

    same = &Map.drop(&1, ["fields", "vars"])
    assert same.(withheld) == same.(unknown)
  end

  test "an attribute is not metadata" do
    assert %{"fields" => ["id"]} =
             error(register("register_event", %{"metadataFields" => ["id"]}))
  end

  test "a name that does not exist adds no atom" do
    register("register_event", %{"metadataFields" => ["definitely_not_an_atom_yet_9f3a"]})

    assert_raise ArgumentError, fn ->
      String.to_existing_atom("definitely_not_an_atom_yet_9f3a")
    end
  end
end
