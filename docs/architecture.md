<!--
SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors

SPDX-License-Identifier: MIT
-->

# Architecture

How an Ash resource becomes a Kotlin or Swift client, and what runs when
that client makes a call. Drawn on 2026-09-09 from the modules that exist in
`lib/`, not from the README, as the source of truth issue #49 asked for.
Read [PROJECT.md](PROJECT.md) first for what the library is. Update the
diagram in the same PR as any change that adds, removes or re-points a
module.

## 1. Context

Two audiences, one shared Ash domain. A developer runs a mix task to write
the client; a mobile app then calls the server the library also provides.

```mermaid
C4Context
    Person(dev, "Elixir developer", "Runs the codegen task, checks the output in")
    Person(mobile, "Mobile developer", "Consumes AshRpc.kt / AshRpc.swift")

    System(akm, "ash_kotlin_multiplatform", "Reads Ash resources; writes a Kotlin and a Swift client; serves the RPC requests that client makes")

    System_Ext(host, "Host Phoenix app", "Owns the Ash domain, the router, the endpoint and any channel modules")
    System_Ext(ash, "Ash + AshIntrospection", "Resource introspection, the shared RPC pipeline, field formatting")
    System_Ext(app, "Android / iOS app", "Ktor or URLSession over HTTP and WebSocket")

    Rel(dev, akm, "mix ash_kotlin_multiplatform.codegen")
    Rel(akm, ash, "Ash.Info.domains/1, Spark DSL introspection")
    Rel(akm, host, "Extensions on domains and resources; a controller to forward to")
    Rel(mobile, app, "Builds against the generated client")
    Rel(app, host, "POST /rpc/run, WebSocket /socket")
    Rel(host, akm, "Phoenix.Controller delegation")
```

## 2. Containers

The library is one OTP application with two halves that never call each
other. The write half runs at development time and produces text. The serve
half runs at request time inside the host's Phoenix app. They meet only in
the wire contract the generated client encodes.

```mermaid
C4Container
    System_Boundary(akm, "ash_kotlin_multiplatform") {
        Container(tasks, "Mix tasks", "Elixir", "codegen, swift_codegen; writes one file each")
        Container(kgen, "Kotlin generator", "Elixir", "AshKotlinMultiplatform.Rpc.Codegen and its type/function generators")
        Container(sgen, "Swift generator", "Elixir", "AshKotlinMultiplatform.Swift.Codegen; a partial parallel of the Kotlin one")
        Container(dsl, "DSL extensions", "Spark", "AshKotlinMultiplatform.Resource on resources, .Rpc on domains, plus four verifiers")
        Container(man, "Manifest module", "Spark DSL", "AshKotlinMultiplatform.Manifest; the consumer declares one. Two transformers build, decorate and persist one Ash.Info.Manifest at compile time")
        Container(serve, "RPC server half", "Elixir", "Phoenix.Controller, Rpc.Runner, Rpc.KeyNames, Rpc.Pipeline, Rpc.Hooks")
    }

    Container_Ext(gate, "Kotlin compile and round-trip gate", "Gradle + Kotlin 2.4.20", "test/fixtures/kotlin_compile; compiles the emitted Kotlin in CI, then decodes real Runner responses with it")
    System_Ext(ash, "Ash + AshIntrospection", "")
    System_Ext(client, "Generated client", "Kotlin / Swift", "AshRpc.kt, AshRpc.swift")

    Rel(tasks, kgen, "generate_kotlin_code/2")
    Rel(tasks, sgen, "generate_swift_code/2")
    Rel(man, dsl, "reads every domain's kotlin_rpc block")
    Rel(man, ash, "Ash.Info.Manifest.Generator.generate/1, then AshIntrospection.Manifest.Decorator.decorate/3")
    Rel(kgen, dsl, "reads rpc_actions, type_name, field_names, argument_names")
    Rel(sgen, dsl, "reads the same DSL")
    Rel(kgen, man, "Manifest.embedded_resources/1; raises without config :manifest")
    Rel(sgen, man, "the same list")
    Rel(kgen, client, "writes AshRpc.kt")
    Rel(sgen, client, "writes AshRpc.swift")
    Rel(gate, kgen, "compiles what it emits, one subproject per datetime_library")
    Rel(gate, serve, "decodes real Runner responses with the generated classes")
    Rel(client, serve, "POST /rpc/run, /rpc/validate")
    Rel(serve, ash, "Ash action through the shared pipeline")
```

