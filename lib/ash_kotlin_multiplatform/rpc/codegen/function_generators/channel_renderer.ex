# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.Codegen.FunctionGenerators.ChannelRenderer do
  @moduledoc """
  Renders the function that calls an action over a Phoenix channel (#35).

  It has the name, the config and the return type of the web function
  `AshKotlinMultiplatform.Rpc.Codegen.FunctionGenerators.HttpRenderer` renders, and
  takes the channel where that one takes the HTTP client:

      createNote(client, config)   // over the web
      createNote(channel, config)  // over the channel

  Only the generated `AshRpcChannel` knows how a request travels, so an app without
  the channel client gets none of these.
  """

  alias AshKotlinMultiplatform.Rpc.Codegen.FunctionGenerators.FunctionCore
  alias AshKotlinMultiplatform.Rpc.Codegen.Helpers.PayloadBuilder

  @doc """
  Renders an action's channel function. `emitted` is as in
  `HttpRenderer.render_execution_function/5`.
  """
  def render_execution_function(resource, action, rpc_action, rpc_action_name, emitted) do
    shape =
      FunctionCore.build_execution_function_shape(resource, action, rpc_action, rpc_action_name,
        emitted: emitted
      )

    render(shape, "RpcResult<#{FunctionCore.determine_return_type(shape)}>", "rpc", """
    RpcResult(success = false, errors = listOf(it))\
    """)
  end

  @doc "Renders an action's channel validation function."
  def render_validation_function(resource, action, rpc_action, rpc_action_name) do
    resource
    |> FunctionCore.build_validation_function_shape(action, rpc_action, rpc_action_name)
    |> render("ValidationResult", "validate", "ValidationInvalid(errors = listOf(it))")
  end

  # `request` names the type it reads. Left to infer it, Kotlin takes the type of
  # the failure block, and every validation reads as `ValidationInvalid`.
  defp render(shape, return_type, event, failed) do
    """
    suspend fun #{shape.function_name}(
        channel: AshRpcChannel,
        config: #{shape.config_name},
        timeout: Long = 10000L
    ): #{return_type} =
        channel.request<#{return_type}>("#{event}", #{PayloadBuilder.payload_function_name(shape.function_name)}(config), timeout) { #{failed} }
    """
  end
end
