# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Test.LiveServer do
  @moduledoc """
  A real Phoenix endpoint with the library's controller and channel, for the live
  gate and the channel tests.

  The token stands in for a login: `writer:some-org` is a writer of
  `some-org`, `writer` is one in no org, and no token is nobody.
  """

  defmodule Login do
    @moduledoc false
    @behaviour Plug

    @roles %{"writer" => :writer, "reader" => :reader}

    @impl true
    def init(opts), do: opts

    @impl true
    def call(conn, _opts) do
      with ["Bearer " <> token] <- Plug.Conn.get_req_header(conn, "authorization"),
           {:ok, user, org} <- user(token) do
        conn |> Plug.Conn.assign(:current_user, user) |> Plug.Conn.assign(:tenant, org)
      else
        _ -> conn
      end
    end

    def user(token) do
      [role | org] = String.split(token, ":", parts: 2)

      with {:ok, role} <- Map.fetch(@roles, role),
           do: {:ok, %{id: token, role: role}, List.first(org)}
    end
  end

  defmodule RpcController do
    @moduledoc false
    use Phoenix.Controller, formats: [:json]
    use AshKotlinMultiplatform.Phoenix.Controller, otp_app: :ash_kotlin_multiplatform
  end

  defmodule Router do
    @moduledoc false
    use Phoenix.Router

    pipeline :api do
      plug(Login)
    end

    scope "/rpc" do
      pipe_through :api
      post("/run", RpcController, :run)
      post("/validate", RpcController, :validate)
    end
  end

  defmodule RpcChannel do
    @moduledoc false
    use Phoenix.Channel
    use AshKotlinMultiplatform.Phoenix.Channel, otp_app: :ash_kotlin_multiplatform

    @impl true
    def join("rpc:slow", _payload, socket) do
      Process.sleep(500)
      {:ok, socket}
    end

    def join("rpc:" <> _, payload, socket), do: {:ok, payload, socket}

    # An app's own events: raw bytes both ways, and events the server starts.
    @impl true
    def handle_in("reverse", {:binary, bytes}, socket) do
      reversed = bytes |> :binary.bin_to_list() |> Enum.reverse() |> :binary.list_to_bin()
      {:reply, {:ok, {:binary, reversed}}, socket}
    end

    def handle_in("announce", payload, socket) do
      push(socket, "announced", payload)
      push(socket, "announced_bytes", {:binary, <<1, 2, 3>>})
      {:noreply, socket}
    end
  end

  # An app that lets everyone in and leaves the decision to the policies. Its
  # topic names the tenant, so an anonymous request has one too.
  defmodule OpenChannel do
    @moduledoc false
    use Phoenix.Channel

    use AshKotlinMultiplatform.Phoenix.Channel,
      otp_app: :ash_kotlin_multiplatform,
      require_auth: false

    @impl true
    def join("open:" <> org, _payload, socket), do: {:ok, assign(socket, :tenant, org)}
  end

  defmodule UserSocket do
    @moduledoc false
    use Phoenix.Socket

    channel("rpc:*", RpcChannel)
    channel("open:*", OpenChannel)

    @impl true
    def connect(params, socket, _connect_info) do
      case Login.user(params["token"] || "") do
        {:ok, user, org} -> {:ok, assign(socket, current_user: user, tenant: org)}
        :error -> {:ok, socket}
      end
    end

    @impl true
    def id(_socket), do: nil
  end

  defmodule Endpoint do
    @moduledoc false
    use Phoenix.Endpoint, otp_app: :ash_kotlin_multiplatform

    socket("/socket", UserSocket, websocket: true, longpoll: false)

    plug(Plug.Parsers, parsers: [:json], json_decoder: Phoenix.json_library())
    plug(Router)
  end

  @doc """
  Starts the server on a free loopback port, linked to the caller, and returns
  that port.
  """
  def start_link do
    configure(
      adapter: Bandit.PhoenixAdapter,
      http: [ip: {127, 0, 0, 1}, port: 0],
      server: true
    )

    {:ok, _pid} = Supervisor.start_link(children(), strategy: :one_for_one)
    {:ok, {_ip, port}} = Endpoint.server_info(:http)
    port
  end

  @doc "What the channel tests start: the endpoint without a port."
  def children, do: [{Phoenix.PubSub, name: __MODULE__.PubSub}, Endpoint]

  @doc "Writes the endpoint's config."
  def configure(opts \\ []) do
    base = [
      pubsub_server: __MODULE__.PubSub,
      secret_key_base: Base.encode64(:crypto.strong_rand_bytes(48))
    ]

    Application.put_env(:ash_kotlin_multiplatform, Endpoint, base ++ opts)
  end
end
