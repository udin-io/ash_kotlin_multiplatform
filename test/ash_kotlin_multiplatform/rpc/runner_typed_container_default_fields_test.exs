# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.RunnerTypedContainerDefaultFieldsTest do
  @moduledoc """
  The `fields` a generated config starts with give every declared field of a
  struct, tuple or keyword list a generic action returns (#95).
  """
  use ExUnit.Case, async: true

  import AshKotlinMultiplatform.Test.Requests

  @all_fields ["bookCount", "topTitle"]

  for {action, expected} <- [
        {"book_stats", %{"bookCount" => 2, "topTitle" => "Kindred"}},
        {"book_stats_all",
         [%{"bookCount" => 1, "topTitle" => "A"}, %{"bookCount" => 2, "topTitle" => "B"}]},
        {"book_pair", %{"bookCount" => 2, "topTitle" => "Kindred"}},
        {"book_pairs",
         [%{"bookCount" => 1, "topTitle" => "A"}, %{"bookCount" => 2, "topTitle" => "B"}]},
        {"book_options", %{"bookCount" => 2, "topTitle" => "Kindred"}},
        {"book_options_all",
         [%{"bookCount" => 1, "topTitle" => "A"}, %{"bookCount" => 2, "topTitle" => "B"}]}
      ] do
    test "#{action} sends every declared field" do
      assert run_with_default_fields(unquote(action)) ==
               %{"success" => true, "data" => unquote(Macro.escape(expected))}
    end

    test "#{action} answers the same when the app names every field" do
      assert run_with_default_fields(unquote(action)) ==
               run(%{"action" => unquote(action), "fields" => @all_fields})
    end
  end
end
