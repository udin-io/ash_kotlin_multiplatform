# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerRequestErrorTest do
  @moduledoc """
  A request refused before any action runs names what the client sent, and
  nothing else: no hint about the server, no suggestion (#28).
  """
  use ExUnit.Case, async: true

  import AshKotlinMultiplatform.Test.Requests

  test "an unknown action names itself" do
    assert %{"success" => false, "errors" => [error]} = run(%{"action" => "no_such_action"})

    assert error["type"] == "action_not_found"
    assert text(error) == "RPC action no_such_action not found"
    assert error["vars"] == %{"actionName" => "no_such_action"}
    assert error["details"] == %{}
  end

  test "a request with no action names the missing parameter" do
    assert %{"success" => false, "errors" => [error]} = run(%{})

    assert error["type"] == "missing_required_parameter"
    assert text(error) == "Required parameter action is missing or empty"
    assert error["shortMessage"] == "Missing required parameter"
  end

  test "a destroy with no identity says how to send one" do
    assert %{"success" => false, "errors" => [error]} = run(%{"action" => "destroy_author"})

    assert error["type"] == "missing_identity"
    assert error["message"] == "Identity is required. Provide the id value directly."
    assert error["path"] == ["identity"]
  end

  test "a destroy with an identity naming no key lists what was sent and what is expected" do
    assert %{"success" => false, "errors" => [error]} =
             run(%{"action" => "destroy_author", "identity" => %{"nope" => "x"}})

    assert error["type"] == "invalid_identity"

    assert text(error) ==
             "Identity fields do not match any configured identity. Provided: [nope], expected: [id]"
  end

  describe "a field selection the resource cannot answer" do
    test "an unknown field names the field and no resource" do
      response = run(%{"action" => "list_authors", "fields" => ["nope"]})

      refute Jason.encode!(response) =~ "AshKotlinMultiplatform"
      assert %{"success" => false, "errors" => [error]} = response
      assert error["type"] == "unknown_field"
      assert text(error) == "Unknown field nope"
      refute Map.has_key?(error["vars"], "resource")
    end

    test "fields sent as a string are refused without echoing an Elixir term" do
      response = run(%{"action" => "list_authors", "fields" => "id"})

      refute Jason.encode!(response) =~ "fields_must_be_a_list"
      assert %{"success" => false, "errors" => [error]} = response
      assert error["type"] == "invalid_fields_type"
      assert error["message"] == "Fields parameter must be an array"
      refute Map.has_key?(error["details"] || %{}, "error")
    end

    test "fields on a primitive return name the type without its module" do
      response = run(%{"action" => "fault_return_string", "fields" => ["length"]})

      refute Jason.encode!(response) =~ "Ash.Type"
      assert %{"success" => false, "errors" => [error]} = response
      assert text(error) == "Cannot select fields from primitive type String"
    end
  end

  describe "a non-map page" do
    test "a string names the parameter instead of crashing" do
      response = run(%{"action" => "list_authors", "page" => "a string", "fields" => ["id"]})

      assert %{"success" => false, "errors" => [error]} = response
      assert error["type"] == "invalid_pagination"
      assert error["message"] == "Invalid pagination parameter format"
      refute Map.has_key?(error, "errorId")
      refute Jason.encode!(response) =~ ".ex:"
    end

    test "a list names the parameter instead of crashing" do
      response = run(%{"action" => "list_authors", "page" => [1, 2, 3], "fields" => ["id"]})

      assert %{"success" => false, "errors" => [error]} = response
      assert error["type"] == "invalid_pagination"
      assert error["message"] == "Invalid pagination parameter format"
      refute Map.has_key?(error, "errorId")
      refute Jason.encode!(response) =~ ".ex:"
    end

    test "a valid page map still paginates" do
      assert %{"success" => true} =
               run(%{"action" => "list_authors", "page" => %{"limit" => 1}, "fields" => ["id"]})
    end

    test "logs nothing: a client mistake is stated once, not a server secret" do
      log =
        ExUnit.CaptureLog.capture_log(fn ->
          run(%{"action" => "list_authors", "page" => "a string", "fields" => ["id"]})
        end)

      assert log == ""
    end
  end

  describe "a non-map input" do
    test "a string names the parameter instead of crashing, via run_action" do
      response = run(%{"action" => "create_author", "input" => "a string"})

      assert %{"success" => false, "errors" => [error]} = response
      assert error["type"] == "invalid_input_format"
      assert error["message"] == "Input parameter must be a map"
      refute Map.has_key?(error, "errorId")
      refute Jason.encode!(response) =~ ".ex:"
    end

    test "a string names the parameter instead of crashing, via validate_action" do
      response =
        validate(%{"action" => "create_author", "input" => "a string"})

      assert %{"success" => false, "errors" => [error]} = response
      assert error["type"] == "invalid_input_format"
      assert error["message"] == "Input parameter must be a map"
      refute Map.has_key?(error, "errorId")
    end

    test "no input key at all still resolves to an empty map and runs the action" do
      assert %{"success" => false, "errors" => [error]} = run(%{"action" => "create_author"})

      assert error["type"] == "required"
      assert error["fields"] == ["name"]
    end

    test "logs nothing: a client mistake is stated once, not a server secret" do
      log =
        ExUnit.CaptureLog.capture_log(fn ->
          run(%{"action" => "create_author", "input" => "a string"})
        end)

      assert log == ""
    end
  end

  # A body is JSON of any shape. None of it may raise, and none may look like an
  # action that ran.
  test "a request of the wrong shape is refused, whatever the shape" do
    junk = [nil, true, 7, "text", [], [1], %{}, %{"a" => %{"b" => [nil]}}]
    keys = ~w(action input fields identity getBy filter sort page metadataFields)
    actions = ~w(list_authors create_author destroy_author fetch_author fault_return_string)

    requests =
      junk ++
        for action <- actions,
            key <- keys,
            value <- junk,
            do: Map.merge(%{"action" => action, "fields" => ["id"]}, %{key => value})

    ExUnit.CaptureLog.capture_log(fn ->
      for request <- requests, call <- [&run/1, &validate/1] do
        case call.(request) do
          %{"success" => true} ->
            :ok

          %{"success" => false, "errors" => [_ | _] = errors} ->
            types = Enum.map(errors, & &1["type"])
            refute "result_unavailable" in types, inspect(request)
        end
      end
    end)
  end
end
