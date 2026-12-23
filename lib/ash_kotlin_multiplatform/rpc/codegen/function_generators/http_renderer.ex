# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.Codegen.FunctionGenerators.HttpRenderer do
  @moduledoc """
  Renders HTTP-specific Kotlin suspend functions (Ktor-based).

  Takes the function "shape" from FunctionCore and renders it as
  a Kotlin suspend function using Ktor HttpClient.
  """

  alias AshKotlinMultiplatform.Rpc.Codegen.FunctionGenerators.FunctionCore
  alias AshKotlinMultiplatform.Rpc.Codegen.Helpers.{ConfigBuilder, PayloadBuilder}

  @doc """
  Renders an HTTP execution function (suspend function with Ktor), with the config
  class and the payload function that `ChannelRenderer` uses too.

  `emitted` is every resource the same generation pass declares a class for.
  A generic action's return type names a class only from this list; see
  `FunctionCore.determine_return_type/1`.
  """
  def render_execution_function(resource, action, rpc_action, rpc_action_name, emitted) do
    shape =
      FunctionCore.build_execution_function_shape(
        resource,
        action,
        rpc_action,
        rpc_action_name,
        emitted: emitted
      )

    endpoint = AshKotlinMultiplatform.run_endpoint()

    # Generate the config type
    config_type =
      ConfigBuilder.generate_config_type(resource, action, rpc_action, rpc_action_name)

    # Generate payload construction code
    payload_code =
      PayloadBuilder.build_payload_code(
        rpc_action_name,
        shape.context,
        include_metadata_fields: shape.has_metadata
      )

    # Ktor resolves `.body()` from the declared return type, so naming the type
    # here is what makes the response decode into it (#22).
    return_type = FunctionCore.determine_return_type(shape)

    """
    #{config_type}
    #{PayloadBuilder.payload_function(shape.function_name, shape.config_name, payload_code)}
    suspend fun #{shape.function_name}(
        client: HttpClient,
        config: #{shape.config_name},
        endpoint: String = "#{endpoint}"
    ): RpcResult<#{return_type}> {
        return client.post(endpoint) {
            contentType(ContentType.Application.Json)
            config.headers.forEach { (key, value) ->
                header(key, value)
            }
            setBody(#{PayloadBuilder.payload_function_name(shape.function_name)}(config))
        }.body()
    }
    """
  end

  @doc """
  Renders an HTTP validation function, with its config class and payload function.
  """
  def render_validation_function(resource, action, rpc_action, rpc_action_name) do
    shape =
      FunctionCore.build_validation_function_shape(
        resource,
        action,
        rpc_action,
        rpc_action_name
      )

    endpoint = AshKotlinMultiplatform.validate_endpoint()

    # Generate validation-specific config
    config_type = generate_validation_config_type(shape)

    # Generate payload construction code
    payload_code = PayloadBuilder.build_validation_payload_code(rpc_action_name, shape.context)

    """
    #{config_type}
    #{PayloadBuilder.payload_function(shape.function_name, shape.config_name, payload_code)}
    suspend fun #{shape.function_name}(
        client: HttpClient,
        config: #{shape.config_name},
        endpoint: String = "#{endpoint}"
    ): ValidationResult {
        return client.post(endpoint) {
            contentType(ContentType.Application.Json)
            config.headers.forEach { (key, value) ->
                header(key, value)
            }
            setBody(#{PayloadBuilder.payload_function_name(shape.function_name)}(config))
        }.body()
    }
    """
  end

  defp generate_validation_config_type(shape) do
    fields = []

    # Add tenant if required
    fields =
      if shape.context.requires_tenant do
        fields ++ ["    val tenant: String"]
      else
        fields
      end

    # An update is validated against the record it changes
    fields =
      if shape.context.identities != [] do
        type = ConfigBuilder.build_identity_type(shape.resource, shape.context.identities)
        fields ++ ["    val identity: #{type}"]
      else
        fields
      end

    # Add input field based on input type
    fields =
      case shape.context.action_input_type do
        :required ->
          fields ++ ["    val input: #{shape.rpc_action_name_pascal}Input"]

        :optional ->
          fields ++ ["    val input: #{shape.rpc_action_name_pascal}Input? = null"]

        :none ->
          fields
      end

    # Add headers field
    fields = fields ++ ["    val headers: Map<String, String> = emptyMap()"]

    """
    data class #{shape.config_name}(
    #{Enum.join(fields, ",\n")}
    )
    """
  end
end
