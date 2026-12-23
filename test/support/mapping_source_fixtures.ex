# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

# Domains for `Rpc.MappingSourceTest`, each read by a manifest the test builds
# through `:domains`. They stay out of `config :ash_kotlin_multiplatform,
# ash_domains:`, because three of them must fail to compile into a manifest.

# ash_money is no dependency of ours. This module takes its name and its
# storage, which is all the generator and ash_rpc read of it.
defmodule AshMoney.Types.Money do
  @moduledoc false
  use Ash.Type

  @impl true
  def storage_type(_constraints), do: :money_with_currency
  @impl true
  def composite?(_constraints), do: true
  @impl true
  def composite_types(_constraints), do: [{:currency, :string, []}, {:amount, :decimal, []}]
  @impl true
  def cast_input(value, _constraints), do: {:ok, value}
  @impl true
  def cast_stored(value, _constraints), do: {:ok, value}
  @impl true
  def dump_to_native(value, _constraints), do: {:ok, value}
end

defmodule AshKotlinMultiplatform.Test.MappingSource.Point do
  @moduledoc false
  use Ash.Type.NewType,
    subtype_of: :map,
    constraints: [fields: [pos_x: [type: :integer], pos_y: [type: :integer]]]

  def interop_field_names, do: [pos_x: :x]
end

defmodule AshKotlinMultiplatform.Test.MappingSource.Priced do
  @moduledoc false
  use Ash.Resource,
    domain: AshKotlinMultiplatform.Test.MappingSource.PricedDomain,
    extensions: [AshKotlinMultiplatform.Resource]

  kotlin_multiplatform do
    type_name("Priced")
  end

  attributes do
    uuid_primary_key :id
    attribute :unit_price, AshMoney.Types.Money, public?: true
    attribute :origin, AshKotlinMultiplatform.Test.MappingSource.Point, public?: true
  end

  actions do
    defaults [:read]
  end
end

defmodule AshKotlinMultiplatform.Test.MappingSource.PricedDomain do
  @moduledoc false
  use Ash.Domain, extensions: [AshKotlinMultiplatform.Rpc]

  resources do
    resource AshKotlinMultiplatform.Test.MappingSource.Priced
  end

  kotlin_rpc do
    resource AshKotlinMultiplatform.Test.MappingSource.Priced do
      rpc_action :list_priced, :read
    end
  end
end

defmodule AshKotlinMultiplatform.Test.MappingSource.PricedManifest do
  @moduledoc false
  use AshKotlinMultiplatform.Manifest,
    otp_app: :ash_kotlin_multiplatform,
    domains: [AshKotlinMultiplatform.Test.MappingSource.PricedDomain]
end

defmodule AshKotlinMultiplatform.Test.MappingSource.Clashing do
  @moduledoc false
  use Ash.Resource,
    domain: AshKotlinMultiplatform.Test.MappingSource.ClashingDomain,
    extensions: [AshKotlinMultiplatform.Resource]

  kotlin_multiplatform do
    type_name("Clashing")
  end

  attributes do
    uuid_primary_key :id
  end

  actions do
    action :rename, :string do
      argument :newTitle, :string
      argument :new_title, :string
      run fn _input, _context -> {:ok, "renamed"} end
    end
  end
end

defmodule AshKotlinMultiplatform.Test.MappingSource.ClashingDomain do
  @moduledoc false
  use Ash.Domain, extensions: [AshKotlinMultiplatform.Rpc]

  resources do
    resource AshKotlinMultiplatform.Test.MappingSource.Clashing
  end

  kotlin_rpc do
    resource AshKotlinMultiplatform.Test.MappingSource.Clashing do
      rpc_action :rename_clashing, :rename
    end
  end
end

defmodule AshKotlinMultiplatform.Test.MappingSource.UnextendedDomain do
  @moduledoc false
  use Ash.Domain, extensions: [AshKotlinMultiplatform.Rpc]

  resources do
    resource AshKotlinMultiplatform.Test.Secret
  end

  kotlin_rpc do
    resource AshKotlinMultiplatform.Test.Secret do
      rpc_action :list_secrets, :read
    end
  end
end

defmodule AshKotlinMultiplatform.Test.MappingSource.Untyped do
  @moduledoc false
  use Ash.Resource,
    domain: AshKotlinMultiplatform.Test.MappingSource.UntypedDomain,
    extensions: [AshKotlinMultiplatform.Resource]

  kotlin_multiplatform do
    type_name("Untyped")
  end

  attributes do
    uuid_primary_key :id
  end

  actions do
    action :measure, :string do
      argument :range, :struct, constraints: [instance_of: Range]
      run fn _input, _context -> {:ok, "measured"} end
    end
  end
end

defmodule AshKotlinMultiplatform.Test.MappingSource.UntypedDomain do
  @moduledoc false
  use Ash.Domain, extensions: [AshKotlinMultiplatform.Rpc]

  resources do
    resource AshKotlinMultiplatform.Test.MappingSource.Untyped
  end

  kotlin_rpc do
    resource AshKotlinMultiplatform.Test.MappingSource.Untyped do
      rpc_action :measure_untyped, :measure
    end
  end
end
