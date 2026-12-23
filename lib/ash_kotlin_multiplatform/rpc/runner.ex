# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.Runner do
  @moduledoc """
  Answers a request from the generated client, through `ash_rpc`.

  `AshKotlinMultiplatform.Phoenix.Controller` calls it for HTTP, and
  `AshKotlinMultiplatform.Phoenix.Channel` for a channel. An app's own code can
  call it too:

      AshKotlinMultiplatform.Rpc.Runner.run_action(:my_app, params,
        actor: socket.assigns.current_user,
        tenant: socket.assigns.tenant
      )

  ## The caller names the actor and the tenant

  Every action runs as `:actor`, in `:tenant`, with the resource's policies and
  field policies. The request cannot change either. A `tenant` in the request is
  dropped here, because `ash_rpc` would let it replace the server's. An app that
  lets the user pick a tenant reads it in the controller's `get_tenant/1`, after
  checking that the user belongs there.

  ## Request

  A map with string keys, named as `output_field_formatter` writes them:

  - `"action"` - the `rpc_action` name.
  - `"input"` - the action's inputs, under their client names.
  - `"fields"` - what to send back: names, and maps for nested fields
    (`%{"author" => ["id", "name"]}`). A read needs at least one.
  - `"identity"`, `"getBy"` - which record.
  - `"filter"`, `"sort"`, `"page"` - for a read.
  - `"metadataFields"` - which of the exposed metadata to send. A write sends all
    of it when the request names none, a read sends none.

  A name must match exactly, and an unknown one is an error that repeats it. No
  request creates an atom.

  ## Response

  - `%{"success" => true, "data" => data}`, with `"metadata"` beside `data` for a
    write that exposes some.
  - `%{"success" => false, "errors" => [error]}`.
  - A validation answers `%{"success" => true}` with no data.
  """

  require Logger

  alias AshKotlinMultiplatform.Manifest
  alias AshKotlinMultiplatform.Codegen.ClientNames
  alias AshKotlinMultiplatform.Rpc.Profile
  alias AshRpc.{Pipeline, Runtime}

  @doc """
  Runs the action a request names and returns the response.

  `otp_app` selects nothing: `config :ash_kotlin_multiplatform, manifest:` names
  the one manifest that requests are answered from.

  Options:

    * `:actor` - who the action runs as.
    * `:tenant` - the tenant it runs in.
    * `:context` - a map passed to the action as Ash's context, and to the error
      handlers.
  """
  @spec run_action(atom(), term(), keyword()) :: map()
  # The stages of `AshRpc.run_action/4`, one by one. Only that says whether the
  # action had run when something raised, exited or threw.
  def run_action(_otp_app, params, opts \\ []) do
    params = drop_tenant(params)
    runtime = Runtime.new(Profile, [])

    guarded(&internal_error/3, fn ->
      case Pipeline.parse_request(runtime, context(opts), params, []) do
        {:ok, request} ->
          execute(request, params)

        {:error, reason} ->
          scope = Pipeline.parse_error_scope(runtime, params, [])
          Pipeline.error_response(runtime, reason, scope)
      end
    end)
  end

  defp execute(request, params) do
    case Pipeline.execute_ash_action(request) do
      {:ok, result} ->
        unavailable = &result_unavailable(params, Exception.format(&1, &2, &3))
        guarded(unavailable, fn -> shape(result, request, params) end)

      {:error, reason} ->
        Pipeline.error_response(request.runtime, reason, Pipeline.error_scope(request))
    end
  end

  defp shape(result, request, params) do
    case Pipeline.process_result(result, request) do
      {:ok, data} -> Pipeline.format_output(%{success: true, data: data}, request)
      {:error, reason} -> result_unavailable(params, inspect(reason))
    end
  end

  @doc """
  Checks a request without running its action. Takes what `run_action/3` takes.
  """
  @spec validate_action(atom(), term(), keyword()) :: map()
  def validate_action(_otp_app, params, opts \\ []) do
    params = drop_tenant(params)

    guarded(&internal_error/3, fn ->
      AshRpc.validate_action(Profile, context(opts), params)
    end)
  end

  @doc false
  # The answer in place of a `response` the JSON encoder refuses. A success with
  # data means the action ran. An error reply can hold what an app's error handler
  # put there, and says nothing ran.
  @spec unencodable(map(), term(), String.t()) :: map()
  def unencodable(response, params, failure) do
    if response[ClientNames.wire(:success)],
      do: result_unavailable(params, failure),
      else: AshRpc.error_response(Profile, RuntimeError.exception(failure))
  end

  # The answer when an action ran and its result could not be sent. The client
  # must not read it as a failure that changed nothing, or it repeats a write
  # that succeeded.
  defp result_unavailable(params, failure) do
    error_id = Ash.UUID.generate()

    Logger.error("""
    RPC action #{inspect(param(params, :action))} ran, but its result could not be sent; the \
    client got result_unavailable (error id #{error_id}).
    #{failure}
    """)

    AshRpc.failure_response(Profile, [
      %{
        type: "result_unavailable",
        message: "The action ran, but its result could not be sent",
        short_message: "Result unavailable",
        vars: %{},
        fields: [],
        path: [],
        error_id: error_id
      }
    ])
  end

  @doc false
  # The answer to a request with nobody logged in, over HTTP and over a channel.
  @spec unauthorized() :: map()
  def unauthorized do
    AshRpc.failure_response(Profile, [
      %{
        type: "unauthorized",
        message: "Authentication required",
        short_message: "Unauthorized",
        vars: %{},
        fields: [],
        path: []
      }
    ])
  end

  defp guarded(on_failure, fun) do
    fun.()
  catch
    kind, reason -> on_failure.(kind, reason, __STACKTRACE__)
  end

  # An exit (a `GenServer.call/3` that times out) and a throw have no exception of
  # their own, so the client gets the words an unknown exception gets.
  defp internal_error(:error, reason, stacktrace) do
    Logger.error(Exception.format(:error, reason, stacktrace))
    AshRpc.error_response(Profile, Exception.normalize(:error, reason, stacktrace))
  end

  defp internal_error(kind, reason, stacktrace) do
    failure = Exception.format(kind, reason, stacktrace)
    AshRpc.error_response(Profile, RuntimeError.exception(failure))
  end

  defp context(opts) do
    %AshRpc.Context{
      actor: opts[:actor],
      tenant: opts[:tenant],
      context: opts[:context] || %{}
    }
  end

  # By every key `ash_rpc` reads a tenant from: the client name, which is
  # `"Tenant"` under `:pascal_case`, and the atom, which an app's own channel
  # code may send.
  defp drop_tenant(params) when is_map(params) and not is_struct(params),
    do: Map.drop(params, keys(:tenant))

  defp drop_tenant(params), do: params

  defp param(params, name) when is_map(params), do: Enum.find_value(keys(name), &params[&1])
  defp param(_params, _name), do: nil

  defp keys(name) do
    client_names =
      for {client_name, ^name} <- AshRpc.Manifest.vocabulary(Manifest.manifest()).params,
          do: client_name

    [name | client_names]
  end
end
