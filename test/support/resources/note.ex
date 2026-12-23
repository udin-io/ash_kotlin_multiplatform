# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Test.Note do
  @moduledoc """
  A resource with an owner's rules on it: a tenant, policies, a field policy and
  a private attribute.

  Every request test that asks who may do what runs on this one. A writer may
  change notes and read `review`; a reader may only read, and gets `null` for
  `review`. Nobody can read `secret` or `org`.

  The rows are shared, not private to a process, because the live gate serves
  each request from a process of its own. A test picks a tenant of its own.
  """
  use Ash.Resource,
    domain: AshKotlinMultiplatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshKotlinMultiplatform.Resource]

  kotlin_multiplatform do
    type_name("Note")
  end

  multitenancy do
    strategy :attribute
    attribute :org
  end

  attributes do
    uuid_primary_key :id

    attribute :org, :string, allow_nil?: false
    attribute :title, :string, public?: true, allow_nil?: false
    attribute :written_on, :date, public?: true
    attribute :details, :map, public?: true
    attribute :review, :string, public?: true
    attribute :secret, :string, sensitive?: true, default: "hunter2"
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true
      accept [:title, :written_on, :details, :review]

      metadata :audit_code, :string

      change after_action(fn _changeset, note, _context ->
               {:ok, Ash.Resource.put_metadata(note, :audit_code, "A1")}
             end)
    end

    update :update do
      primary? true
      accept [:title, :written_on, :details, :review]
    end

    # Ash does not wrap what this raises, and the note is still there.
    destroy :destroy_raising do
      require_atomic? false
      change fn _changeset, _context -> raise "db password=hunter2" end
    end

    action :count_notes, :integer do
      run fn _input, context ->
        Ash.count(__MODULE__, actor: context.actor, tenant: context.tenant)
      end
    end
  end

  policies do
    policy action_type([:read, :action]) do
      authorize_if actor_present()
    end

    policy action_type([:create, :update, :destroy]) do
      authorize_if actor_attribute_equals(:role, :writer)
    end
  end

  field_policies do
    field_policy :review do
      authorize_if actor_attribute_equals(:role, :writer)
    end

    field_policy :* do
      authorize_if always()
    end
  end
end
