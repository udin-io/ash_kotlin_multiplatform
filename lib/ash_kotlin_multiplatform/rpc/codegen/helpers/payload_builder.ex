# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.Codegen.Helpers.PayloadBuilder do
  @moduledoc """
  Builds RPC request payload structures for Kotlin code generation.

  Each action gets one function that builds its request, and the web function and
  the channel function both call it, so the two cannot send different requests.
  """

  alias AshKotlinMultiplatform.Codegen.ClientNames

  @doc """
  The Kotlin function that builds an action's request from its config:
  `createNotePayload(config)` for `create_note`.
  """
  def payload_function(function_name, config_name, code) do
    """
    internal fun #{payload_function_name(function_name)}(config: #{config_name}): JsonObject = buildJsonObject {
        #{code}
    }
    """
  end

  @doc "The name of the function `payload_function/3` declares."
  def payload_function_name(function_name), do: "#{function_name}Payload"

  @doc """
  Generates the payload construction code for an RPC function.

  Every key is written as the manifest's formatter writes it, because the server
  ignores a key it does not know.

  ## Parameters

    * `rpc_action_name` - The name of the RPC action
    * `context` - The action context from ConfigBuilder
    * `opts` - Options keyword list:
      - `:include_metadata_fields` - Whether to include the metadata fields parameter

  ## Returns

  A string containing Kotlin code for building the request payload.
  """
  def build_payload_code(rpc_action_name, context, opts \\ []) do
    join(
      request_lines(rpc_action_name, context) ++
        [
          "put(\"#{wire(:fields)}\", ashFieldToJsonElement(config.fields))",
          context.supports_filtering && optional_line(:filter, "filter"),
          context.supports_sorting && "config.sort?.let { put(\"#{wire(:sort)}\", it) }",
          context.supports_pagination && optional_line(:page, "page"),
          Keyword.get(opts, :include_metadata_fields, false) &&
            optional_line(:metadata_fields, "metadataFields")
        ]
    )
  end

  @doc """
  Generates the payload for a validation request.
  """
  def build_validation_payload_code(rpc_action_name, context),
    do: rpc_action_name |> request_lines(context) |> join()

  # What says which action to run, on which record, with which input.
  defp request_lines(rpc_action_name, context) do
    [
      "put(\"#{wire(:action)}\", \"#{rpc_action_name}\")",
      context.requires_tenant && "put(\"#{wire(:tenant)}\", config.tenant)",
      context.identities != [] && required_line(:identity, "identity"),
      context.get_by != [] && required_line(:get_by, "getBy"),
      input_line(context.action_input_type)
    ]
  end

  defp input_line(:required), do: required_line(:input, "input")
  defp input_line(:optional), do: optional_line(:input, "input")
  defp input_line(:none), do: false

  defp required_line(name, property),
    do: "put(\"#{wire(name)}\", ashRpcJson.encodeToJsonElement(config.#{property}))"

  defp optional_line(name, property),
    do: "config.#{property}?.let { put(\"#{wire(name)}\", ashRpcJson.encodeToJsonElement(it)) }"

  defp wire(name), do: ClientNames.wire(name)

  defp join(lines), do: lines |> Enum.filter(& &1) |> Enum.join("\n    ")
end
