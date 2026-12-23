# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Test.VaultSeal do
  @moduledoc """
  Embedded in `Vault`, which no `kotlin_rpc` block publishes and only the
  private `Event.vault` relationship reaches. No request can return it, so the
  generated file must not declare it.
  """
  use Ash.Resource, data_layer: :embedded

  attributes do
    attribute :label, :string, public?: true
  end
end
