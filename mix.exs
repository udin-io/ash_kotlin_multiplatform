# SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
#
# SPDX-License-Identifier: MIT

defmodule AshKotlinMultiplatform.MixProject do
  use Mix.Project

  @version "0.3.0"

  @description """
  Generate type-safe Kotlin Multiplatform clients directly from your Ash resources and actions,
  ensuring end-to-end type safety between your backend and frontend.

  **Alpha Software** - This library is under active development. The API may change between versions.
  """

  def project do
    [
      app: :ash_kotlin_multiplatform,
      version: @version,
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      elixirc_paths: elixirc_paths(Mix.env()),
      package: package(),
      deps: deps(),
      docs: docs(),
      description: @description,
      name: "AshKotlinMultiplatform",
      source_url: "https://github.com/udin-io/ash_kotlin_multiplatform",
      homepage_url: "https://github.com/udin-io/ash_kotlin_multiplatform",
      consolidate_protocols: Mix.env() != :test
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  def application do
    [
      extra_applications: [:logger]
    ]
  end

  defp package do
    [
      maintainers: [
        "Peter Shoukry"
      ],
      licenses: ["MIT"],
      files: ~w(lib .formatter.exs mix.exs README* CHANGELOG* LICENSE*),
      links: %{
        "GitHub" => "https://github.com/udin-io/ash_kotlin_multiplatform",
        "Discord" => "https://discord.gg/HTHRaaVPUc",
        "Website" => "https://ash-hq.org"
      }
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      extras: [
        {"README.md", title: "Home"},
        {"CHANGELOG.md", title: "Changelog"},
        {"LICENSE", title: "License"}
      ],
      groups_for_modules: [
        "DSL Extensions": [
          AshKotlinMultiplatform.Resource,
          AshKotlinMultiplatform.Rpc
        ],
        "Code Generation": [
          AshKotlinMultiplatform.Rpc.Codegen,
          AshKotlinMultiplatform.Codegen.TypeMapper,
          AshKotlinMultiplatform.Codegen.ResourceSchemas
        ],
        "RPC Pipeline": [
          AshKotlinMultiplatform.Rpc.Pipeline,
          AshKotlinMultiplatform.Rpc.Hooks
        ]
      ],
      before_closing_head_tag: fn _type ->
        """
        <style>
          .warning {
            background-color: #fff3cd;
            border: 1px solid #ffc107;
            border-radius: 4px;
            padding: 1rem;
            margin: 1rem 0;
          }
        </style>
        """
      end
    ]
  end

  defp deps do
    [
      # 1.12.1 is a security floor, see below.
      {:mint, ">= 1.12.1"},
      {:igniter, "~> 0.7", optional: true},
      # 0.7.0 is the version this library is tested on. It names an unknown
      # input key, filter field or sort field, refuses a `filter`, `sort` or
      # `page` the action cannot use, and answers `forbidden` for a write to a
      # record the actor may not see.
      #
      # 0.6.0 was the floor because it is the first release whose four request
      # entry points REQUIRE a manifest: `Pipeline.execute_ash_action/2`,
      # `Pipeline.process_result/3`, `Pipeline.format_output_with_request/3`
      # and `FieldSelector.process/4` raise `AshIntrospection.ManifestError`
      # when the config they are handed carries no `:manifest`, and raise for
      # a resource the manifest carries that the decorator skipped
      # (ash_introspection #23 stage 5a, its PR 6). Below it both cases fall
      # back to live `Ash.Resource.Info` and say nothing, which is how one
      # pipeline stage stayed on live introspection for five releases after
      # the key landed. `Rpc.Pipeline.request_config/0` has carried
      # `:manifest` and `:manifest_namespace` to all four entry points since
      # #103, so this floor turns a silent fallback into a raise and changes
      # nothing this library does.
      #
      # `~> 0.7` subsumes the 0.4.0, 0.5.0, 0.5.1, 0.5.3 and 0.6.0 floors this
      # line used to carry. Each reason is in CHANGELOG.md under the release that
      # took it.
      {:ash_introspection, "~> 0.7"},
      # The code generators read each client name from the manifest `ash_rpc`
      # decorates. 0.3.0 is the floor because 0.2 puts the resource's module name
      # in the missing-tenant message a client reads, and has no
      # `show_error_details?` to turn error details off. It needs Elixir 1.18.
      {:ash_rpc, "~> 0.3.0"},
      # Floors below are security floors, not preferences. A library's floor is
      # what its consumers inherit, so each one is a release that carries every
      # published fix for that package as of 2026-12-23: the one this library is
      # tested on, where `mix hex.audit` and `mix deps.audit` report nothing.
      #
      # ash 3.33.0 is the first release fixing CVE-2026-82752.
      # ash 3.33.4 is the first release fixing EEF-CVE-2026-86338 (field
      # policies not filtering nil forbidden calculations/aggregates).
      #
      # 3.33.6 is the floor for a reason of ours, not a security one: it is the
      # first release whose manifest carries an embedded type reached only
      # through a `first` or `list` aggregate (ash-project/ash#2950 fixing
      # #2949). Below it, `manifest.types` drops that type and the generated
      # Kotlin declares no class for it, so `Manifest.embedded_resources/1`
      # returns a short list and both generators emit a short file (#100).
      #
      # ash 3.33.11 fixes EEF-CVE-2026-93477 (private action arguments settable
      # by user input on the bulk destroy and bulk update paths). 3.42.1 is the
      # first release checked with no advisory: 3.40.1 still has 10.
      {:ash, ">= 3.42.1 and < 4.0.0-0"},
      # ash_phoenix 2.3.25 fixes CVE-2026-82724 through CVE-2026-82727, and
      # 2.3.27 the advisories published since.
      {:ash_phoenix, ">= 2.3.27 and < 3.0.0-0"},
      # Both are used directly by AshKotlinMultiplatform.Phoenix.Controller and
      # were previously only implied through ash_phoenix, which still allows
      # vulnerable versions of each.
      # phoenix 1.8.9 fixes CVE-2026-32689, CVE-2026-56811 and CVE-2026-56812,
      # and 1.8.19 the advisories published since.
      {:phoenix, ">= 1.8.19 and < 2.0.0-0"},
      # plug 1.19.5 fixes CVE-2026-8468, CVE-2026-54892, CVE-2026-56813 and
      # CVE-2026-56814, and 1.21.0 the advisories published since.
      {:plug, ">= 1.21.0 and < 2.0.0-0"},
      {:spark, "~> 2.6"},
      {:ex_doc, "~> 0.37", only: [:dev, :test], runtime: false},
      {:mix_audit, ">= 0.0.0", only: [:dev, :test], runtime: false}
    ]
  end
end
