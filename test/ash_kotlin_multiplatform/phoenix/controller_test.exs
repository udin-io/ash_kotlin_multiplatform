# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Phoenix.ControllerTest do
  @moduledoc """
  What `AshKotlinMultiplatform.Phoenix.Controller` sends over HTTP (#28).
  """
  use ExUnit.Case, async: true

  import AshKotlinMultiplatform.Test.Requests, only: [error: 1]
  import ExUnit.CaptureLog

  alias AshKotlinMultiplatform.Phoenix.Controller

  defmodule ContextController do
    @moduledoc false
    use AshKotlinMultiplatform.Phoenix.Controller,
      otp_app: :ash_kotlin_multiplatform,
      require_auth: false

    def get_context(_conn), do: %{relabel_errors: "Relabelled"}
  end

  # Its error handler answers with a byte that is no text.
  defmodule RawBytesController do
    @moduledoc false
    use AshKotlinMultiplatform.Phoenix.Controller,
      otp_app: :ash_kotlin_multiplatform,
      require_auth: false

    def get_context(_conn), do: %{relabel_errors: <<255>>}
  end

  defmodule AppController do
    @moduledoc false
    use AshKotlinMultiplatform.Phoenix.Controller, otp_app: :ash_kotlin_multiplatform
  end

  # A user logged in to a tenant of the test's own, or nobody.
  defp post(controller, function, params, assigns) do
    conn = Enum.reduce(assigns, Plug.Test.conn(:post, "/", params), &assign/2)
    conn = apply(controller, function, [conn, params])

    {conn.status, Jason.decode!(conn.resp_body)}
  end

  defp assign({key, value}, conn), do: Plug.Conn.assign(conn, key, value)

  defp titles(tenant) do
    params = %{"action" => "list_notes", "fields" => ["title"]}

    {200, %{"success" => true, "data" => notes}} =
      post(AppController, :run, params, current_user: %{role: :writer}, tenant: tenant)

    Enum.map(notes, & &1["title"])
  end

  describe "who may call" do
    setup do
      tenant = "org-#{System.unique_integer([:positive])}"
      create = %{"action" => "create_note", "input" => %{"title" => "T"}, "fields" => ["title"]}

      %{tenant: tenant, create: create, user: [current_user: %{role: :writer}, tenant: tenant]}
    end

    test "nobody: 401 from run, and the action does not run", context do
      assert {401, response} = post(AppController, :run, context.create, tenant: context.tenant)

      assert %{"type" => "unauthorized", "shortMessage" => "Unauthorized"} = error(response)
      assert titles(context.tenant) == []

      assert {200, %{"success" => true}} = post(AppController, :run, context.create, context.user)
      assert titles(context.tenant) == ["T"]
    end

    test "nobody: 401 from validate", context do
      assert {401, response} =
               post(AppController, :validate, context.create, tenant: context.tenant)

      assert %{"type" => "unauthorized"} = error(response)

      assert {200, %{"success" => true}} =
               post(AppController, :validate, context.create, context.user)
    end

    test "require_auth: false leaves the decision to the policy", context do
      assert {200, response} =
               post(ContextController, :run, context.create, tenant: context.tenant)

      assert %{"type" => "forbidden"} = error(response)

      assert {200, %{"success" => true}} =
               post(ContextController, :run, context.create, context.user)
    end

    test "the tenant comes from the connection, never from the request", context do
      params = Map.put(context.create, "tenant", context.tenant <> "-other")

      assert {200, %{"success" => true}} = post(AppController, :run, params, context.user)
      assert titles(context.tenant) == ["T"]
      assert titles(context.tenant <> "-other") == []
    end
  end

  describe "get_context/1" do
    test "hands its map to the error handlers from run/2" do
      params = %{"action" => "fault_return_string"}
      conn = with_log(fn -> ContextController.run(Plug.Test.conn(:post, "/", params), params) end)

      assert %{"errors" => [%{"shortMessage" => "Relabelled"}]} =
               conn |> elem(0) |> Map.fetch!(:resp_body) |> Jason.decode!()
    end

    test "hands its map to the error handlers from validate/2" do
      params = %{"action" => "create_fault", "input" => %{"title" => "ab"}}
      conn = ContextController.validate(Plug.Test.conn(:post, "/", params), params)

      assert %{"errors" => [%{"shortMessage" => "Relabelled"}]} = Jason.decode!(conn.resp_body)
    end
  end

  describe "a result the JSON encoder refuses" do
    test "answers result_unavailable with status 200, not a 500" do
      {conn, log} =
        with_log(fn -> run(%{"action" => "fault_unencodable", "fields" => ["owner"]}) end)

      assert conn.status == 200
      assert %{"success" => false, "errors" => [error]} = Jason.decode!(conn.resp_body)
      assert error["type"] == "result_unavailable"
      assert log =~ error["errorId"]
    end
  end

  test "an error the JSON encoder refuses is an internal error, not an action that ran" do
    params = %{"action" => "create_fault", "input" => %{"title" => "ab"}, "fields" => ["id"]}

    for function <- [:run, :validate] do
      {{200, response}, log} = with_log(fn -> post(RawBytesController, function, params, []) end)

      assert %{"type" => "internal_error", "errorId" => id} = error(response)
      assert log =~ id
    end
  end

  # The write happened, so the client must not read the answer as a failure that
  # changed nothing.
  test "a write that ran and cannot be encoded answers result_unavailable" do
    tenant = "org-#{System.unique_integer([:positive])}"

    params = %{
      "action" => "create_note",
      "input" => %{"title" => "Kept", "details" => %{"owner" => self()}},
      "fields" => ["title", "details"]
    }

    assigns = [current_user: %{role: :writer}, tenant: tenant]
    {{200, response}, log} = with_log(fn -> post(AppController, :run, params, assigns) end)

    assert %{"type" => "result_unavailable", "errorId" => id} = error(response)
    refute Jason.encode!(response) =~ "PID"
    assert log =~ id
    assert log =~ "create_note"
    assert titles(tenant) == ["Kept"]
  end

  defp run(params) do
    Controller.handle_run(
      Plug.Test.conn(:post, "/rpc/run", params),
      params,
      :ash_kotlin_multiplatform,
      fn _conn -> nil end,
      fn _conn -> nil end,
      fn _conn -> %{} end,
      &Controller.default_unauthorized_response/1,
      false
    )
  end
end
