# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.Codegen.IdentifierCollisionsTest do
  @moduledoc """
  Every row of #33's "Every way two identifiers collide" table that reaches
  a full codegen pass, plus `Declarations.check/1`'s own unit coverage.

  Fixture resources and domains are in `test/support/identifier_collisions.ex`,
  not this file — the mix task test needs `ClashDomain` too.

  `async: false`: several tests here swap `:ash_domains`, which is global,
  and the filter-type tests swap `:generate_filter_types`.
  """
  use ExUnit.Case, async: false

  alias AshKotlinMultiplatform.Codegen.ResourceSchemas
  alias AshKotlinMultiplatform.Rpc.Codegen
  alias AshKotlinMultiplatform.Rpc.Codegen.KotlinStatic
  alias AshKotlinMultiplatform.Test

  defp with_ash_domains(domains, manifest \\ Test.Manifest, fun) do
    env = [ash_domains: domains, manifest: manifest]
    previous = Keyword.new(env, fn {key, _} -> {key, get_env(key)} end)
    Enum.each(env, &put_env/1)

    try do
      fun.()
    after
      Enum.each(previous, &put_env/1)
    end
  end

  defp get_env(key), do: Application.fetch_env!(:ash_kotlin_multiplatform, key)
  defp put_env({key, value}), do: Application.put_env(:ash_kotlin_multiplatform, key, value)

  defp generated_file(domains) do
    with_ash_domains(domains, fn ->
      {:ok, code} = Codegen.generate_kotlin_code(:ash_kotlin_multiplatform)
      code
    end)
  end

  describe "row 16 — a resource in two domains' kotlin_rpc blocks" do
    test "the object wrapper carries every domain's actions" do
      kotlin = generated_file([Test.Domain, Test.ScopedDomain])

      assert kotlin =~ "fun list(client: HttpClient, config: ListBooksConfig)"

      assert kotlin =~
               "fun scopedListBooks(client: HttpClient, config: ScopedListBooksConfig)"
    end

    test "still exactly one BookRpc object" do
      kotlin = generated_file([Test.Domain, Test.ScopedDomain])

      assert length(Regex.scan(~r/^object BookRpc /m, kotlin)) == 1
    end
  end

  describe "row 1 — two same-named enum attributes, different values, two resources" do
    test "both classes are emitted with their own values, each field names its own" do
      {data_classes, _embedded, enum_classes, _sealed} =
        ResourceSchemas.generate_all_schemas(
          [Test.IdentifierCollisions.Order, Test.IdentifierCollisions.Payment],
          []
        )

      assert data_classes =~ "val status: OrderStatus? = null"
      assert data_classes =~ "val status: PaymentStatus? = null"

      assert enum_classes =~ "enum class OrderStatus {"
      assert enum_classes =~ "@SerialName(\"pending\") PENDING"
      assert enum_classes =~ "@SerialName(\"shipped\") SHIPPED"

      assert enum_classes =~ "enum class PaymentStatus {"
      assert enum_classes =~ "@SerialName(\"authorized\") AUTHORIZED"
      assert enum_classes =~ "@SerialName(\"captured\") CAPTURED"
      assert enum_classes =~ "@SerialName(\"refunded\") REFUNDED"

      refute enum_classes =~ "enum class Status {"
    end
  end

  describe "row 2 — two same-named union attributes, two resources" do
    test "each union class is named after its own resource" do
      {data_classes, _embedded, _enum, sealed_classes} =
        ResourceSchemas.generate_all_schemas(
          [Test.IdentifierCollisions.Order, Test.IdentifierCollisions.Payment],
          []
        )

      assert data_classes =~ "val content: OrderContentUnion? = null"
      assert data_classes =~ "val content: PaymentContentUnion? = null"

      assert sealed_classes =~ "sealed class OrderContentUnion {"
      assert sealed_classes =~ "sealed class PaymentContentUnion {"
      refute sealed_classes =~ "sealed class ContentUnion {"
    end
  end

  describe "guard — two resources with identical enum values still generate {:ok, _}" do
    test "identical value sets on differently-named classes do not clash" do
      {_data, _embedded, enum_classes, _sealed} =
        ResourceSchemas.generate_all_schemas(
          [Test.IdentifierCollisions.Order, Test.IdentifierCollisions.Payment],
          []
        )

      fragments = [
        {"attribute :status on Order", "enum class OrderStatus { PENDING }"},
        {"attribute :status on Payment", "enum class PaymentStatus { PENDING }"}
      ]

      assert AshKotlinMultiplatform.Codegen.Declarations.check(fragments) == :ok
      assert enum_classes =~ "OrderStatus"
      assert enum_classes =~ "PaymentStatus"
    end
  end

  describe "Declarations.check/1 is wired into generate_kotlin_code/2" do
    test "a real name clash stops codegen and names both sources" do
      result =
        with_ash_domains(
          [Test.IdentifierCollisions.ClashDomain],
          Test.IdentifierCollisions.ClashManifest,
          fn -> Codegen.generate_kotlin_code(:ash_kotlin_multiplatform) end
        )

      assert {:error, message} = result
      assert message =~ "WidgetStatus"
      assert message =~ "attribute :status on"
      assert message =~ "AshKotlinMultiplatform.Test.IdentifierCollisions.ClashOne"
      assert message =~ "AshKotlinMultiplatform.Test.IdentifierCollisions.ClashTwo"
    end
  end

  describe "a manifest built from other domains" do
    test "stops codegen, naming the manifest and the action it lacks" do
      message =
        assert_raise(ArgumentError, fn ->
          with_ash_domains([Test.IdentifierCollisions.ClashDomain], fn ->
            Codegen.generate_kotlin_code(:ash_kotlin_multiplatform)
          end)
        end).message

      assert message =~ "AshKotlinMultiplatform.Test.Manifest does not hold the action"
      assert message =~ ":read of AshKotlinMultiplatform.Test.IdentifierCollisions.ClashOne"
    end
  end

  describe "row 19 — a resource shadowing a star-imported name" do
    test "a resource typed Json stops codegen, naming the star import it shadows" do
      result =
        with_ash_domains(
          [Test.IdentifierCollisions.ReservedNameDomain],
          Test.IdentifierCollisions.ReservedNameManifest,
          fn -> Codegen.generate_kotlin_code(:ash_kotlin_multiplatform) end
        )

      assert {:error, message} = result
      assert message =~ "Json"
      assert message =~ "star import kotlinx.serialization.json"
      assert message =~ "AshKotlinMultiplatform.Test.IdentifierCollisions.ReservedJson"
    end
  end

  describe "guard — the repo's own test domain" do
    test "still generates {:ok, _}" do
      assert {:ok, _kotlin} = Codegen.generate_kotlin_code(:ash_kotlin_multiplatform)
    end
  end

  describe "declaration_fragments/2" do
    test "every real fragment's text is exactly what the real generated file carries" do
      {:ok, kotlin} = Codegen.generate_kotlin_code(:ash_kotlin_multiplatform)
      fragments = Codegen.declaration_fragments(:ash_kotlin_multiplatform)

      assert fragments != []

      # Reserved-name guards (row 19) are the one deliberate exception: a
      # sentinel "class Json" fragment does not itself appear anywhere in
      # the real file — the whole point is to catch a REAL declaration
      # that would collide with it. Every other fragment IS real output.
      for {source, fragment} <- fragments, not (source =~ "star import") do
        assert kotlin =~ String.trim(fragment),
               "#{source} produced a fragment the real generated file does not carry verbatim"
      end
    end

    test "carries a source for a known rpc_action, resource, filter type and object wrapper" do
      fragments = Codegen.declaration_fragments(:ash_kotlin_multiplatform, with_filters: true)
      sources = Enum.map(fragments, &elem(&1, 0))

      assert "rpc_action :list_books on AshKotlinMultiplatform.Test.Book" in sources
      assert "resource AshKotlinMultiplatform.Test.Book (data class)" in sources
      assert "resource AshKotlinMultiplatform.Test.Book (filter type)" in sources
      assert "object wrapper for AshKotlinMultiplatform.Test.Book" in sources
    end

    # Regression for a review finding: every fixed built-in
    # generate_full_kotlin_code/4 always emits needs its own entry in
    # declaration_fragments/2 too, or a future declaration inside it
    # reaches the file unchecked. generate_http_client_factory/0 was
    # missing — harmless today (it only emits a `fun`, no
    # class/interface/object/typealias), but silent. This list mirrors
    # generate_full_kotlin_code/4's own unconditional KotlinStatic calls.
    test "every unconditional built-in KotlinStatic call has a fragment entry" do
      fragments = Codegen.declaration_fragments(:ash_kotlin_multiplatform)
      texts = Enum.map(fragments, &elem(&1, 1))

      for {fun_name, text} <- [
            {"generate_type_aliases/0", KotlinStatic.generate_type_aliases()},
            {"generate_money_type/0", KotlinStatic.generate_money_type()},
            {"generate_shared_json/0", KotlinStatic.generate_shared_json()},
            {"generate_http_client_factory/0", KotlinStatic.generate_http_client_factory()},
            {"generate_error_types/0", KotlinStatic.generate_error_types()},
            {"generate_generic_result_types/0", KotlinStatic.generate_generic_result_types()}
          ] do
        assert Enum.any?(texts, &(&1 == text)),
               "KotlinStatic.#{fun_name}'s output has no entry in declaration_fragments/2"
      end
    end
  end
end
