# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Test.LiveServer do
  @moduledoc """
  A real Phoenix endpoint with the library's controller, for the live gate.

  The bearer token stands in for a login: `writer:some-org` is a writer of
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

  defmodule Endpoint do
    @moduledoc false
    use Phoenix.Endpoint, otp_app: :ash_kotlin_multiplatform

    plug(Plug.Parsers, parsers: [:json], json_decoder: Phoenix.json_library())
    plug(Router)
  end

  @doc """
  Starts the server on a free loopback port, linked to the caller, and returns
  that port.
  """
  def start_link do
    Application.put_env(:ash_kotlin_multiplatform, Endpoint,
      adapter: Bandit.PhoenixAdapter,
      http: [ip: {127, 0, 0, 1}, port: 0],
      server: true,
      secret_key_base: Base.encode64(:crypto.strong_rand_bytes(48))
    )

    {:ok, _pid} = Endpoint.start_link()
    {:ok, {_ip, port}} = Endpoint.server_info(:http)
    port
  end
end
