# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.Codegen.Helpers.PayloadBuilder do
  @moduledoc """
  Builds RPC request payload structures for Kotlin code generation.

  This module generates the payload construction code that will be used
  in the generated Kotlin RPC functions to send requests to the server.
  """

  alias AshKotlinMultiplatform.Codegen.ClientNames

  @doc """
  The Kotlin source of a function that turns one `fields` element into a
  `JsonElement` by an explicit `when` over its runtime type, instead of
  asking kotlinx-serialization to resolve a serializer for `Any` (#62).

  Embedded once per generated action as a local function
  (`build_payload_code/3`), or once at file scope, prefixed `internal`, by
  `PhoenixChannel.generate_rpc_channel/0` — both from this one Elixir source
  so the two copies never drift apart. `visibility` is `""` for a local
  declaration (Kotlin forbids a visibility modifier there) or `"internal "`
  for the file-scope one.
  """
  def field_to_json_element_source(visibility \\ "") do
    """
    #{visibility}fun ashFieldToJsonElement(value: Any?): JsonElement = when (value) {
        null -> JsonNull
        is String -> JsonPrimitive(value)
        is Boolean -> JsonPrimitive(value)
        is Number -> JsonPrimitive(value)
        is Map<*, *> -> JsonObject(
            value.entries.associate { (k, v) ->
                k.toString() to ashFieldToJsonElement(v)
            }
        )
        is List<*> -> JsonArray(value.map { ashFieldToJsonElement(it) })
        else -> throw IllegalArgumentException(
            "Cannot encode field selection element of type " +
                "${value::class.simpleName}"
        )
    }
    """
    |> String.trim()
  end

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
          field_to_json_element_source(),
          """
          putJsonArray("#{wire(:fields)}") {
                          config.fields.forEach { field ->
                              add(ashFieldToJsonElement(field))
                          }
                      }
          """
          |> String.trim(),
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

  defp join(lines), do: lines |> Enum.filter(& &1) |> Enum.join("\n                ")
end
