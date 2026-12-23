# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerErrorRedactionTest do
  @moduledoc """
  What a Kotlin client receives when an action fails (#28).

  Each test asserts on the JSON the controller would send, so a secret that
  survives anywhere in the payload fails it: in `message`, `vars`, `details`
  or a key nobody thought to check. The leak check comes first, so a test
  that fails names the leak rather than a changed `type`.

  Synchronous, because tests here write `config :ash, :policies` and repoint
  `config :ash_kotlin_multiplatform, :manifest`.
  """
  use ExUnit.Case, async: false

  import AshKotlinMultiplatform.Test.Requests
  import ExUnit.CaptureLog

  alias AshKotlinMultiplatform.Rpc.Runner
  alias AshKotlinMultiplatform.Test

  describe "a read a policy refuses" do
    test "sends forbidden, with no stack frame and no module name" do
      response = run(%{"action" => "list_refused_faults", "fields" => ["id"]})

      json = Jason.encode!(response)
      refute json =~ ".ex:"
      refute json =~ "AshKotlinMultiplatform"

      assert %{"success" => false, "errors" => [error]} = response
      assert error["type"] == "forbidden"
      assert error["message"] == "forbidden"
    end

    test "sends no actor when Ash policy breakdowns are on" do
      previous = Application.get_env(:ash, :policies)
      Application.put_env(:ash, :policies, show_policy_breakdowns?: true)

      on_exit(fn ->
        if previous,
          do: Application.put_env(:ash, :policies, previous),
          else: Application.delete_env(:ash, :policies)
      end)

      actor = %{id: 7, role: :admin, email: "ceo@corp.example"}
      response = run(%{"action" => "list_refused_faults", "fields" => ["id"]}, actor: actor)

      refute Jason.encode!(response) =~ "ceo@corp.example"
      assert %{"success" => false, "errors" => [%{"type" => "forbidden"}]} = response
    end
  end

  describe "an action that returns an error" do
    test "a string becomes internal_error, and the string stays on the server" do
      {response, log} = with_log(fn -> run(%{"action" => "fault_return_string"}) end)

      refute Jason.encode!(response) =~ "10.0.0.5"
      assert %{"success" => false, "errors" => [error]} = response
      assert_internal_error(error, log)
      assert log =~ "10.0.0.5"
    end

    test "a term becomes internal_error, and its contents stay on the server" do
      {response, log} = with_log(fn -> run(%{"action" => "fault_return_term"}) end)

      refute Jason.encode!(response) =~ "sk_live_123"
      assert_internal_error(error(response), log)
      assert log =~ "sk_live_123"
    end
  end

  describe "an action that raises" do
    test "returns a failed result, and the exception stays on the server" do
      {response, log} = with_log(fn -> run(%{"action" => "fault_raise"}) end)

      refute Jason.encode!(response) =~ "hunter2"
      assert %{"success" => false, "errors" => [error]} = response
      assert_internal_error(error, log)
      assert log =~ "hunter2"

      assert log =~ "test/support/resources/fault.ex", "the log lost the stack:\n#{log}"
    end

    for action <- ["fault_exit", "fault_throw"] do
      test "#{action}: an exit or a throw is a failed result too" do
        {response, log} = with_log(fn -> run(%{"action" => unquote(action)}) end)

        refute Jason.encode!(response) =~ "hunter2"
        assert_internal_error(error(response), log)
        assert log =~ "hunter2"
      end
    end

    test "an exit is a failed result from validate_action/3 too" do
      {response, log} =
        with_log(fn ->
          Runner.validate_action(:ash_kotlin_multiplatform, %{
            "action" => "create_fault_exiting",
            "input" => %{"title" => "Fine title"}
          })
        end)

      refute Jason.encode!(response) =~ "hunter2"
      assert_internal_error(error(response), log)
      assert log =~ "hunter2"
    end

    test "returns a failed result from validate_action/3 too" do
      {response, log} =
        with_log(fn ->
          Runner.validate_action(:ash_kotlin_multiplatform, %{
            "action" => "create_fault_raising",
            "input" => %{"title" => "Fine title"}
          })
        end)

      refute Jason.encode!(response) =~ "hunter2"
      assert_internal_error(error(response), log)
      assert log =~ "hunter2"
    end
  end

  describe "a resource's handle_rpc_error/2" do
    test "gets the caller's context from run_action/3" do
      {response, _log} =
        with_log(fn ->
          run(%{"action" => "fault_return_string"}, context: %{relabel_errors: "Relabelled"})
        end)

      assert %{"success" => false, "errors" => [%{"shortMessage" => "Relabelled"}]} = response
    end

    test "gets the caller's context from validate_action/3" do
      response =
        Runner.validate_action(
          :ash_kotlin_multiplatform,
          %{"action" => "create_fault", "input" => %{"title" => "ab"}},
          context: %{relabel_errors: "Relabelled"}
        )

      assert %{"success" => false, "errors" => [%{"shortMessage" => "Relabelled"}]} = response
    end
  end

  # `ash_rpc` words a refused request itself. No code of the app sees it, so a
  # handler cannot drop it and leave the client with no reason.
  describe "an error in the request itself" do
    test "does not pass through the resource's handle_rpc_error/2" do
      params = %{"action" => "fault_return_string", "fields" => ["nope"]}
      opts = [context: %{relabel_errors: "Relabelled"}]

      assert %{"shortMessage" => "Invalid field selection"} = error(run(params, opts))

      assert %{"shortMessage" => "Invalid field selection"} = error(validate(params, opts))
    end

    test "is not dropped by the domain's error_handler" do
      serve(Test.JunkHandlerManifest)
      params = %{"action" => "fault_return_string", "fields" => ["nope"]}

      assert %{"type" => "invalid_field_selection"} =
               error(run(params, context: %{handler_returns: nil}))
    end
  end

  describe "a domain with show_raised_errors? true" do
    setup do
      serve(Test.RaisedErrorsManifest)
    end

    test "sends a returned error's own message" do
      assert error(run(%{"action" => "fault_return_string"}))["message"] =~ "10.0.0.5"
    end

    test "still sends only a number for a raise, which no domain setting covers" do
      {response, log} = with_log(fn -> run(%{"action" => "fault_raise"}) end)

      refute Jason.encode!(response) =~ "hunter2"
      assert_internal_error(error(response), log)
    end
  end

  describe "a domain whose error_handler raises" do
    setup do
      serve(Test.FailingHandlerManifest)
    end

    test "fails closed: internal_error, with an id the log shares" do
      {response, log} = with_log(fn -> run(%{"action" => "fault_return_string"}) end)

      json = Jason.encode!(response)
      refute json =~ "10.0.0.5"
      refute json =~ "hunter2"

      assert %{"success" => false, "errors" => [error]} = response
      assert error["type"] == "internal_error"
      assert error["message"] == "Something went wrong. Unique error id: #{error["errorId"]}"
      assert log =~ error["errorId"]
      assert log =~ "10.0.0.5"
    end
  end

  describe "a domain whose error_handler returns neither a map nor nil" do
    setup do
      serve(Test.JunkHandlerManifest)
    end

    test "the log keeps a known error the handler broke" do
      {response, log} =
        with_log(fn ->
          run(%{"action" => "create_fault", "input" => %{"title" => "ab"}},
            context: %{handler_returns: "junk"}
          )
        end)

      assert %{"success" => false, "errors" => [%{"type" => "internal_error"} = error]} =
               response

      assert log =~ error["errorId"]
      assert log =~ "length must be greater than or equal to"
    end

    test "a handler that drops the error cannot keep it out of the log" do
      {response, log} =
        with_log(fn ->
          run(%{"action" => "fault_return_string"}, context: %{handler_returns: nil})
        end)

      assert %{"success" => false, "errors" => []} = response
      assert log =~ "10.0.0.5"
    end

    for {label, context} <- [
          {"returns a string", quote(do: %{handler_returns: "db password=hunter2"})},
          {"returns a struct",
           quote(do: %{handler_returns: %RuntimeError{message: "db password=hunter2"}})},
          {"throws", quote(do: %{handler_throws: "db password=hunter2"})}
        ] do
      test "fails closed when it #{label}" do
        {response, log} =
          with_log(fn ->
            run(%{"action" => "fault_return_string"}, context: unquote(context))
          end)

        json = Jason.encode!(response)
        refute json =~ "hunter2"
        refute json =~ "10.0.0.5"

        assert %{"success" => false, "errors" => [error]} = response
        assert error["type"] == "internal_error"
        assert error["message"] == "Something went wrong. Unique error id: #{error["errorId"]}"
        assert log =~ error["errorId"]
      end
    end
  end

  describe "an attribute that fails a constraint" do
    test "names the field, with no bread crumbs" do
      response = run(%{"action" => "create_fault", "input" => %{"title" => "ab"}})

      refute Jason.encode!(response) =~ "Bread Crumbs"
      assert %{"success" => false, "errors" => [error]} = response
      assert_title_too_short(error)
    end

    test "names the field the same way from validate_action/3" do
      response =
        Runner.validate_action(:ash_kotlin_multiplatform, %{
          "action" => "create_fault",
          "input" => %{"title" => "ab"}
        })

      refute Jason.encode!(response) =~ "Bread Crumbs"
      assert %{"success" => false, "errors" => [error]} = response
      assert_title_too_short(error)
    end
  end

  describe "a required attribute left out" do
    test "names the field, with no bread crumbs" do
      response = run(%{"action" => "create_fault", "input" => %{}})

      refute Jason.encode!(response) =~ "Bread Crumbs"
      assert %{"success" => false, "errors" => [error]} = response
      assert error["type"] == "required"
      assert text(error) == "attribute title is required"
      assert error["fields"] == ["title"]
    end
  end

  describe "a request naming an input key that does not exist" do
    test "gets unknown_input naming the key, with no module name" do
      response = run(%{"action" => "create_fault", "input" => %{"title" => "Fine", "zzqq" => 1}})

      refute Jason.encode!(response) =~ "AshKotlinMultiplatform"
      assert %{"success" => false, "errors" => [error]} = response
      assert error["type"] == "unknown_input"
      assert text(error) == "Unknown input zzqq"
      assert error["fields"] == ["zzqq"]
    end
  end

  test "a generic action whose validation raises did not run, so it is an internal error" do
    {response, log} = with_log(fn -> run(%{"action" => "fault_raise_in_validation"}) end)

    refute Jason.encode!(response) =~ "hunter2"
    assert_internal_error(error(response), log)
  end

  # Decision 6 on #123: the action ran, so the client must not read the
  # failure as "nothing happened".
  describe "an action that ran but whose result cannot be formatted" do
    test "answers result_unavailable, and the log keeps the detail" do
      {response, log} = with_log(fn -> run_with_default_fields("fault_bad_vector") end)

      refute Jason.encode!(response) =~ "hunter2"
      assert %{"success" => false, "errors" => [error]} = response
      assert error["type"] == "result_unavailable"
      assert error["shortMessage"] == "Result unavailable"
      assert error["message"] == "The action ran, but its result could not be sent"
      assert log =~ error["errorId"]
      assert log =~ "hunter2"
    end
  end

  describe "a generic action returning a forbidden field" do
    test "in an error's vars, never sends the hidden value" do
      {response, _log} = with_log(fn -> run(%{"action" => "fault_struct_in_vars"}) end)

      refute Jason.encode!(response) =~ "s3cret-original"
      assert %{"success" => false, "errors" => [%{"type" => "invalid_attribute"}]} = response
    end

    test "sends null, and never the hidden value" do
      response = run_with_default_fields("fault_hidden_value")

      refute Jason.encode!(response) =~ "s3cret-original"
      assert %{"success" => true, "data" => %{"hidden" => nil}} = response
    end
  end

  # The client gets a number, and the log holds the reason under that number.
  defp assert_internal_error(error, log) do
    assert error["type"] == "internal_error"
    assert error["message"] == "Something went wrong. Unique error id: #{error["errorId"]}"
    assert log =~ error["errorId"]
  end

  defp assert_title_too_short(error) do
    assert error["type"] == "invalid_attribute"
    assert error["shortMessage"] == "Invalid attribute"
    assert text(error) == "length must be greater than or equal to 3"
    assert error["vars"]["min"] == 3
    assert error["fields"] == ["title"]
  end
end
