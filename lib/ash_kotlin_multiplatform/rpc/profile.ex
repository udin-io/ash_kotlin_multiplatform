# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Rpc.Profile do
  @moduledoc """
  This library's settings for `ash_rpc`, which answers every request.

  They are the strict ones: an error names what the client sent and nothing else.
  No hint, no suggestion, no policy report, and no exception text unless a
  domain turns `show_raised_errors?` on.

  `error_handler` and `show_raised_errors?` come from the `kotlin_rpc` section of
  the action's domain. An exception that escapes the action has no domain, so no
  handler sees it, and the client gets an error id.
  """

  use AshRpc.Profile

  alias AshKotlinMultiplatform.{Manifest, Rpc.Info}

  @impl true
  def manifest, do: Manifest.manifest()

  @impl true
  def error_handler(nil), do: nil

  def error_handler(domain) do
    case Info.kotlin_rpc_error_handler(domain) do
      {:ok, handler} -> handler
      :error -> nil
    end
  end

  @impl true
  def show_raised_errors?(nil), do: false
  def show_raised_errors?(domain), do: Info.kotlin_rpc_show_raised_errors?(domain)

  @impl true
  def show_error_details?, do: false

  @impl true
  def stale_client_hint, do: nil

  @impl true
  def action_not_found_suggestion, do: nil
end
