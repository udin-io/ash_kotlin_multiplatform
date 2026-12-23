# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Codegen.ResourceSchemas do
  @moduledoc """
  Generates Kotlin data classes, enum classes, and sealed classes from Ash resources.

  This module handles:
  - Data classes for Ash resources
  - Enum classes for Ash.Type.Atom with :one_of constraints
  - Sealed classes for Ash.Type.Union types
  - Embedded resource data classes
  """

  alias AshKotlinMultiplatform.Codegen.{ClientNames, TypeIntrospection, TypeMapper}
  alias AshRpc.Case

  @doc """
  Generates all schema types (data classes, embedded classes, enums, sealed
  classes) for the given resources.

  `embedded` is the list of embedded resources to declare a class for. Pass
  `AshKotlinMultiplatform.Manifest.embedded_resources/1`: this module does not
  look for embedded resources itself, because a walk of the resources' own
  attributes misses every one reached any other way (#84).

  Returns `{data_classes, embedded_classes, enum_classes, sealed_classes}` as
  strings.
  """
  def generate_all_schemas(resources, embedded) do
    # Embedded classes are generated with `generate_data_class/2` too, so their
    # enum and union fields name classes this pass must declare.
    {enums, unions} = collect_types(resources ++ embedded)

    # Exactly the resources this pass declares a data class for. Nothing else may
    # be named by a relationship field - see `generate_relationship_fields/2`.
    emitted = resources ++ embedded

    data_classes =
      resources
      |> Enum.map(&generate_data_class(&1, emitted))
      |> Enum.join("\n\n")

    embedded_classes =
      embedded
      |> Enum.map(&generate_embedded_class(&1, emitted))
      |> Enum.join("\n\n")

    # No `uniq_by` — two resources with a same-named attribute used to
    # silently share one class, keeping one resource's values and dropping
    # the other's (#33). The resource-qualified name below means a genuine
    # duplicate now only comes from a real clash, which
    # `Codegen.Declarations.check/1` catches instead.
    enum_classes =
      enums
      |> Enum.map(&generate_enum_class/1)
      |> Enum.join("\n\n")

    sealed_classes =
      unions
      |> Enum.map(&generate_sealed_class/1)
      |> Enum.join("\n\n")

    {data_classes, embedded_classes, enum_classes, sealed_classes}
  end

  @doc """
  Per-item `{source, fragment}` pairs for every data, embedded, enum and
  sealed class `generate_all_schemas/2` declares, for
  `Codegen.Declarations.check/1`.

  Built by calling the same per-item generator functions
  `generate_all_schemas/2` calls, so a fragment here is never an
  approximation of the real output — it IS the real output, computed once
  more from the same pure inputs. Unlike `generate_all_schemas/2`, this
  keeps every enum and union `collect_types/1` finds, including a
  same-named duplicate: a clash belongs to `check/1`, not to a silent
  `uniq_by`.
  """
  def generate_all_schemas_fragments(resources, embedded) do
    {enums, unions} = collect_types_with_sources(resources ++ embedded)
    emitted = resources ++ embedded

    data_fragments =
      Enum.map(resources, fn r ->
        {"resource #{inspect(r)} (data class)", generate_data_class(r, emitted)}
      end)

    embedded_fragments =
      Enum.map(embedded, fn r ->
        {"resource #{inspect(r)} (embedded data class)", generate_embedded_class(r, emitted)}
      end)

    enum_fragments =
      Enum.map(enums, fn {name, values, source} ->
        {source, generate_enum_class({name, values})}
      end)

    union_fragments =
      Enum.map(unions, fn {name, types, source} ->
        {source, generate_sealed_class({name, types})}
      end)

    data_fragments ++ embedded_fragments ++ enum_fragments ++ union_fragments
  end

  defp collect_types(resources) do
    {enums, unions} = collect_types_with_sources(resources)

    {Enum.map(enums, fn {name, values, _source} -> {name, values} end),
     Enum.map(unions, fn {name, types, _source} -> {name, types} end)}
  end

  defp collect_types_with_sources(resources) do
    resources
    |> Enum.flat_map(fn resource ->
      resource |> Ash.Resource.Info.public_attributes() |> Enum.map(&{resource, &1})
    end)
    |> Enum.reduce({[], []}, fn {resource, attr}, {enums, unions} ->
      collect_types_from_attribute(resource, attr, enums, unions)
    end)
  end

  defp collect_types_from_attribute(resource, attr, enums, unions) do
    type = attr.type
    constraints = attr.constraints || []
    source = "attribute :#{attr.name} on #{inspect(resource)}"

    # Shares its predicates with `field_kotlin_type/1`: whatever gets a class here
    # is exactly what a field is allowed to name, so the two cannot drift into
    # orphaned classes or dangling references.
    cond do
      TypeMapper.is_enum_type?(type, constraints) ->
        enum_name = generate_enum_name(resource, attr.name)

        {[{enum_name, TypeMapper.get_enum_values(constraints), "#{source} (enum class)"} | enums],
         unions}

      TypeMapper.is_union_type?(type) ->
        union_types = TypeIntrospection.union_types(type, constraints)
        union_name = generate_union_name(resource, attr.name)

        {enums, [{union_name, union_types, "#{source} (union class)"} | unions]}

      true ->
        {enums, unions}
    end
  end

  @doc """
  Generates a Kotlin data class for an Ash resource including relationships.

  `emitted_resources` is every resource the same generation pass declares a class
  for. A relationship whose destination is not in it is dropped rather than
  emitted against a type that does not exist; pass the full set, not just the
  resource being generated.
  """
  def generate_data_class(resource, emitted_resources) do
    type_name = AshKotlinMultiplatform.Resource.Info.kotlin_multiplatform_type_name!(resource)
    attributes = Ash.Resource.Info.public_attributes(resource)

    attribute_fields =
      attributes
      |> Enum.map(&generate_field(&1, resource))

    relationship_fields = generate_relationship_fields(resource, emitted_resources)

    all_fields =
      (attribute_fields ++ relationship_fields)
      |> Enum.join(",\n    ")

    """
    @Serializable
    data class #{type_name}(
        #{all_fields}
    )
    """
  end

  # A relationship field may only name a class this file declares. `Author` has a
  # public `has_many :secrets` to a resource the Kotlin DSL never published, and
  # emitting `List<Secret>` for it made every generated file fail to compile with
  # "Unresolved reference 'Secret'" (#44).
  #
  # Dropping the field is what the server already does. `AshKotlinMultiplatform.Rpc.Runner`
  # hands `FieldSelector` an `is_interop_resource?` gate, so a nested request into
  # `Author.secrets` comes back `unknown_field`. Generating the missing class instead
  # would publish a resource the DSL deliberately withheld.
  defp generate_relationship_fields(resource, emitted_resources) do
    emitted = MapSet.new(emitted_resources)

    resource
    |> get_public_relationships()
    |> Enum.filter(&MapSet.member?(emitted, &1.destination))
    |> Enum.map(&generate_relationship_field(&1, resource))
  end

  defp get_public_relationships(resource) do
    try do
      Ash.Resource.Info.public_relationships(resource)
    rescue
      _ -> []
    end
  end

  @doc """
  Generates a Kotlin data class for an embedded Ash resource.
  """
  def generate_embedded_class(resource, emitted_resources) do
    generate_data_class(resource, emitted_resources)
  end

  defp generate_field(attribute, resource) do
    kotlin_type = field_kotlin_type(attribute, resource)

    {serial_name, field_name} =
      resource |> ClientNames.field(attribute.name) |> ClientNames.property()

    # Every field is nullable with a default, `id` included. RPC uses sparse
    # fieldsets, so any field the request did not ask for is absent from the
    # response, and a field with no default is a `MissingFieldException` at
    # decode time. `id` used to be exempt on the theory that it is "always
    # present" — `fields = ["title"]` omits it like any other, and that threw on
    # every sparse read that left it out (#24).
    {kotlin_type, default} =
      if attribute.allow_nil? do
        {kotlin_type, " = null"}
      else
        {make_nullable(kotlin_type), " = #{get_default_for_type(kotlin_type)}"}
      end

    "#{serial_name}val #{field_name}: #{TypeMapper.annotate_contextual_types(kotlin_type)}#{default}"
  end

  # A union attribute has a sealed class generated for it by `collect_types/1`, and
  # a `one_of` atom attribute an enum class; the field has to name that class or
  # the class is emitted and referenced by nothing. `TypeMapper` cannot supply the
  # name: it maps from the Ash type alone, while both names come from the attribute
  # name.
  #
  # Both `collect_types/1` and `generate_data_class/2` read
  # `Ash.Resource.Info.public_attributes/1` of the same resources and embedded
  # resources, and share the predicates below, so the class a field names always
  # exists. An enum inside an embedded resource once named a class nothing
  # declared, because `collect_types/1` saw the RPC resources only (#84). Nothing else may take these branches — a
  # union or `one_of` atom reached through an action argument or a union member has
  # no generated class, and naming one there would emit a dangling reference.
  defp field_kotlin_type(attribute, resource) do
    constraints = attribute.constraints || []

    cond do
      TypeMapper.is_union_type?(attribute.type) ->
        nullable_class_name(generate_union_name(resource, attribute.name), attribute)

      TypeMapper.is_enum_type?(attribute.type, constraints) ->
        nullable_class_name(generate_enum_name(resource, attribute.name), attribute)

      true ->
        TypeMapper.get_kotlin_type(attribute)
    end
  end

  defp nullable_class_name(class_name, %{allow_nil?: true}), do: "#{class_name}?"
  defp nullable_class_name(class_name, _attribute), do: class_name

  defp make_nullable(kotlin_type) do
    if String.ends_with?(kotlin_type, "?") do
      kotlin_type
    else
      "#{kotlin_type}?"
    end
  end

  defp get_default_for_type(_kotlin_type), do: "null"

  defp generate_relationship_field(rel, resource) do
    related_type_name =
      AshKotlinMultiplatform.Resource.Info.kotlin_multiplatform_type_name!(rel.destination)

    {serial_name, field_name} = resource |> ClientNames.field(rel.name) |> ClientNames.property()

    # Determine the Kotlin type based on relationship type
    # Relationships are always nullable since they may not be loaded
    kotlin_type =
      case rel.type do
        :has_many ->
          "List<#{related_type_name}>?"

        :many_to_many ->
          "List<#{related_type_name}>?"

        :belongs_to ->
          "#{related_type_name}?"

        :has_one ->
          "#{related_type_name}?"

        _ ->
          "#{related_type_name}?"
      end

    "#{serial_name}val #{field_name}: #{kotlin_type} = null"
  end

  @doc """
  Generates a Kotlin enum class from Ash.Type.Atom with :one_of constraint.
  """
  def generate_enum_class({enum_name, values}) do
    entries =
      values
      |> Enum.map(fn value ->
        kotlin_name = value |> Atom.to_string() |> String.upcase() |> String.replace("-", "_")
        serial_name = Atom.to_string(value)
        "    @SerialName(\"#{serial_name}\") #{kotlin_name}"
      end)
      |> Enum.join(",\n")

    """
    @Serializable
    enum class #{enum_name} {
    #{entries}
    }
    """
  end

  @doc """
  Generates a Kotlin sealed class from Ash.Type.Union.

  The server sends a union as an object with one key, the active member's name:
  `{"note": {"label": "Hi"}}`. kotlinx-serialization reads a sealed class by a
  `type` key inside the object instead, so the class carries a serializer of its
  own that reads and writes the server's shape.
  """
  def generate_sealed_class({sealed_name, union_types}) do
    members = Enum.map(union_types, &union_member/1)
    subclasses = Enum.map_join(members, "\n\n", &generate_union_subclass(sealed_name, &1))

    """
    @Serializable(with = #{sealed_name}.UnionSerializer::class)
    sealed class #{sealed_name} {
    #{subclasses}

    #{generate_union_serializer(sealed_name, members)}
    }
    """
  end

  # `wrapped?` is false for a typed map, whose fields are the class's own
  # properties. Any other member holds its value in one `value` property, which
  # the server does not send.
  defp union_member({name, config}) do
    type = Keyword.get(config, :type)
    constraints = Keyword.get(config, :constraints, [])
    field_specs = if type == Ash.Type.Map, do: constraints[:fields] || [], else: []

    %{
      class_name: name |> Atom.to_string() |> Case.snake_to_pascal_case(),
      client_name: client_name(name),
      wrapped?: field_specs == [],
      properties: union_properties(type, constraints, field_specs)
    }
  end

  defp union_properties(_type, _constraints, [_ | _] = field_specs),
    do: generate_union_fields(field_specs)

  defp union_properties(Ash.Type.Map, _constraints, _field_specs),
    do: "val value: #{untyped_map_type()}"

  defp union_properties(type, constraints, _field_specs) do
    kotlin_type =
      type
      |> TypeMapper.get_kotlin_type_for_type(constraints)
      |> TypeMapper.annotate_contextual_types()

    "val value: #{kotlin_type}"
  end

  defp generate_union_subclass(parent_name, member) do
    """
        @Serializable
        data class #{member.class_name}(
            #{member.properties}
        ) : #{parent_name}()
    """
  end

  defp generate_union_serializer(sealed_name, members) do
    reads =
      Enum.map_join(members, "\n", fn member ->
        value =
          if member.wrapped?, do: "buildJsonObject { put(\"value\", value) }", else: "value"

        ~s|                "#{member.client_name}" -> json.decodeFromJsonElement(#{member.class_name}.serializer(), #{value})|
      end)

    writes =
      Enum.map_join(members, "\n", fn member ->
        unwrap = if member.wrapped?, do: ~s|.jsonObject.getValue("value")|, else: ""

        ~s|                        is #{member.class_name} -> put("#{member.client_name}", json.encodeToJsonElement(#{member.class_name}.serializer(), value)#{unwrap})|
      end)

    """
        object UnionSerializer : KSerializer<#{sealed_name}> {
            override val descriptor: SerialDescriptor =
                buildClassSerialDescriptor("#{sealed_name}")

            override fun deserialize(decoder: Decoder): #{sealed_name} {
                val input = decoder as? JsonDecoder
                    ?: throw SerializationException("#{sealed_name} decodes from JSON only")
                val json = input.json
                val (member, value) = input.decodeJsonElement().jsonObject.entries.singleOrNull()
                    ?: throw SerializationException("#{sealed_name} needs exactly one member")

                return when (member) {
    #{reads}
                    else -> throw SerializationException("#{sealed_name} has no member '$member'")
                }
            }

            override fun serialize(encoder: Encoder, value: #{sealed_name}) {
                val output = encoder as? JsonEncoder
                    ?: throw SerializationException("#{sealed_name} encodes to JSON only")
                val json = output.json

                output.encodeJsonElement(buildJsonObject {
                    when (value) {
    #{writes}
                    }
                })
            }
        }
    """
    |> String.trim_trailing()
  end

  defp generate_union_fields(field_specs) do
    field_specs
    |> Enum.map(fn {field_name, field_config} ->
      field_type = Keyword.get(field_config, :type, Ash.Type.String)
      field_constraints = Keyword.get(field_config, :constraints, [])
      allow_nil = Keyword.get(field_config, :allow_nil?, true)

      kotlin_type =
        field_type
        |> TypeMapper.get_kotlin_type_for_type(field_constraints)
        |> TypeMapper.annotate_contextual_types()

      kotlin_type = if allow_nil, do: "#{kotlin_type}?", else: kotlin_type
      default = if allow_nil, do: " = null", else: ""
      {serial_name, property} = field_name |> client_name() |> ClientNames.property()

      "#{serial_name}val #{property}: #{kotlin_type}#{default}"
    end)
    |> Enum.join(",\n            ")
  end

  defp client_name(name) do
    AshRpc.FieldFormatter.format_field_name(
      name,
      AshKotlinMultiplatform.output_field_formatter()
    )
  end

  defp untyped_map_type do
    AshKotlinMultiplatform.untyped_map_type()
    |> TypeMapper.annotate_contextual_types()
  end

  # (owner): named after the resource, not the attribute alone —
  # `TodoStatus`, not `Status` — so the most common cross-resource clash
  # (two resources with a same-named enum attribute) cannot happen. A
  # one-time breaking rename for consumers (#33).
  defp generate_enum_name(resource, attr_name) do
    "#{type_name_segment(resource)}#{pascal_attr(attr_name)}"
  end

  defp generate_union_name(resource, attr_name) do
    "#{type_name_segment(resource)}#{pascal_attr(attr_name)}Union"
  end

  defp pascal_attr(attr_name) do
    attr_name
    |> Atom.to_string()
    |> Case.snake_to_pascal_case()
  end

  defp type_name_segment(resource) do
    to_string(AshKotlinMultiplatform.Resource.Info.kotlin_multiplatform_type_name!(resource))
  end
end
