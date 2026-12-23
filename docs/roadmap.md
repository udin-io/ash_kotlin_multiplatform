<!--
SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors

SPDX-License-Identifier: MIT
-->

# Roadmap

Where the library has been and where it is going. Reconstructed on
2026-09-09 from `git log` and the open issues, as the source of truth issue
#49 asked for. Move an item here in the same PR that merges it, not
afterwards.

## Shipped

| When | What |
| ---- | ---- |
| 2025-12-20 | First cut: the RPC pipeline, hooks, and the resource and domain DSL extensions |
| 2025-12-21 | Modular codegen architecture mirroring `ash_typescript` (#1) |
| 2025-12-21 | Swift generator and the Phoenix RPC controller (#5); released as 0.1.2 and 0.1.3 |
| 2026-09-07 | `Instant` serialization across kotlinx-datetime versions (#10) |
| 2026-09-07 | Base filter types routed through `TypeMapper` so `datetime_library` reaches them (#14) |
| 2026-09-07 | `Rpc.Runner` honours the `metadataFields` the client sends (#15) |
| 2026-09-07 | Removed the unwired `ValidationSchemas` module and its dead `javax.validation` import (#16) |
| 2026-09-09 | CI: compile, test and dependency audit (#40) |
| 2026-09-09 | Fixed atom exhaustion and 500s in RPC field selection (#18, #19) |
| 2026-09-09 | Dependency floors raised past 34 advisories (#42) |
| 2026-09-09 | The Kotlin compile gate: a Gradle fixture and a CI job (#37, PR #47) |
| 2026-09-09 | Generated Kotlin compiles for map, union and unmapped types (PR #50) |
| 2026-09-09 | The generated Kotlin compiles and the gate enforces it (#44, #45, #46) |
| 2026-09-09 | This source of truth, the v2 channel protocol, and binary channel payloads (#49) |
| 2026-09-09 | The generated Kotlin decodes the server's own responses (#24, PR #56) |
| 2026-09-10 | One shared `Json`, `JsonElement` for untyped shapes, and a decode gate in CI (#51, #54, #58) |
| 2026-09-11 | Typed results: every RPC function returns `RpcResult<T>` (#22) |
| 2026-09-11 | Six `rpc_action` options the shared core already honoured: `get?`, `get_by`, `identities`, `not_found_error?`, `enable_filter?`, `enable_sort?` (#25, PR #66) |
| 2026-09-11 | Kotlin types for vector, money, ltree and ULID, plus the `AshMoney` class a money field needs (#30) |
| 2026-09-11 | Stage 4 formats output values by Ash type, so a vector response encodes; `field_names` honoured on both sides (#71) |
| 2026-09-12 | `AshKotlinMultiplatform.Manifest`: one compile-time `Ash.Info.Manifest`, decorated and persisted (#73, PR #75) |
| 2026-09-12 | `get_by` on a create, update or destroy is a compile error rather than a runtime failure on every call (#69) |
| 2026-09-13 | `main` is formatter-clean; `mix format --check-formatted` is in CI (#38) |
| 2026-09-16 | The Ash floor rose to 3.33.4, past EEF-CVE-2026-86338 (#81, PR #82) |
| 2026-09-17 | Both generators read embedded types from the manifest, which is now required; breaking, 0.2.0 (#84) |
| 2026-09-17 | Generic action functions return the resource the action returns, not the owner; breaking, 0.2.0 (#87) |
| 2026-09-17 | A generic action with no `fields` sends what it returns, not the owner's fields; breaking on the wire, 0.2.0 (#88) |
| 2026-09-17 | A struct, tuple or keyword generic-action result with no `fields` sends its declared fields; breaking on the wire, 0.2.0 (#95) |
| 2026-09-17 | Upgraded to `ash_introspection` 0.5.0, which deletes `Codegen.TypeDiscovery` (ash_introspection#23 stage 4b); zero callers here since #86 moved codegen onto the manifest |
| 2026-09-18 | Upgraded to `ash_introspection` 0.5.1, which extracts a union result at all (ash_introspection#84); the floor is `~> 0.5 and >= 0.5.1` |
| 2026-09-18 | A union generic-action result with no `fields` sends the active member's own fields; breaking on the wire, 0.2.0 (#96) |
| 2026-09-18 | Upgraded to `ash` 3.33.6, whose manifest carries an embedded type reached only through a `first` or `list` aggregate (ash-project/ash#2950); generated output gains a `PrivateMeta` class, 0.2.0 (#100) |
| 2026-09-19 | Upgraded to `ash_introspection` 0.5.3, whose request path reads the manifest it is handed and whose `public_relationship/3` no longer reports a private relationship as public (ash_introspection#23 stage 5a PRs 1 and 2); the floor is `~> 0.5 and >= 0.5.3` |
| 2026-09-19 | The request path reads the manifest: `request_config/1` on the three pipeline stages, `rpc_action` discovery through `rpc_action_lookup`, and the runner's four live reads through `ResourceInfo` (ash_introspection#23 stage 5a PR 4) |
| 2026-09-21 | The generated file's wrapper-object order is stable across builds: `generate_object_wrappers/2` sorts the group before emitting instead of iterating atom-table order (#17, #43, PR #104) |
| 2026-09-23 | The RPC key parser returns one type: every parsed client key is a string, and `Rpc.KeyNames.resolve/2` resolves atoms against the names the caller already holds (#77) |
| 2026-09-23 | Upgraded to `ash_introspection` 0.6.0, whose four request entry points require a manifest and raise on a resource the manifest carries but the decorator skipped (ash_introspection#23 stage 5a PR 6); the floor is `~> 0.6` and no code here changed, which closes stage 5a (ash_introspection#23 stage 5a PR 8) |
| 2026-09-26 | `argument_names` works in the generated Kotlin and the server; an unmapped `?` argument or a bad entry is a compile error, and an override beats the raw name in one request (#23) |
| 2026-09-26 | `get?`, `not_found_error?`, `enable_filter?` and `enable_sort?` on a create, update, destroy or generic action are compile errors, not silently ignored; slice 2 of #113 (#79) |
| 2026-09-27 | Errors go through the shared core's error protocol: no stack trace, actor, returned term or module name reaches the client, a raise is a failed result, `error_handler` and `show_raised_errors?` on `kotlin_rpc`, and `AshRpcError` decodes `field`, `errorId` and typed `vars`. Slice 1 of #121 (#28, #61) |
| 2026-09-27 | A field, argument or union member typed as a resource no `kotlin_rpc` block publishes is `JsonElement`, not a class the file never declares; a generic action may return such a resource as raw JSON; a class is named by its `type_name` everywhere; a non-scalar identity value is pinned as refused. Slice 3 of #113 (#91, #92, #29) |
| 2026-09-28 | `mix ash_kotlin_multiplatform.upgrade`, the library's first upgrade task; prints each breaking release's notice straight to the shell, starting with the #123 error-format break. Slice 2 of #121 (#124) |
| 2026-09-28 | Error response keys follow `output_field_formatter`, matching `data`'s keys, at every depth in `vars` and `details`; `AshRpcError` gets `@SerialName` on `shortMessage`/`errorId` under `:snake_case`. Slice 2 of #121 (#57) |
| 2026-09-29 | `mix ash_kotlin_multiplatform.codegen --check`/`--dry-run`, and `AshKotlinMultiplatform.Rpc.codegen/1` so `mix ash.codegen` reaches this extension. Slice 1 of #129 (#26) |
| 2026-12-23 | 0.3.0, the last version on `ash_introspection`: Ash 3.42.1, Elixir 1.17 and `ash_introspection` 0.7.0 (#150) |
| 2026-12-23 | The generated Kotlin sends exact client names and asks for the public fields by default; unions and tuples decode (#151) |

## In progress

| Issue | What | State |
| ----- | ---- | ----- |
| #144 | Answer requests through `ash_rpc` and retire `ash_introspection`: the server (#152), a channel function per action and 0.4.0 (#153) | The generated client sends exact names (#151) |
| #27 | Delete dead code and the DSL options that do nothing | `Codegen.TypeDiscovery` deleted; `Rpc.Hooks` and the other items in the issue remain |

## Next

Ordered by what unblocks the most.

| Issue | What | Why now |
| ----- | ---- | ------- |
| #65, #53 | Typed `filter` and `page` in the request config | The response is typed now; the request still takes untyped maps, so `FilterTypes` is dead code |
| #48, #53 | The runner mangles unconstrained map keys on the way IN; FilterTypes emits unpublished resources | #71 fixed the output half: an untyped map's keys now survive as written, but `Runner` parses `input` before it knows a field's type, so a key sent as `createdBy` is still stored as `created_by` |
| #35 | The channel client is static and cannot send most params | Blocks any per-action channel work |
| #31 | Decide the fate of the half-built Swift generator | It is generated and never compiled |

## Decided against

Nothing yet. When something is refused, record it here with the reason, so
the next reader does not re-propose it.
