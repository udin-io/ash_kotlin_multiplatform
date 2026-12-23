# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Test.Fault.RefuseByPolicy do
  @moduledoc false
  # Adds the error a refusing policy produces, with an actor in it, so a test can
  # look for that actor in the answer. `Test.Note` has real policies.
  use Ash.Resource.Preparation

  @impl true
  def prepare(query, _opts, context) do
    Ash.Query.add_error(
      query,
      Ash.Error.Forbidden.Policy.exception(
        actor: context.actor,
        resource: query.resource,
        action: query.action,
        policies: []
      )
    )
  end
end

defmodule AshKotlinMultiplatform.Test.Fault do
  @moduledoc """
  Actions that fail each way an action can fail, for the error redaction tests.

  Every failure carries text a client must never see: a database host, an API
  key, a password, a forbidden field's value. The tests assert that text is
  absent from the encoded response.
  """
  use Ash.Resource,
    domain: AshKotlinMultiplatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshKotlinMultiplatform.Resource]

  ets do
    private? true
  end

  kotlin_multiplatform do
    type_name("Fault")
  end

  # The resource-level hook `ash_rpc` calls on every error
  # from this resource. It relabels only when the caller's context asks, so
  # every other test here sees `ash_rpc`'s own wording.
  def handle_rpc_error(error, %{relabel_errors: label}), do: %{error | short_message: label}
  def handle_rpc_error(error, _context), do: error

  attributes do
    uuid_primary_key :id

    attribute :title, :string do
      allow_nil? false
      public? true
      constraints min_length: 3
    end
  end

  actions do
    defaults [:read]

    create :create do
      accept [:title]
    end

    # Raises while the changeset is built, so `validate_action/3` meets it too.
    create :create_raising do
      accept [:title]
      change fn _changeset, _context -> raise "db password=hunter2" end
    end

    create :create_exiting do
      accept [:title]
      change fn _changeset, _context -> exit({:timeout, "db password=hunter2"}) end
    end

    # Ash does not wrap what this raises, and the action has not run.
    action :raise_in_validation, :string do
      validate fn _input, _context -> raise "db password=hunter2" end
      run fn _input, _context -> {:ok, "ran"} end
    end

    read :refused do
      prepare AshKotlinMultiplatform.Test.Fault.RefuseByPolicy
    end

    action :return_string, :string do
      run fn _input, _context ->
        {:error, "Postgrex connection refused host=10.0.0.5 user=app"}
      end
    end

    action :return_term, :string do
      run fn _input, _context ->
        {:error, {:internal_state, %{api_key: "sk_live_123", pid: self()}}}
      end
    end

    action :raise, :string do
      run fn _input, _context -> raise "db password=hunter2" end
    end

    # What a `GenServer.call/3` timeout does, and a bare throw. Neither is an
    # exception, so a `rescue` alone lets both through.
    action :exit, :string do
      run fn _input, _context -> exit({:timeout, "db password=hunter2"}) end
    end

    action :throw, :string do
      run fn _input, _context -> throw({:db, "password=hunter2"}) end
    end

    # Both run to completion; what they return cannot be sent. The malformed
    # vector raises while the runner formats it, the PID when the controller
    # encodes the JSON.
    action :bad_vector, :map do
      constraints fields: [v: [type: :vector]]

      run fn _input, _context ->
        {:ok, %{v: %Ash.Vector{data: "db password=hunter2", dimensions: 3}}}
      end
    end

    action :unencodable, :map do
      constraints fields: [owner: [type: :integer]]
      run fn _input, _context -> {:ok, %{owner: {:pid, self()}}} end
    end

    # An Ash error whose `vars` hold a struct with a value the actor may not see.
    action :struct_in_vars, :string do
      run fn _input, _context ->
        {:error,
         Ash.Error.Changes.InvalidAttribute.exception(
           field: :title,
           message: "is not %{owner}",
           vars: [
             owner: %Ash.ForbiddenField{
               field: :owner,
               type: :attribute,
               original_value: "s3cret-original"
             }
           ]
         )}
      end
    end

    action :hidden_value, :map do
      constraints fields: [hidden: [type: :string]]

      run fn _input, _context ->
        {:ok,
         %{
           hidden: %Ash.ForbiddenField{
             field: :hidden,
             type: :attribute,
             original_value: "s3cret-original"
           }
         }}
      end
    end
  end
end
