# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule Mix.Tasks.AshKotlinMultiplatform.LiveRoundtrip do
  @moduledoc """
  Runs the generated Kotlin client against a real server.

  The round-trip gate decodes saved responses, so nothing there checks what the
  client sends. This task serves `AshKotlinMultiplatform.Test.LiveServer` on
  loopback and runs `test/fixtures/kotlin_compile/live/Live.kt`, which calls the
  generated functions over HTTP: every kind of action, and each way a request is
  refused. The server and its port go away when the task ends.

  Needs `gradle` and a JDK 21 on the path.

  ## Usage

      MIX_ENV=test mix ash_kotlin_multiplatform.live_roundtrip
  """

  @shortdoc "Runs the generated Kotlin client against a real server"

  use Mix.Task

  @fixture "test/fixtures/kotlin_compile"

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("app.start")
    Mix.Task.run("ash_kotlin_multiplatform.gen_kotlin_fixture")

    port = AshKotlinMultiplatform.Test.LiveServer.start_link()

    {_output, status} =
      System.cmd("gradle", ["live", "--console=plain", "-PashRpcUrl=http://127.0.0.1:#{port}"],
        cd: @fixture,
        into: IO.stream(),
        stderr_to_stdout: true
      )

    if status != 0, do: Mix.raise("The live gate failed (gradle exited with #{status})")
  end
end
