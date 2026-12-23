# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Phoenix.ChannelTest do
  @moduledoc """
  The channel an app gets from `use AshKotlinMultiplatform.Phoenix.Channel`: who
  may call it, what comes back, and that no request takes it down.

  Synchronous, because it writes the endpoint's config.
  """
  use ExUnit.Case, async: false

  import AshKotlinMultiplatform.Test.Requests, only: [error: 1]
  import ExUnit.CaptureLog
  import Phoenix.ChannelTest

  alias AshKotlinMultiplatform.Test.LiveServer

  @endpoint LiveServer.Endpoint

  setup do
    LiveServer.configure()
    start_supervised!(%{id: :live, type: :supervisor, start: {__MODULE__, :start, []}})

    tenant = "org-#{System.unique_integer([:positive])}"
    %{tenant: tenant, writer: join_as("rpc:lobby", "writer:#{tenant}")}
  end

  def start, do: Supervisor.start_link(LiveServer.children(), strategy: :one_for_one)

  defp join_as(topic, token) do
    {:ok, socket} = connect(LiveServer.UserSocket, %{"token" => token})
    {:ok, _reply, socket} = subscribe_and_join(socket, topic, %{})
    socket
  end

  defp call(socket, event \\ "rpc", params) do
    ref = push(socket, event, params)
    assert_reply(ref, :ok, response, 2_000)
    response
  end

  defp create(title),
    do: %{"action" => "create_note", "input" => %{"title" => title}, "fields" => ["title"]}

  defp titles(socket) do
    params = %{"action" => "list_notes", "fields" => ["title"], "sort" => "title"}
    assert %{"success" => true, "data" => notes} = call(socket, params)
    Enum.map(notes, & &1["title"])
  end

  describe "who may call" do
    test "nobody: unauthorized from both events, and the action does not run", context do
      nobody = join_as("rpc:lobby", "")

      for event <- ["rpc", "validate"] do
        assert %{"type" => "unauthorized"} = error(call(nobody, event, create("No")))
      end

      assert titles(context.writer) == []
      assert %{"success" => true} = call(context.writer, "validate", create("Yes"))
      assert %{"success" => true} = call(context.writer, create("Yes"))
      assert titles(context.writer) == ["Yes"]
    end

    test "require_auth: false leaves the decision to the policy", %{tenant: tenant} do
      topic = "open:" <> tenant

      assert %{"type" => "forbidden"} = error(call(join_as(topic, ""), create("No")))
      assert %{"success" => true} = call(join_as(topic, "writer"), create("Yes"))
    end

    test "the tenant comes from the socket, never from the request", context do
      other = join_as("rpc:lobby", "writer:#{context.tenant}-other")
      call(other, create("Foreign"))

      params = Map.put(create("Mine"), "tenant", context.tenant <> "-other")
      assert %{"success" => true} = call(context.writer, params)

      assert titles(context.writer) == ["Mine"]
      assert titles(other) == ["Foreign"]
    end
  end

  test "a refusal is a typed error", context do
    reader = join_as("rpc:lobby", "reader:#{context.tenant}")
    nowhere = join_as("rpc:lobby", "writer")

    assert %{"type" => "forbidden"} = error(call(reader, create("No")))
    assert %{"type" => "tenant_required"} = error(call(nowhere, create("No")))

    list = &%{"action" => "list_notes", "fields" => [&1]}
    assert %{"success" => true} = call(context.writer, list.("title"))
    assert %{"type" => "unknown_field"} = error(call(context.writer, list.("nope")))
    assert %{"type" => "unknown_field"} = error(call(context.writer, list.("secret")))

    assert %{"type" => "invalid_request_format"} =
             error(call(context.writer, {:binary, <<1, 2>>}))
  end

  describe "the channel keeps running" do
    test "after a result that cannot be encoded, which answers result_unavailable", context do
      params = %{
        "action" => "create_note",
        "input" => %{"title" => "Kept", "details" => %{"owner" => self()}},
        "fields" => ["title", "details"]
      }

      {response, log} = with_log(fn -> call(context.writer, params) end)

      assert %{"type" => "result_unavailable", "errorId" => id} = error(response)
      assert log =~ id
      assert titles(context.writer) == ["Kept"]
    end

    for action <- ["fault_raise", "fault_exit", "fault_throw"] do
      test "after #{action}, which answers internal_error", %{writer: writer} do
        {response, log} = with_log(fn -> call(writer, %{"action" => unquote(action)}) end)

        assert %{"type" => "internal_error", "errorId" => id} = error(response)
        refute Jason.encode!(response) =~ "hunter2"
        assert log =~ id
        assert titles(writer) == []
      end
    end
  end

  test "an error that cannot be encoded is an internal error, from both events" do
    defmodule RawBytes do
      use Phoenix.Channel

      use AshKotlinMultiplatform.Phoenix.Channel,
        otp_app: :ash_kotlin_multiplatform,
        actor_key: :me,
        tenant_key: :org

      @impl true
      def join(_topic, _payload, socket), do: {:ok, socket}

      def get_context(_socket), do: %{relabel_errors: <<255>>}
    end

    socket = %Phoenix.Socket{assigns: %{me: %{role: :writer}, org: "raw-bytes"}}
    refused = %{"action" => "create_fault", "input" => %{"title" => "ab"}, "fields" => ["id"]}

    for event <- ["rpc", "validate"] do
      {{:reply, {:ok, response}, ^socket}, log} =
        with_log(fn -> RawBytes.handle_in(event, refused, socket) end)

      assert %{"type" => "internal_error", "errorId" => id} = error(response)
      assert log =~ id
    end

    # The same module's user and tenant come from the keys it named.
    assert {:reply, {:ok, %{"success" => true}}, ^socket} =
             RawBytes.handle_in("rpc", create("Yes"), socket)
  end

  test "an app's own events still reach its own clauses", %{writer: writer} do
    ref = push(writer, "reverse", {:binary, <<1, 2, 3>>})
    assert_reply(ref, :ok, {:binary, <<3, 2, 1>>})

    push(writer, "announce", %{"n" => 1})
    assert_push("announced", %{"n" => 1})
    assert_push("announced_bytes", {:binary, <<1, 2, 3>>})
  end

  test "an app can override who is asking and what a refusal says" do
    defmodule Custom do
      use Phoenix.Channel
      use AshKotlinMultiplatform.Phoenix.Channel, otp_app: :ash_kotlin_multiplatform

      @impl true
      def join(_topic, _payload, socket), do: {:ok, socket}

      def get_actor(socket), do: socket.assigns[:me]
      def get_tenant(socket), do: socket.assigns[:org]
      def handle_unauthorized(socket), do: {:reply, {:error, %{reason: "log in"}}, socket}
    end

    socket = %Phoenix.Socket{assigns: %{org: "custom", me: %{role: :writer}}}

    assert {:reply, {:ok, %{"success" => true}}, ^socket} =
             Custom.handle_in("rpc", create("Yes"), socket)

    nobody = %Phoenix.Socket{assigns: %{org: "custom", current_user: %{role: :writer}}}

    assert {:reply, {:error, %{reason: "log in"}}, ^nobody} =
             Custom.handle_in("rpc", create("No"), nobody)
  end
end