The gate is drawn because it is the only thing in the repository that checks
the product. Everything else asserts on strings. It has two halves and they
catch different defects: `gradle compileKotlin` catches Kotlin that does not
compile, and `gradle run` catches Kotlin that compiles and then throws or
reads `null` at decode time (#24, #51, #54). A compiler has no opinion about
what a server actually sends, so the second half decodes responses
`Rpc.Runner` produced.

## 3. Component: the Kotlin generator

`Rpc.Codegen.generate_kotlin_code/2` is the only entry point. It collects
config, runs the verifiers, checks every section's declarations for a name
two sources agree on, then concatenates section generators in a fixed order
and joins them into one file. Every generator returns a string; none of them
share state, except the check itself, which is the one fact that has to see
every section at once (#33).

```mermaid
flowchart TD
    task["Mix.Tasks.AshKotlinMultiplatform.Codegen"] --> cg["Rpc.Codegen.generate_kotlin_code/2"]

    cg --> coll["Rpc.Codegen.RpcConfigCollector<br/>reads Rpc.Info off each domain"]
    cg --> emb["Manifest.embedded_resources/1<br/>kind: :embedded_resource<br/>from the persisted manifest.types"]
    cg --> pub["Manifest.published_resources/1<br/>persisted rpc_resources + embedded"]
    cg --> vc["VerifierChecker<br/>VerifyIdentities (identities and get_by),<br/>VerifyActionTypes,<br/>VerifyFieldNames, VerifyUniqueTypeNames"]
    vc --> decl["Rpc.Codegen.declaration_fragments/2<br/>every section's {source, fragment} pairs,<br/>plus KotlinStatic.reserved_top_level_names/1"]
    decl --> chk["Codegen.Declarations.check/1<br/>a name declared twice returns an error<br/>naming the identifier and both sources"]
    chk -->|"error"| fail["task prints both sources,<br/>exits 1, writes nothing"]

    coll --> tuples["{resource, action, rpc_action}"]

    tuples --> static["KotlinStatic<br/>imports, type aliases, AshMoney,<br/>the shared ashRpcJson,<br/>HttpClient factory, AshRpcError, RpcResult&lt;T&gt;"]
    tuples --> schemas["Codegen.ResourceSchemas.generate_all_schemas/2<br/>data classes, enums (TypeName+Attr),<br/>sealed unions (TypeName+Attr+Union), embedded"]
    emb --> schemas
    tuples --> types["TypeGenerators.*<br/>InputTypes, MetadataTypes (+ AshMetadata&lt;T, M&gt;),<br/>PaginationTypes (AshPage&lt;T&gt;)"]
    tuples --> filters["Codegen.FilterTypes<br/>Codegen.TypedQueries"]
    tuples --> fns["FunctionGenerators.HttpRenderer<br/>+ FunctionCore, ConfigBuilder,<br/>PayloadBuilder"]
    pub -->|"emitted"| fns
    tuples --> chan["Rpc.Codegen.PhoenixChannel<br/>PhoenixSerializer, PhoenixSocket,<br/>PhoenixChannel, AshRpcChannel"]

    schemas --> tm["Codegen.TypeMapper"]
    types --> tm
    filters --> tm

    chk -->|":ok"| static
    pub -->|"a :struct names a class<br/>only for these"| tm

    static --> out["AshRpc.kt"]
    schemas --> out
    types --> out
    filters --> out
    fns --> out
    chan --> out

    classDef good fill:#edf6f0,stroke:#1f6b3a,stroke-width:2px,color:#1c1c1a
    class decl,chk,fail good
```

Legend: green = added by #33.

`Declarations.check/1` scans the *rendered Kotlin*, not a second list of
naming rules, so it cannot drift from what a generator actually emits.
`declaration_fragments/2` calls the exact same per-item generator function
each section already calls for the real output. `ResourceSchemas` is the one
exception carrying real behaviour: since #33, `generate_all_schemas/2` keeps
every enum and union `collect_types/1` finds, including a same-named
duplicate — a genuine clash now reaches `check/1` instead of the
`Enum.uniq_by/2` that used to silently drop it.
`KotlinStatic.reserved_top_level_names/1` folds in one more source: a
generated class shadowing a name this library's own static code
references unqualified from a star import (`Json`, `Serializable`,
`SerialName`, `Contextual`, `HttpClient`, `ContentType`,
`ContentNegotiation`) — Kotlin resolves a local declaration over a star
import with no ambiguity error, so every bare use of the shadowed name
silently binds to the wrong class instead of failing to compile.

`ResourceSchemas` finds no embedded resource itself. `Rpc.Codegen` passes it
`Manifest.embedded_resources/1`, every `kind: :embedded_resource` entry in the
persisted manifest's `types`, sorted by module. Ash's reachability walk (the
traversal that fills `manifest.types`) follows nested embedded resources,
union members, action arguments and returns, calculations, relationships to
unpublished resources, and a `first` or `list` aggregate's embedded type. The
one-level attribute walk it replaced found only the first level, and the
generated Kotlin named classes it never declared (#84). The aggregate route
needs ash 3.33.6 or later (ash-project/ash#2950); the floor in `mix.exs` is
above it, so `Test.PrivateMeta` gets a class (#100). Enum and sealed classes are
still collected live, from the public attributes of the RPC resources and of
those embedded resources. `Swift.Codegen` reads the same list.

`HttpRenderer` and `FunctionCore` are drawn in one box, but the arrow that
matters runs between them: `FunctionCore.determine_return_type/1` names the
`T` in the `RpcResult<T>` the function returns, and `HttpRenderer` prints it
into the signature. Ktor resolves `.body()` from that declared type, so this
one string is what makes a response decode into a resource class rather than
a `JsonElement` (#22).

A generic action's `T` is the resource the action returns, not the one that
owns it (#87). `Resource.Info.returned_resource/1` classifies the return: it
unwraps arrays and NewTypes and takes a bare resource module or a `:struct`
whose `instance_of` is a resource. `FunctionCore` names that class only when
it is in
`emitted`, which `Rpc.Codegen` takes from `Manifest.published_resources/1`
(the `kotlin_rpc` resources `BuildManifest` persists, plus
`Manifest.embedded_resources/1`) and passes through
`HttpRenderer.render_execution_function/5`. Anything else is `JsonElement`.

`TypeMapper` reads the same function for a `:struct` whose `instance_of` is a
module: it names the class only for a resource in that list, and
`JsonElement` otherwise, so a field, an argument and a union member typed as an
unpublished resource compile (#91). Every generator names a resource's class
through `Resource.Info.kotlin_multiplatform_type_name!/1`, the `type_name` or
else the module's last segment.

`TypeMapper` and `KotlinStatic` are a pair wherever the mapper names a class
rather than a built-in. `AshMoney.Types.Money` maps to `AshMoney`, and
`KotlinStatic.generate_money_type/0` declares that class in every generated
file — a field typed `AshMoney` in a file that declares none does not compile
(#30). `Ash.Type.Vector`, `AshPostgres.Ltree` and `AshDoubleEntry.ULID` need no
declaration: they map to `List<Double>`, `List<String>` and `String`.

Every name the generated client sends or reads comes from
`Codegen.ClientNames`, which reads the names `ash_rpc` wrote into the persisted
manifest: a field's, a relationship's and an action input's (#151). The server
will match a request against the same manifest, so the two cannot spell a name
differently. `Codegen.DefaultFields` walks that manifest once more for the list
a config's `fields` starts with: every public attribute of what the action
returns, with a selection inside each embedded resource, struct, typed map and
union. It leaves out relationships, calculations and aggregates, and stops at a
type that contains itself.

A union reaches the client as an object with one key, `{"note": {...}}`, so the
sealed class `ResourceSchemas` writes carries its own serializer. The
`type` key kotlinx-serialization looks for is never sent.

`ConfigBuilder.get_action_context/3` turns the `rpc_action` options into the
context that both `ConfigBuilder` and `PayloadBuilder` read, and the two have
to agree key for key (#25). `get_by` adds a `@Serializable` lookup class —
`FetchAuthorGetBy` for the test domain's `rpc_action :fetch_author` — and a
matching `getBy` line in the payload. `supports_filtering` and
`supports_sorting` are separate context keys, so `enable_filter? false` leaves
`sort` alone. When the two builders disagreed, the emitted Kotlin referenced a
property that was never declared, which is why
`test/ash_kotlin_multiplatform/rpc/codegen/rpc_action_options_codegen_test.exs`
asserts the config class and the payload together.

`VerifyIdentities` checks both ways an `rpc_action` can name a record. On an
update or destroy, every entry in `identities` must be `:_primary_key` or an
identity on the resource; on a read, every field in `get_by` must be a public
attribute, because `ConfigBuilder` takes the lookup class's Kotlin type from
that attribute. Before #25 the DSL had no way to set `identities`, so the
verifier could never fail.

It also refuses `get_by`, `get?`, `not_found_error?`, `enable_filter?` and
`enable_sort?` on anything that is not a read (#69, #79): each is documented
"Read actions only", and nothing downstream reads any of them on a create,
update, destroy or generic action, so a value set there did nothing.

Two things about `PhoenixChannel` that the box does not show. It is
**static**: it takes no resource and no action, so the same text is emitted
for every application, which is issue #35. And it is the only generated code
that owns a wire format of its own rather than delegating to
kotlinx.serialization — see the decision on the v2 serializer.

## 4. Component: the request path

The generated Kotlin has two ways to reach an Ash action, and they converge.
The channel leg is only half in this repository: the library generates the
client but ships no `Phoenix.Channel` module, so the host writes the
`handle_in` that calls `Rpc.Runner`.

```mermaid
sequenceDiagram
    participant App as Android app
    participant Ctl as Phoenix.Controller
    participant Ch as Host channel module
    participant Run as Rpc.Runner
    participant Man as Manifest module
    participant Pipe as Rpc.Pipeline
    participant RI as AshIntrospection.ResourceInfo
    participant Ash as Ash domain

    App->>Ctl: POST /rpc/run {action, input, fields, getBy}
    Ctl->>Run: run_action(otp_app, params, actor:, tenant:)
    Run->>Man: rpc_action_lookup()[action]
    Man-->>Run: entrypoint — resource, domain, rpc_action
    Run->>Pipe: request_config(rpc_action)
    Pipe-->>Run: build_config plus :manifest and :manifest_namespace
    Note over Run: rpc_action options, before the pipeline (issue 25) —<br/>refuse a filter or sort the DSL switched off,<br/>require exactly the configured getBy fields,<br/>set the Ash action's get? from get? or get_by
    Run->>RI: action/3, attribute/3, public_attributes/2
    RI-->>Run: from the decoration, live only for a resource<br/>the manifest does not carry
    Note over Run: Rpc.KeyNames parses input keys —<br/>an argument_names or field_names override names its input,<br/>and wins over the raw name in the same request (issue 23)
    Run->>Pipe: parse_request, execute, process_result
    Pipe->>Ash: Ash.read_one when get?, else Ash.read / create / update / destroy
    Ash-->>Pipe: records
    Pipe-->>Run: field-selected map, values still internal
    Run->>Pipe: format_data(processed, request)
    Note over Pipe: Stage 4 formats by Ash type, not by name alone —<br/>a vector becomes a list of floats, an untyped map's<br/>keys survive as written, a field_names override wins
    Pipe-->>Run: payload with client field names and wire values
    Run-->>Ctl: %{success: true, data: ...}
    Ctl-->>App: JSON

    Note over App,Ch: The channel leg. The host owns the channel module.
    App->>Ch: push "rpc" (text) or a binary frame
    Ch->>Run: run_action/3
    Run-->>Ch: result map
    Ch-->>App: phx_reply
```

The action name is resolved against the manifest's `:rpc_action_lookup`, not
by scanning `Ash.Info.domains/1`. Both are built from the same `kotlin_rpc`
blocks, so they agree while the manifest is current; when they disagree the
manifest is what code generation emitted, so it is what the client was built
against. `otp_app` therefore selects nothing any more —
`config :ash_kotlin_multiplatform, manifest:` names one module for the library
and that module names its own otp_app.

The two parameter checks in the note run in `Rpc.Runner.build_request/9`,
before anything reaches the shared core, and each answers with an ordinary
error response rather than a raise. The third is applied a level up, in
`Rpc.Runner.execute_action/7`, and it works differently: a DSL-level `get?`
reaches the core as the *Ash* action's own `get?` field, because
`AshIntrospection.Rpc.Pipeline.execute_read_action/3` branches on that to pick
`Ash.read_one/1` over `Ash.read/1` and builds the query from `action.name`.
Overriding that one field selects the single-record path and nothing else.

Every failure, at any stage, becomes a response in
`Rpc.Runner.error_response/2`. Request-shape reasons (`action_not_found`, the
getBy and identity checks, field selection) are worded by
`AshIntrospection.Rpc.ErrorBuilder`; `filter_not_supported`,
`sort_not_supported` and `unsupported` are worded locally, because the core
has no such reasons. Everything else, including a raise that
`execute_action/7` and `validate_changeset/7` rescue, goes through
`AshIntrospection.Rpc.Errors.to_errors/6`, which runs the resource's
`handle_rpc_error/2`, then the domain's `kotlin_rpc` `error_handler`, and
reads `show_raised_errors?` from the same section (`rpc_dsl_section:
:kotlin_rpc` in `Rpc.Pipeline.build_config/0`). A request error takes the same
route, wrapped in `Rpc.RequestError`, a Splode error of class `:invalid` whose
`AshIntrospection.Rpc.Error` impl returns the worded map, so both handlers see
it. A throw or an exit is caught next to each rescue.

Logging is decided before the handlers run: an error the protocol words as
`unknown_error` is logged with its original text and stacktrace, and one with
no impl is left to the core, which logs it. If shaping the errors raises (a
handler returning a string), `client_errors/2` answers a static
`internal_error` that runs no handler.

Once `Pipeline.execute_ash_action/1` has returned, a failure in
`Runner.send_result/3` answers `result_unavailable`; so does
`AshKotlinMultiplatform.Phoenix.Controller`'s `send_json/3` when the encoder
refuses the result.

A request with no `fields` gets a default template from
`Rpc.Runner.select_fields/4`: the public attributes of the resource the action
produces. For a generic action that is `Resource.Info.returned_resource/1`,
the same function codegen names the Kotlin class from, so the response carries
the fields of the class the client decodes into (#88). A generic action
returning a map, struct, keyword list or tuple with declared `fields` gets
those fields (#88, #95). A union return gets an EMPTY template, because which
member is active is decided at result time by `%Ash.Union{type:}`: the shared
pipeline reads an empty template as the active member's declared fields, so
each member gets the same default its own type would (#96). Any other return
keeps the owner's attributes, which the shared pipeline ignores for an untyped
map and a scalar.

### Two config builders, and why they cannot be one

`Rpc.Pipeline.build_config/1` is the per-action half of the pipeline config,
and `not_found_error?` is the only key that varies by action. `build_config/0`
used to read that key from
`AshKotlinMultiplatform.warn_on_missing_rpc_config?/0`, a codegen-time warning
switch, so a project that silenced codegen warnings also turned every
not-found into a successful `null`. The error builder still calls
`build_config/0`; it does not read the key.

`request_config/0` and `request_config/1` are those two plus `:manifest` and
`:manifest_namespace`, and every request entry point takes one of them:

| Caller | Config | What reads the manifest |
| ------ | ------ | ----------------------- |
| `Runner.execute_action/7` | `request_config/1` | `ResourceInfo.action/3` for the Ash action |
| `Runner.field_selector_config/1` | the same map | `FieldSelector.process/4` field classification |
| `Pipeline.execute_ash_action/1` | `request_config/1` | `primary_key`, `identity_keys`, bulk strategy |
| `Pipeline.process_result/2` | `request_config/0` | stage 3 per-field `attribute/3` |
| `Pipeline.format_data/2` | `request_config/0` | stage 4 `ValueFormatter` typing |
| `Manifest.Transformers.DecorateManifest` | `build_config/0` | nothing — it is building the decoration |

The last row is the reason for the split. The decorator calls
`build_config/0` while the manifest module is still compiling
(`decorate_manifest.ex:66`), so a `:manifest` key there would ask the module
being compiled for its own persisted state. A `request_config` that merged
into `build_config` would put that key in front of the decorator.

Both manifest keys are required together. `AshIntrospection.ResourceInfo`
looks the decoration up under `:manifest_namespace`, defaulting to
`:ash_introspection`; this library decorates under
`:ash_kotlin_multiplatform`, so a config carrying the manifest and not the
namespace finds nothing and reads live. That was the bug `ash_introspection`
0.5.3 fixed in its own two mid-request config rebuilds.

The manifest goes over bare, as the persisted `%Ash.Info.Manifest{}`, and each
stage prepares it with `ResourceInfo.normalize_config/1`. Four prepares per
request, measured at 250 ns each on this repo's test manifest (7 resources, 11
types) — about 1 us against a 41 us request. See
[decisions.md](decisions.md) for why a prepared `Source` is not persisted
instead.

## 5. The compile-time manifest pass

Added by issue #73, stage 3 of five in `ash_introspection#23`. It runs once,
when the consumer's manifest module compiles, and it is the only place this
library is meant to introspect a resource. Both code generators read its
embedded-resource types since #84, so code generation raises when
`config :ash_kotlin_multiplatform, :manifest` is unset. Since stage 5a's PR 4
the request path reads it too, through `Rpc.Pipeline.request_config/0` — so
this pass is now the only place the library introspects a resource for a
request as well as for codegen. Since `ash_introspection` 0.6.0, taken here
in stage 5a's PR 8, the core's four request entry points REQUIRE it: a config
with no `:manifest`, and a resource the manifest carries that the decorator
skipped, both raise `AshIntrospection.ManifestError` where they used to fall
back to live `Ash.Resource.Info` and say nothing. That closes stage 5a.

```mermaid
sequenceDiagram
    participant Mix as mix compile
    participant MM as MyApp.AkmManifest
    participant B as Transformers.BuildManifest
    participant E as Manifest.Entrypoints
    participant G as Ash.Info.Manifest.Generator
    participant D as AshIntrospection.Manifest.Decorator
    participant S as Spark persisted state

    Mix->>MM: compile the module
    Note over MM: handle_opts/1 injects the compile edges —<br/>Application.compile_env(otp_app, :ash_domains, [])<br/>and one Domain.module_info(:md5) per domain
    MM->>B: transformers run, BuildManifest last but one
    B->>E: action_entrypoints(domains, rpc_resources)
    E-->>B: one entry per rpc_action and per typed_query,<br/>each carrying its rpc_action or typed_query and its domain
    B->>B: Code.ensure_compiled! every resource of every domain
    B->>G: generate(otp_app:, action_entrypoints:, include_private_relationships?: true)
    G-->>B: undecorated %Ash.Info.Manifest{}
    B->>B: Code.ensure_compiled! every module the manifest names
    B->>S: persist :undecorated_manifest and :manifest
    B->>D: DecorateManifest runs next
    D->>D: decorate(manifest, :ash_kotlin_multiplatform, Rpc.Pipeline.build_config())
    D->>D: AshRpc.Manifest.Decorator.decorate(manifest, Rpc.MappingSource)<br/>adds the client names code generation reads (issue 151)
    D->>S: persist the decorated :manifest,<br/>:rpc_action_lookup and :typed_query_lookup
```

### Why every domain resource compiles first

Ash's reachability walk skips a resource that is not loaded yet, and drops
every type reached only through it. `BuildManifest` used to compile only the
`kotlin_rpc` resources before generating. Under parallel compilation, editing
`test/support/resources/vault_seal.ex` or `secret_note.ex` then dropped the
edited type from `manifest.types` in 6 of 6 edits. Each is reached only
through a resource no `kotlin_rpc` block names: `Test.Vault` and
`Test.Secret`. Compiling every resource of every domain first kept the type in
6 of 6 edits (#84). The race does not reproduce inside ExUnit, so
`build_manifest_test.exs` pins the pre-compile list instead.

### Why the compile edges are there

`BuildManifest` finds its domains through `Ash.Info.domains/1`, inside a
transformer, where Elixir's dependency tracker cannot see it. Without explicit
edges, editing a resource recompiles the resource and its domain and leaves the
manifest module alone — and a stale manifest raises nothing. Both edges are
measured rather than assumed, by
`AshKotlinMultiplatform.Manifest.CompileEdgesTest`:

| Edge | Mechanism | Proof |
| ---- | --------- | ----- |
| resource to domain to manifest | `Domain.module_info(:md5)`, a static remote call | `mix xref graph --label compile` shows `todo.ex` to `test_domain.ex (compile)` to `test_manifest.ex (compile)` |
| config to manifest | `Application.compile_env/3` | the source record in `_build/test/lib/ash_kotlin_multiplatform/.mix/compile.elixir` carries `{:ash_kotlin_multiplatform, [:ash_domains], {:ok, [...]}}` |

The middle link of the first row is Ash's, not this library's, so the test
asserts it directly and fails with the instruction to inject a per-resource
edge if Ash ever drops it. No per-resource edge is needed today.

### Why the lookups are not keyed by resource and action

One Ash action can back several client-facing operations —
`rpc_action :list_todos, :read` and `rpc_action :get_todo, :read` are both in
`AshKotlinMultiplatform.Rpc`'s own moduledoc. The generator preserves the
duplicate entrypoints, so `{resource, action}` is not unique here.
`:rpc_action_lookup` and `:typed_query_lookup` are therefore keyed off
`entrypoint.config`, which is the only place a client-facing name exists. See
[decisions.md](decisions.md).

## 6. The Phoenix channel wire format

The generated channel client speaks Phoenix's **v2** serializer,
`Phoenix.Socket.V2.JSONSerializer`, selected by the `vsn=2.0.0` query
parameter the socket appends on connect. The negotiation is in
`deps/phoenix/lib/phoenix/socket.ex:499` and the serializer list in
`deps/phoenix/lib/phoenix/transports/websocket.ex:29`. Absent a `vsn`,
Phoenix falls back to v1, which has no binary branch at all — that is what
the client did before #49, unmarked.

Text frames are a five-element JSON array, not an object:

```
[join_ref, ref, topic, event, payload]
```

Binary frames are length-prefixed, and the layout differs by direction and
kind. Every length is one unsigned byte, so each of those strings is capped
at 255 bytes.

| Direction | Kind | Header bytes | Fields after the header |
| --------- | ---- | ------------ | ----------------------- |
| Client to server | `0` push | `0`, joinRefLen, refLen, topicLen, eventLen | joinRef, ref, topic, event, data |
| Server to client | `0` push | `0`, joinRefLen, topicLen, eventLen | joinRef, topic, event, data (no ref) |
| Server to client | `1` reply | `1`, joinRefLen, refLen, topicLen, statusLen | joinRef, ref, topic, status, data |
| Server to client | `2` broadcast | `2`, topicLen, eventLen | topic, event, data (no refs) |

The outgoing push carries a ref and the incoming push does not, and a reply
puts its status where a push puts its event name. A client that reuses one
layout for both directions misreads every field, and the result is frames
the server drops in silence.

Both directions are emitted by `Rpc.Codegen.PhoenixChannel` as the generated
`PhoenixSerializer` object. The Elixir half of the contract is asserted byte
for byte in
`test/ash_kotlin_multiplatform/rpc/codegen/phoenix_channel_test.exs`,
against the same `Phoenix.Socket.V2.JSONSerializer` that will decode the
frames.

