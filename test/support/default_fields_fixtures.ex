# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

# An embedded resource that holds itself, twice over: directly and through a
# second one. A default field list that followed it would never end.
defmodule AshKotlinMultiplatform.Test.DefaultFields.Twin do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded

  attributes do
    attribute :label, :string, public?: true

    attribute :node, :struct,
      public?: true,
      constraints: [instance_of: AshKotlinMultiplatform.Test.DefaultFields.Node]
  end
end

defmodule AshKotlinMultiplatform.Test.DefaultFields.Node do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded

  attributes do
    attribute :name, :string, public?: true
    attribute :parent, :struct, public?: true, constraints: [instance_of: __MODULE__]
    attribute :twin, AshKotlinMultiplatform.Test.DefaultFields.Twin, public?: true
  end
end

defmodule AshKotlinMultiplatform.Test.DefaultFields.Folder do
  @moduledoc false
  use Ash.Resource,
    domain: AshKotlinMultiplatform.Test.DefaultFields.Domain,
    extensions: [AshKotlinMultiplatform.Resource]

  kotlin_multiplatform do
    type_name("Folder")
  end

  attributes do
    uuid_primary_key :id
    attribute :root, AshKotlinMultiplatform.Test.DefaultFields.Node, public?: true
  end

  actions do
    defaults [:read]
  end
end

defmodule AshKotlinMultiplatform.Test.DefaultFields.Domain do
  @moduledoc false
  use Ash.Domain, extensions: [AshKotlinMultiplatform.Rpc]

  resources do
    resource AshKotlinMultiplatform.Test.DefaultFields.Folder
  end

  kotlin_rpc do
    resource AshKotlinMultiplatform.Test.DefaultFields.Folder do
      rpc_action :list_folders, :read
    end
  end
end

defmodule AshKotlinMultiplatform.Test.DefaultFields.Manifest do
  @moduledoc false
  use AshKotlinMultiplatform.Manifest,
    otp_app: :ash_kotlin_multiplatform,
    domains: [AshKotlinMultiplatform.Test.DefaultFields.Domain]
end
