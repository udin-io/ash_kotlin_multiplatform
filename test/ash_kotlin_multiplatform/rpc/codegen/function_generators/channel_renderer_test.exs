# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.Codegen.FunctionGenerators.ChannelRendererTest do
  @moduledoc """
  Every action the web client can call has a function over the channel (#35), with
  the same config, the same request and the same return type. The live gate calls
  them; this reads the whole generated file, so it covers every action.

  Synchronous, because it changes a setting.
  """
  use ExUnit.Case, async: false

  alias AshKotlinMultiplatform.Rpc.Codegen

  defp generated do
    {:ok, kotlin} = Codegen.generate_kotlin_code(:ash_kotlin_multiplatform)
    kotlin
  end

  # `{name, config class, return type, the function that builds its request}`.
  defp functions(kotlin, first_parameter) do
    ~r/^suspend fun (\w+)\(\s+#{first_parameter},\s+config: (\w+),[^)]*\): (\S+) (?:=|\{)(.*?)^(?=\S)/ms
    |> Regex.scan(kotlin <> "\n}", capture: :all_but_first)
    |> Enum.map(fn [name, config, returns, body] ->
      [payload] = Regex.run(~r/\w+Payload\(config\)/, body)
      {name, config, returns, payload}
    end)
    |> Enum.sort()
  end

  test "each web function, validations included, has its twin over the channel" do
    kotlin = generated()
    web = functions(kotlin, "client: HttpClient")

    names = Enum.map(web, &elem(&1, 0))

    for name <- ~w(listNotes getNote createNote updateNote deleteNote countNotes),
        do: assert(name in names)

    assert "validateCreateNote" in names
    assert functions(kotlin, "channel: AshRpcChannel") == web
  end

  # Kotlin otherwise takes the type of the failure block, and a valid form reads
  # as `ValidationInvalid`.
  test "each channel function reads its reply as the type it returns" do
    calls =
      ~r/^suspend fun \w+\(\s+channel: AshRpcChannel,[^)]*\): (.+) =\n\s+channel\.request<(.+?)>\("/m
      |> Regex.scan(generated(), capture: :all_but_first)

    assert length(calls) == length(functions(generated(), "channel: AshRpcChannel"))
    assert ["ValidationResult", "ValidationResult"] in calls
    for [returns, read_as] <- calls, do: assert(read_as == returns)
  end

  test "each object wrapper takes the channel too" do
    kotlin = generated()

    assert kotlin =~ "suspend fun create(client: HttpClient, config: CreateNoteConfig)"
    assert kotlin =~ "suspend fun create(channel: AshRpcChannel, config: CreateNoteConfig)"
  end

  test "an app without the channel client gets no function that needs it" do
    Application.put_env(:ash_kotlin_multiplatform, :generate_phoenix_channel_client, false)

    on_exit(fn ->
      Application.delete_env(:ash_kotlin_multiplatform, :generate_phoenix_channel_client)
    end)

    kotlin = generated()

    refute kotlin =~ "AshRpcChannel"
    assert kotlin =~ "suspend fun createNote("
  end
end
