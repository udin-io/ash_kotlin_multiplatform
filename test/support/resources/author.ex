# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Test.Author do
  @moduledoc """
  A resource whose fields are public and whose data is real, for field selection.

  The other test resources keep their attributes private and have no data layer,
  so they cannot answer a nested request at all. Field selection needs a public
  relationship to walk into, a public calculation and a public aggregate to
  prove non-attribute fields are reachable, and stored rows to read back — hence
  the ETS data layer, private so concurrent tests cannot see each other's rows.
  """
  use Ash.Resource,
    domain: AshKotlinMultiplatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshKotlinMultiplatform.Resource]

  ets do
    private? true
  end

  kotlin_multiplatform do
    type_name("Author")

    # The documented motivating case for `field_names`, and the only attribute
    # here that carries an override. `VerifyFieldNames` rejects a `_1` suffix
    # outright, so `address_line_1` cannot be generated without this mapping —
    # which makes it the one attribute that proves the override is honoured on
    # both sides rather than merely accepted by the DSL (#71).
    field_names(address_line_1: :addressLine1)

    # `anonymous?` is not a Kotlin identifier, so `sign_up` compiles only with
    # this mapping (#23). `pen_name` stays unmapped beside it.
    argument_names(sign_up: [anonymous?: :anonymous])
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      public? true
      allow_nil? false
    end

    attribute :email, :string do
      public? true
    end

    attribute :address_line_1, :string do
      public? true
    end

    # Its client name, `sha256Sum`, does not turn back into `sha256_sum` by its
    # letters, so the server has to look it up (#151).
    attribute :sha256_sum, :string do
      public? true
    end
  end

  relationships do
    has_many :books, AshKotlinMultiplatform.Test.Book do
      public? true
    end

    # Deliberately not exposed to the Kotlin client: a nested request must not be
    # able to walk into a resource the DSL never published.
    has_many :secrets, AshKotlinMultiplatform.Test.Secret do
      public? true
    end
  end

  # A named identity, so a destroy addressed by it goes through the core's
  # scalar check on a non-primary key (#29).
  identities do
    identity :unique_email, [:email], pre_check_with: AshKotlinMultiplatform.Test.Domain
  end

  calculations do
    calculate :display_name, :string, expr(name <> " <" <> email <> ">") do
      public? true
    end
  end

  aggregates do
    count :book_count, :books do
      public? true
    end

    # The only route to `PrivateMeta`, which `Book` keeps private. Ash follows
    # an aggregate's embedded type since 3.33.6, so this aggregate is what puts
    # that type in `manifest.types` (#100).
    first :first_private_meta, :books, :private_meta do
      public? true
    end
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true
      accept [:name, :email, :address_line_1, :sha256_sum]
    end

    # An Ash-level `get? true`, which `ConfigBuilder.get_action_context/3` reads
    # off the action itself. The `kotlin_rpc` DSL reaches the same branch through
    # its own `get?` and `get_by` options (#25), and the domain's `fetch_author`
    # covers that path; both need covering because they arrive from different
    # places.
    read :by_id do
      get? true

      argument :id, :uuid do
        allow_nil? false
      end

      filter expr(id == ^arg(:id))
    end

    # Keyset is the half of `AshPage` that offset never exercises: the cursors,
    # and `previousPage`/`nextPage`, which the server sends as `null` on an empty
    # page. Ash picks offset whenever both are allowed and the request carries no
    # cursor, so reaching keyset needs an action that allows nothing else.
    # A renamed argument whose effect shows in the response: `anonymous?: true`
    # replaces the name the client sent (#23).
    create :sign_up do
      accept [:name, :email]

      argument :anonymous?, :boolean do
        allow_nil? false
      end

      argument :pen_name, :string
      argument :contact_line_2, :string

      change fn changeset, _context ->
        changeset =
          Ash.Changeset.force_change_attribute(
            changeset,
            :address_line_1,
            Ash.Changeset.get_argument(changeset, :contact_line_2)
          )

        if Ash.Changeset.get_argument(changeset, :anonymous?) do
          Ash.Changeset.force_change_attribute(changeset, :name, "Anonymous")
        else
          changeset
        end
      end
    end

    read :keyset_paged do
      pagination keyset?: true, offset?: false, required?: true, default_limit: 2
    end
  end
end
