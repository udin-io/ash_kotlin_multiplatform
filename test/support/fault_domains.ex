# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Test.RaisedErrorsDomain do
  @moduledoc """
  A domain that turns `show_raised_errors?` on, for the redaction tests (#28).

  Kept out of `config :ash_kotlin_multiplatform, ash_domains:` so no other test
  and no codegen gate sees it. A test reaches it by serving the manifest below.
  """
  use Ash.Domain, extensions: [AshKotlinMultiplatform.Rpc]

  resources do
    resource AshKotlinMultiplatform.Test.Fault
  end

  kotlin_rpc do
    show_raised_errors? true

    resource AshKotlinMultiplatform.Test.Fault do
      rpc_action :fault_raise, :raise
      rpc_action :fault_return_string, :return_string
    end
  end
end

defmodule AshKotlinMultiplatform.Test.RaisedErrorsManifest do
  @moduledoc false
  use AshKotlinMultiplatform.Manifest,
    otp_app: :ash_kotlin_multiplatform,
    domains: [AshKotlinMultiplatform.Test.RaisedErrorsDomain]
end

defmodule AshKotlinMultiplatform.Test.RaisingErrorHandler do
  @moduledoc false
  def handle_error(_error, _context), do: raise("handler bug near password=hunter2")
end

defmodule AshKotlinMultiplatform.Test.FailingHandlerDomain do
  @moduledoc """
  A domain whose `error_handler` raises, for the fail-closed test (#28). Kept
  out of the app config for the reason `RaisedErrorsDomain` gives.
  """
  use Ash.Domain, extensions: [AshKotlinMultiplatform.Rpc]

  resources do
    resource AshKotlinMultiplatform.Test.Fault
  end

  kotlin_rpc do
    error_handler {AshKotlinMultiplatform.Test.RaisingErrorHandler, :handle_error, []}

    resource AshKotlinMultiplatform.Test.Fault do
      rpc_action :fault_return_string, :return_string
    end
  end
end

defmodule AshKotlinMultiplatform.Test.FailingHandlerManifest do
  @moduledoc false
  use AshKotlinMultiplatform.Manifest,
    otp_app: :ash_kotlin_multiplatform,
    domains: [AshKotlinMultiplatform.Test.FailingHandlerDomain]
end

defmodule AshKotlinMultiplatform.Test.JunkErrorHandler do
  @moduledoc false
  # Returns whatever the caller's context names, so one domain covers each
  # wrong shape a handler can return.
  def handle_error(_error, %{handler_returns: value}), do: value
  def handle_error(_error, %{handler_throws: value}), do: throw(value)
  def handle_error(error, _context), do: error
end

defmodule AshKotlinMultiplatform.Test.JunkHandlerDomain do
  @moduledoc """
  A domain whose `error_handler` returns something other than a map or `nil`,
  for the fail-closed tests (#28). Kept out of the app config for the reason
  `RaisedErrorsDomain` gives.
  """
  use Ash.Domain, extensions: [AshKotlinMultiplatform.Rpc]

  resources do
    resource AshKotlinMultiplatform.Test.Fault
  end

  kotlin_rpc do
    error_handler AshKotlinMultiplatform.Test.JunkErrorHandler

    resource AshKotlinMultiplatform.Test.Fault do
      rpc_action :fault_return_string, :return_string
      rpc_action :create_fault, :create
    end
  end
end

defmodule AshKotlinMultiplatform.Test.JunkHandlerManifest do
  @moduledoc false
  use AshKotlinMultiplatform.Manifest,
    otp_app: :ash_kotlin_multiplatform,
    domains: [AshKotlinMultiplatform.Test.JunkHandlerDomain]
end
