# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Phoenix.Channel do
  @moduledoc """
  Answers the generated client's requests over a Phoenix channel.

      defmodule MyAppWeb.RpcChannel do
        use MyAppWeb, :channel
        use AshKotlinMultiplatform.Phoenix.Channel, otp_app: :my_app

        @impl true
        def join("rpc:" <> _, _payload, socket), do: {:ok, socket}
      end

  It handles the `"rpc"` and `"validate"` events, as
  `AshKotlinMultiplatform.Phoenix.Controller` handles its two routes. Your own
  `handle_in/3` clauses handle every other event. Delete a clause of yours for
  `"rpc"` or `"validate"`: it no longer runs, and neither does a check inside it.

  ## Who is asking

  The actor and the tenant come from the socket, never from the request. Put them
  there in the socket's `connect/3` or the channel's `join/3`, and check in `join/3`
  that the user belongs to the tenant:

      def join("rpc:" <> org_id, _payload, socket) do
        if org_id in socket.assigns.current_user.org_ids,
          do: {:ok, assign(socket, :tenant, org_id)},
          else: {:error, %{reason: "forbidden"}}
      end

  With nobody on the socket, a request is refused and its action does not run.

  ## Options

  - `:otp_app` (required) - Your OTP application name
  - `:actor_key` - Assign key for the actor (default: `:current_user`)
  - `:tenant_key` - Assign key for the tenant (default: `:tenant`)
  - `:require_auth` - Whether a request needs an actor (default: `true`)

  ## Customization

  Override these functions in your channel:

  - `get_actor/1` - Extract the actor from the socket
  - `get_tenant/1` - Extract the tenant from the socket
  - `get_context/1` - The `:context` passed to the runner, which the error
    handlers receive (default: `%{}`)
  - `handle_unauthorized/1` - What `handle_in/3` returns when there is no actor

  ## The reply

  Always `{:reply, {:ok, response}, socket}`. The response says whether the request
  succeeded. An action that raises, exits or throws, or whose result cannot be
  encoded, answers an error and leaves the channel running.
  """

  alias AshKotlinMultiplatform.Rpc.Runner

  @events ["rpc", "validate"]

  defmacro __using__(opts) do
    otp_app = Keyword.fetch!(opts, :otp_app)
    actor_key = Keyword.get(opts, :actor_key, :current_user)
    tenant_key = Keyword.get(opts, :tenant_key, :tenant)
    require_auth = Keyword.get(opts, :require_auth, true)

    quote do
      @before_compile AshKotlinMultiplatform.Phoenix.Channel

      @ash_kotlin_otp_app unquote(otp_app)
      @ash_kotlin_require_auth unquote(require_auth)

      @doc "The user a request runs as."
      def get_actor(socket), do: socket.assigns[unquote(actor_key)]

      @doc "The tenant a request runs in."
      def get_tenant(socket), do: socket.assigns[unquote(tenant_key)]

      @doc "The context the action and the error handlers receive."
      def get_context(_socket), do: %{}

      @doc "What `handle_in/3` returns for a request with no user."
      def handle_unauthorized(socket) do
        {:reply, {:ok, AshKotlinMultiplatform.Rpc.Runner.unauthorized()}, socket}
      end

      defoverridable get_actor: 1, get_tenant: 1, get_context: 1, handle_unauthorized: 1
    end
  end

  # At the end of the module, in front of the app's own clauses: clauses `use`
  # wrote at the top would sit apart from them, which the compiler warns about.
  @doc false
  defmacro __before_compile__(env) do
    ours =
      quote do
        def handle_in(event, params, socket) when event in unquote(@events) do
          actor = get_actor(socket)

          if @ash_kotlin_require_auth and is_nil(actor) do
            handle_unauthorized(socket)
          else
            response =
              AshKotlinMultiplatform.Phoenix.Channel.answer(event, @ash_kotlin_otp_app, params,
                actor: actor,
                tenant: get_tenant(socket),
                context: get_context(socket)
              )

            {:reply, {:ok, response}, socket}
          end
        end
      end

    if Module.defines?(env.module, {:handle_in, 3}, :def) do
      quote do
        defoverridable handle_in: 3
        unquote(ours)
        def handle_in(event, payload, socket), do: super(event, payload, socket)
      end
    else
      ours
    end
  end

  @doc false
  def answer(event, otp_app, params, opts) do
    response =
      case event do
        "rpc" -> Runner.run_action(otp_app, params, opts)
        "validate" -> Runner.validate_action(otp_app, params, opts)
      end

    encodable(response, params)
  end

  # Phoenix encodes a reply in the channel's process, after `handle_in/3` returns,
  # so a response the encoder refuses would take the channel down with the write
  # already made. Trying it here first costs one more encode of each response.
  defp encodable(response, params) do
    _json = Phoenix.json_library().encode_to_iodata!(response)
    response
  rescue
    exception ->
      failure = Exception.format(:error, exception, __STACKTRACE__)
      Runner.unencodable(response, params, failure)
  end
end
