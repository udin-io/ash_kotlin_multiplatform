# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.Codegen.Helpers.PayloadBuilderTest do
  @moduledoc """
  A config's `fields` is a `List<Any>`, and kotlinx-serialization has no serializer
  for `Any`: asking it for one throws at runtime, past a clean compile (#62). The
  Kotlin gate runs the encoder that walks the list instead; this pins that every
  request goes through it.
  """
  use ExUnit.Case, async: true

  alias AshKotlinMultiplatform.Rpc.Codegen.Helpers.{ConfigBuilder, PayloadBuilder}
  alias AshKotlinMultiplatform.Test.Event

  defp payload_for(action_name, rpc_action_name) do
    action = Ash.Resource.Info.action(Event, action_name)
    context = ConfigBuilder.get_action_context(Event, action, %{})
    PayloadBuilder.build_payload_code(rpc_action_name, context)
  end

  test "a request encodes its fields through the shared encoder, never through kotlinx" do
    payload = payload_for(:read, :list_events)

    assert payload =~ ~s|put("fields", ashFieldToJsonElement(config.fields))|
    refute payload =~ "encodeToJsonElement(config.fields)"
  end
end
