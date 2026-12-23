# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Codegen.FilterTypes do
  @moduledoc """
  Generates Kotlin filter types for Ash resources.

  This module generates kotlinx.serialization data classes that represent
  the filter input types for Ash resources, enabling type-safe filtering
  from Kotlin clients.

  ## Supported Filter Operations

  - String types: `eq`, `notEq`, `in`
  - Numeric types: `eq`, `notEq`, `greaterThan`, `greaterThanOrEqual`, `lessThan`, `lessThanOrEqual`, `in`
  - Date/time types: Same as numeric
  - Boolean types: `eq`, `notEq`
  - Enum/atom types: `eq`, `notEq`, `in`

  ## Generated Output

  ```kotlin
  @Serializable
  data class TodoFilterInput(
      val and: List<TodoFilterInput>? = null,
      val or: List<TodoFilterInput>? = null,
      val not: List<TodoFilterInput>? = null,
      val id: UuidFilter? = null,
      val title: StringFilter? = null,
      val status: EnumFilter<TodoStatus>? = null
  )

  @Serializable
  data class StringFilter(
      val eq: String? = null,
      val notEq: String? = null,
      @SerialName("in")
      val inValues: List<String>? = null
  )
  ```
  """

  alias AshKotlinMultiplatform.Codegen.{ClientNames, TypeMapper}

  @doc """
  Generates filter types for multiple resources.
  """
  def generate_filter_types(resources) when is_list(resources) do
    Enum.map(resources, &generate_filter_type/1)
  end

  @doc """
  Generates filter types for resources, limited to allowed resources for relationships.
  """
  def generate_filter_types(resources, allowed_resources) when is_list(resources) do
    Enum.map(resources, &generate_filter_type(&1, allowed_resources))
  end

  @doc """
  Generates a filter type for a single resource.
  """
  def generate_filter_type(resource) do
    resource_name = AshKotlinMultiplatform.Resource.Info.kotlin_multiplatform_type_name!(resource)
    filter_type_name = "#{resource_name}FilterInput"

    logical_operators = generate_logical_operators(filter_type_name)
    attribute_filters = generate_attribute_filters(resource)
    relationship_filters = generate_relationship_filters(resource)
    aggregate_filters = generate_aggregate_filters(resource)

    all_fields =
      (logical_operators ++ attribute_filters ++ aggregate_filters ++ relationship_filters)
      |> Enum.filter(&(&1 != ""))

    fields_str =
      all_fields
      |> Enum.map(&"    #{&1}")
      |> Enum.join(",\n")

    """
    @Serializable
    data class #{filter_type_name}(
    #{fields_str}
    )
    """
    |> String.trim()
  end

  @doc """
  Generates a filter type for a resource with relationship filtering limited to allowed resources.
  """
  def generate_filter_type(resource, allowed_resources) do
    resource_name = AshKotlinMultiplatform.Resource.Info.kotlin_multiplatform_type_name!(resource)
    filter_type_name = "#{resource_name}FilterInput"

    logical_operators = generate_logical_operators(filter_type_name)
    attribute_filters = generate_attribute_filters(resource)
    relationship_filters = generate_relationship_filters(resource, allowed_resources)
    aggregate_filters = generate_aggregate_filters(resource)

    all_fields =
      (logical_operators ++ attribute_filters ++ aggregate_filters ++ relationship_filters)
      |> Enum.filter(&(&1 != ""))

    fields_str =
      all_fields
      |> Enum.map(&"    #{&1}")
      |> Enum.join(",\n")

    """
    @Serializable
    data class #{filter_type_name}(
    #{fields_str}
    )
    """
    |> String.trim()
  end

  @doc """
  Generates the base filter types (StringFilter, IntFilter, etc.).

  These are the primitive filter types used by resource filters.
  """
  def generate_base_filter_types do
    # Both go through the annotator: `kotlinx.datetime.LocalDate` comes back
    # untouched because kotlinx-datetime serializes it, while `java.time.LocalDate`
    # picks up the `@Contextual` its serializer is registered under.
    date_type =
      TypeMapper.annotate_contextual_types(TypeMapper.get_kotlin_type_for_type(Ash.Type.Date))

    instant_type =
      TypeMapper.annotate_contextual_types(
        TypeMapper.get_kotlin_type_for_type(Ash.Type.UtcDatetime)
      )

    """
    @Serializable
    data class StringFilter(
        #{operator("eq", :eq)}val eq: String? = null,
        #{operator("notEq", :not_eq)}val notEq: String? = null,
        #{operator("inValues", :in)}val inValues: List<String>? = null
    )

    @Serializable
    data class IntFilter(
        #{operator("eq", :eq)}val eq: Int? = null,
        #{operator("notEq", :not_eq)}val notEq: Int? = null,
        #{operator("greaterThan", :greater_than)}val greaterThan: Int? = null,
        #{operator("greaterThanOrEqual", :greater_than_or_equal)}val greaterThanOrEqual: Int? = null,
        #{operator("lessThan", :less_than)}val lessThan: Int? = null,
        #{operator("lessThanOrEqual", :less_than_or_equal)}val lessThanOrEqual: Int? = null,
        #{operator("inValues", :in)}val inValues: List<Int>? = null
    )

    @Serializable
    data class DoubleFilter(
        #{operator("eq", :eq)}val eq: Double? = null,
        #{operator("notEq", :not_eq)}val notEq: Double? = null,
        #{operator("greaterThan", :greater_than)}val greaterThan: Double? = null,
        #{operator("greaterThanOrEqual", :greater_than_or_equal)}val greaterThanOrEqual: Double? = null,
        #{operator("lessThan", :less_than)}val lessThan: Double? = null,
        #{operator("lessThanOrEqual", :less_than_or_equal)}val lessThanOrEqual: Double? = null,
        #{operator("inValues", :in)}val inValues: List<Double>? = null
    )

    @Serializable
    data class BooleanFilter(
        #{operator("eq", :eq)}val eq: Boolean? = null,
        #{operator("notEq", :not_eq)}val notEq: Boolean? = null
    )

    @Serializable
    data class UuidFilter(
        #{operator("eq", :eq)}val eq: String? = null,
        #{operator("notEq", :not_eq)}val notEq: String? = null,
        #{operator("inValues", :in)}val inValues: List<String>? = null
    )

    @Serializable
    data class DateFilter(
        #{operator("eq", :eq)}val eq: #{date_type}? = null,
        #{operator("notEq", :not_eq)}val notEq: #{date_type}? = null,
        #{operator("greaterThan", :greater_than)}val greaterThan: #{date_type}? = null,
        #{operator("greaterThanOrEqual", :greater_than_or_equal)}val greaterThanOrEqual: #{date_type}? = null,
        #{operator("lessThan", :less_than)}val lessThan: #{date_type}? = null,
        #{operator("lessThanOrEqual", :less_than_or_equal)}val lessThanOrEqual: #{date_type}? = null,
        #{operator("inValues", :in)}val inValues: List<#{date_type}>? = null
    )

    @Serializable
    data class InstantFilter(
        #{operator("eq", :eq)}val eq: #{instant_type}? = null,
        #{operator("notEq", :not_eq)}val notEq: #{instant_type}? = null,
        #{operator("greaterThan", :greater_than)}val greaterThan: #{instant_type}? = null,
        #{operator("greaterThanOrEqual", :greater_than_or_equal)}val greaterThanOrEqual: #{instant_type}? = null,
        #{operator("lessThan", :less_than)}val lessThan: #{instant_type}? = null,
        #{operator("lessThanOrEqual", :less_than_or_equal)}val lessThanOrEqual: #{instant_type}? = null,
        #{operator("inValues", :in)}val inValues: List<#{instant_type}>? = null
    )

    @Serializable
    data class DecimalFilter(
        #{operator("eq", :eq)}val eq: String? = null,
        #{operator("notEq", :not_eq)}val notEq: String? = null,
        #{operator("greaterThan", :greater_than)}val greaterThan: String? = null,
        #{operator("greaterThanOrEqual", :greater_than_or_equal)}val greaterThanOrEqual: String? = null,
        #{operator("lessThan", :less_than)}val lessThan: String? = null,
        #{operator("lessThanOrEqual", :less_than_or_equal)}val lessThanOrEqual: String? = null,
        #{operator("inValues", :in)}val inValues: List<String>? = null
    )
    """
    |> String.trim()
  end

  @doc """
  Returns the imports needed for filter types.
  """
  def required_imports do
    [
      "kotlinx.serialization.Serializable",
      "kotlinx.serialization.SerialName"
    ]
  end

  @doc """
  Generates all filter types for resources in a domain.
  """
  def generate_all_filter_types(otp_app) do
    resources =
      otp_app
      |> Ash.Info.domains()
      |> Enum.flat_map(&Ash.Domain.Info.resources/1)
      |> Enum.uniq()

    base_types = generate_base_filter_types()
    resource_types = Enum.map_join(resources, "\n\n", &generate_filter_type/1)

    """
    #{base_types}

    #{resource_types}
    """
    |> String.trim()
  end

  # ---------------------------------------------------------------------------
  # Private Helpers
  # ---------------------------------------------------------------------------

  defp generate_logical_operators(filter_type_name) do
    [
      "#{operator("and", :and)}val and: List<#{filter_type_name}>? = null",
      "#{operator("or", :or)}val or: List<#{filter_type_name}>? = null",
      "#{operator("not", :not)}val not: List<#{filter_type_name}>? = null"
    ]
  end

  defp operator(property, name), do: ClientNames.serial_name(property, name)

  defp generate_attribute_filters(resource) do
    attrs =
      resource
      |> Ash.Resource.Info.public_attributes()

    calcs =
      AshKotlinMultiplatform.Resource.Info.public_field_calculations(resource)

    (attrs ++ calcs)
    |> Enum.map(&generate_attribute_filter(&1, resource))
    |> Enum.filter(&(&1 != ""))
  end

  defp generate_attribute_filter(attribute, resource) do
    filter_type = get_filter_type_for_attribute(attribute)
    formatted_name = ClientNames.field(resource, attribute.name)

    "val #{formatted_name}: #{filter_type}? = null"
  end

  defp generate_aggregate_filters(resource) do
    resource
    |> Ash.Resource.Info.public_aggregates()
    |> Enum.filter(&(&1.kind in [:sum, :count]))
    |> Enum.map(&generate_aggregate_filter(&1, resource))
    |> Enum.filter(&(&1 != ""))
  end

  defp generate_aggregate_filter(%{kind: :count, name: name}, resource) do
    formatted_name = ClientNames.field(resource, name)
    "val #{formatted_name}: IntFilter? = null"
  end

  defp generate_aggregate_filter(%{kind: :sum} = aggregate, resource) do
    related_resource =
      Enum.reduce(aggregate.relationship_path, resource, fn
        next, acc -> Ash.Resource.Info.relationship(acc, next).destination
      end)

    field =
      Ash.Resource.Info.attribute(related_resource, aggregate.field) ||
        Ash.Resource.Info.calculation(related_resource, aggregate.field)

    if field do
      filter_type = get_filter_type_for_attribute(field)
      formatted_name = ClientNames.field(resource, aggregate.name)
      "val #{formatted_name}: #{filter_type}? = null"
    else
      ""
    end
  end

  defp generate_relationship_filters(resource) do
    resource
    |> Ash.Resource.Info.public_relationships()
    |> Enum.map(&generate_relationship_filter(&1, resource))
  end

  defp generate_relationship_filters(resource, allowed_resources) do
    resource
    |> Ash.Resource.Info.public_relationships()
    |> Enum.filter(fn rel ->
      Enum.member?(allowed_resources, rel.destination)
    end)
    |> Enum.map(&generate_relationship_filter(&1, resource))
  end

  defp generate_relationship_filter(relationship, resource) do
    related_resource = relationship.destination

    related_resource_name =
      AshKotlinMultiplatform.Resource.Info.kotlin_multiplatform_type_name!(related_resource)

    filter_type_name = "#{related_resource_name}FilterInput"

    formatted_name = ClientNames.field(resource, relationship.name)
    "val #{formatted_name}: #{filter_type_name}? = null"
  end

  defp get_filter_type_for_attribute(attribute) do
    type = attribute.type

    cond do
      type in [Ash.Type.String, Ash.Type.CiString, :string] ->
        "StringFilter"

      type in [Ash.Type.Integer, :integer] ->
        "IntFilter"

      type in [Ash.Type.Float, :float] ->
        "DoubleFilter"

      type in [Ash.Type.Decimal, :decimal] ->
        "DecimalFilter"

      type in [Ash.Type.Boolean, :boolean] ->
        "BooleanFilter"

      type in [Ash.Type.UUID, :uuid] ->
        "UuidFilter"

      type in [Ash.Type.Date, :date] ->
        "DateFilter"

      type in [
        Ash.Type.UtcDatetime,
        Ash.Type.UtcDatetimeUsec,
        Ash.Type.DateTime,
        Ash.Type.NaiveDatetime,
        :datetime,
        :utc_datetime,
        :naive_datetime
      ] ->
        "InstantFilter"

      type == Ash.Type.Atom ->
        "StringFilter"

      true ->
        # Default to string filter for unknown types
        "StringFilter"
    end
  end
end
