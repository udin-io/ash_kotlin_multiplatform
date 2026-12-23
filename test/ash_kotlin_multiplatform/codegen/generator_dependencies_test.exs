# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Codegen.GeneratorDependenciesTest do
  @moduledoc """
  The code generators do not use `ash_introspection`, which this library is
  retiring.
  """
  use ExUnit.Case, async: true

  @generator_paths ~w(
    lib/ash_kotlin_multiplatform/codegen/**/*.ex
    lib/ash_kotlin_multiplatform/swift/**/*.ex
    lib/ash_kotlin_multiplatform/resource/info.ex
    lib/ash_kotlin_multiplatform/rpc/codegen.ex
    lib/ash_kotlin_multiplatform/rpc/codegen/**/*.ex
    lib/ash_kotlin_multiplatform/rpc/verifiers/*.ex
  )

  test "no generator file names AshIntrospection" do
    files = Enum.flat_map(@generator_paths, &Path.wildcard/1)

    assert length(files) > 20
    assert Enum.filter(files, &(File.read!(&1) =~ "AshIntrospection")) == []
  end
end
