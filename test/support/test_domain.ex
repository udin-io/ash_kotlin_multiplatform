# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Test.Domain do
  @moduledoc false
  use Ash.Domain, extensions: [AshKotlinMultiplatform.Rpc]

  resources do
    resource AshKotlinMultiplatform.Test.Author
    resource AshKotlinMultiplatform.Test.Book
    resource AshKotlinMultiplatform.Test.Event
    resource AshKotlinMultiplatform.Test.Fault
    resource AshKotlinMultiplatform.Test.Note
    resource AshKotlinMultiplatform.Test.Secret
    resource AshKotlinMultiplatform.Test.Todo
    resource AshKotlinMultiplatform.Test.User
    resource AshKotlinMultiplatform.Test.Vault
  end

  kotlin_rpc do
    # Author and Book carry the field-selection coverage: a public relationship,
    # calculation and aggregate, over a data layer that can read back. Secret is
    # published to no rpc_action, so it is reachable only by walking
    # `Author.secrets` — which field selection must refuse.
    resource AshKotlinMultiplatform.Test.Author do
      rpc_action :list_authors, :read
      rpc_action :create_author, :create
      rpc_action :sign_up_author, :sign_up

      # Author is the only resource with a data layer, so it is the only one
      # whose destroy, get and keyset reads can be run for real — which is what
      # the round-trip gate needs in order to decode each typed return shape
      # `FunctionCore.determine_return_type/1` can produce (#22).
      rpc_action :destroy_author, :destroy

      # A destroy addressed by a named identity rather than the primary key, so
      # a non-scalar value reaches the core's scalar check (#29).
      rpc_action :destroy_author_by_email, :destroy do
        identities [:unique_email]
      end

      # Both read-surface switches off, over a resource with a to-many
      # relationship, so a nested `filter` or `sort` has somewhere to go.
      rpc_action :list_authors_plain, :read do
        enable_filter? false
        enable_sort? false
      end

      rpc_action :get_author, :by_id
      rpc_action :keyset_authors, :keyset_paged

      # The DSL's own single-record options, over the plain `:read` action that
      # knows nothing about them — so what is under test is the wiring, not
      # Ash's `get? true`, which `get_author` above already covers.
      rpc_action :fetch_author, :read do
        get_by [:id]
      end

      rpc_action :fetch_author_by_checksum, :read do
        get_by [:sha256_sum]
      end

      # The other half of not-found: a null result rather than an error.
      rpc_action :find_author, :read do
        get_by [:email]
        not_found_error? false
      end
    end

    resource AshKotlinMultiplatform.Test.Book do
      rpc_action :list_books, :read
      rpc_action :create_book, :create

      # A lookup by a field of two words, which its client name spells
      # differently.
      rpc_action :fetch_book_by_author, :read do
        get_by [:author_id]
      end

      # A generic action whose argument and return are embedded resources, both
      # reachable only through the action (#84).
      rpc_action :summarize_book, :summarize

      # A generic action returning a list of embedded resources, and one
      # returning a resource other than Book. Each generated signature names
      # the returned type, not the owner (#87).
      rpc_action :summarize_all, :summarize_all
      rpc_action :sample_author, :sample_author

      # A generic action taking and returning `Secret`, which no block here
      # publishes. The client gets raw JSON (#91, #92).
      rpc_action :reveal_secret, :reveal_secret

      # A generic action returning a typed map and one returning an untyped
      # map, so the no-`fields` default covers both (#88).
      rpc_action :tally_books, :tally
      rpc_action :raw_book_stats, :raw_stats

      # A struct, a tuple and a keyword list with declared fields, each alone
      # and in a list, so the no-`fields` default covers every typed
      # container (#95).
      rpc_action :book_stats, :book_stats
      rpc_action :book_stats_all, :book_stats_all
      rpc_action :book_pair, :book_pair
      rpc_action :book_pairs, :book_pairs
      rpc_action :book_options, :book_options
      rpc_action :book_options_all, :book_options_all

      # A union return, alone and in a list. Which member is active is decided
      # at result time, so the no-`fields` default sends an empty template and
      # lets the member pick its own fields (#96).
      rpc_action :book_note, :book_note
      rpc_action :book_notes, :book_notes

      # Each of the two read-surface switches on its own, so a test can tell
      # which one dropped which parameter.
      rpc_action :list_books_fixed_order, :read do
        enable_sort? false
      end

      rpc_action :list_books_unfiltered, :read do
        enable_filter? false
      end
    end

    resource AshKotlinMultiplatform.Test.Event do
      rpc_action :list_events, :read
      rpc_action :create_event, :create
      rpc_action :register_event, :register

      # Exposes one of the action's two metadata fields, so a test can prove a
      # client cannot widen past what the DSL allows.
      rpc_action :register_event_narrow, :register do
        show_metadata [:registered_at]
      end
    end

    # Each way an action fails, for the error redaction tests (#28).
    resource AshKotlinMultiplatform.Test.Fault do
      rpc_action :create_fault, :create
      rpc_action :create_fault_raising, :create_raising
      rpc_action :create_fault_exiting, :create_exiting
      rpc_action :list_refused_faults, :refused
      rpc_action :fault_return_string, :return_string
      rpc_action :fault_return_term, :return_term
      rpc_action :fault_raise, :raise
      rpc_action :fault_raise_in_validation, :raise_in_validation
      rpc_action :fault_exit, :exit
      rpc_action :fault_throw, :throw
      rpc_action :fault_hidden_value, :hidden_value
      rpc_action :fault_struct_in_vars, :struct_in_vars
      rpc_action :fault_bad_vector, :bad_vector
      rpc_action :fault_unencodable, :unencodable
    end

    # Policies, a tenant and a field policy, for every test of who may do what
    # and for the live gate (#152).
    resource AshKotlinMultiplatform.Test.Note do
      rpc_action :list_notes, :read

      rpc_action :get_note, :read do
        get_by [:id]
      end

      rpc_action :create_note, :create
      rpc_action :update_note, :update
      rpc_action :delete_note, :destroy
      rpc_action :delete_note_raising, :destroy_raising
      rpc_action :count_notes, :count_notes
    end

    resource AshKotlinMultiplatform.Test.Todo do
      rpc_action :list_todos, :read
      rpc_action :get_todo, :read
      rpc_action :create_todo, :create
      rpc_action :update_todo, :update
      rpc_action :destroy_todo, :destroy
    end

    resource AshKotlinMultiplatform.Test.User do
      rpc_action :list_users, :read
      rpc_action :get_user, :read
    end
  end
end
