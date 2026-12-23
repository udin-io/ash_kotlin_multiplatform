# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.4.0] - 2026-12-24

**Generate the Kotlin again, and ship the server and the app together.** An app
built with an older version cannot talk to this server: the server matches every
name exactly, and answers in a different shape. The README's "From 0.3 to 0.4"
lists what to change.

An app that ships the generated Swift, or that also uses `ash_typescript` 0.20.1,
stays on 0.3.0 for now.

### Added

- **Every action works over a Phoenix channel (#153, closes #35).**
  `createNote(channel, config)` takes the config of `createNote(client, config)`
  and returns the same type. Before, a channel could not update or delete a
  record, or filter, sort or page a list.
- `use AshKotlinMultiplatform.Phoenix.Channel, otp_app: :my_app` answers those
  requests on the server (#153). It refuses a request when nobody is logged in,
  takes the user and the tenant from the socket only, and keeps the channel
  running when an action raises, exits or returns what cannot be encoded.

### Changed

- **Breaking: `ash_rpc` 0.3 answers every request, and `ash_introspection` is no
  longer a dependency (#152).** The app needs Elixir 1.18. Your controller, its
  overrides and `Rpc.Runner.run_action/3` keep their names. Policies, field
  policies and the tenant work as before, and the server still ignores a tenant
  the client sends.
- **Breaking: the client and the server use one spelling for each name (#151,
  #152).** The generated Kotlin sends every input, filter and `getBy` field under
  its client name: `startsOn`, never `starts_on`. The server refuses any other
  spelling, the old Elixir name included.
- **Breaking: every request names its `fields` (#151, #152).** A config's
  `fields` starts as the public attributes of what the action returns, and each
  embedded resource, struct, typed map and union in it gets its own selection.
  Pass your own list to ask for less. The server refuses a read
  without `fields`, and answers a write without them with an empty `data`. It used
  to choose the fields itself.
- **Breaking: a write's metadata arrives beside `data` (#152).** `createNote`
  returns `RpcResult<Note>`, not `RpcResult<AshMetadata<Note, ...>>`. Read the
  metadata with `result.metadataAs<CreateNoteMetadata>()`. Its keys are client
  names now. A `metadataFields` entry the action does not expose is an error.
- **Breaking: error types and words change (#152).** An unknown input is
  `unknown_input`, and an unknown field, filter or sort is `unknown_field`.
  A raise is `internal_error` with an `errorId`, and a missing tenant is
  `tenant_required`. `message` holds places such as `%{field}`, and the generated
  `AshRpcError.message` fills them in from `vars`. `AshRpcError.field` is gone;
  read `fields`.
- **Breaking: a union is sent as an object that names its member (#152).**
  `{"note": {"body": "Hi"}}`, in an input as in a response. The generated union
  class writes it.
- **Breaking: a validation answers `success`, with no `valid` key (#152).** The
  generated `ValidationResult` reads it. Every action can be validated now, not
  only a create or an update. A validation checks the input, not who may run the
  action.
- **Breaking: a tuple attribute is a `Map<String, JsonElement>` (#151).** The
  server sends `{"x": 1, "y": 2}`, and the `List<JsonElement>` we generated
  could not decode it.
- **Breaking: more mistakes stop the compile (#151).** The manifest refuses two
  inputs or fields with one client name, a `:struct` that names neither a
  resource nor its `fields`, a custom type stored as a map that declares no
  fields, and an `rpc_action` on a resource without
  `extensions: [AshKotlinMultiplatform.Resource]`. Each message names what is
  wrong.
- `output_field_formatter` is fixed when the app compiles (#151). Set it in
  `config.exs`, not in `runtime.exs`. It names requests as well as responses.
- A mistake in the request itself (an unknown field, input or action, or a missing
  `fields`) no longer passes through `error_handler` or a resource's
  `handle_rpc_error/2` (#152). An unknown filter or sort still does. An exception
  that escapes the action does not, so `show_raised_errors?` does not change its
  answer.
- A sort through a relationship (`"author.name"`) is refused, and so is a filter
  through a relationship to a resource no `kotlin_rpc` block names (#152). An
  `identity` sent to a read is ignored; it was refused before.
- A type that only a private relationship reaches gets no generated class
  (#152). No request could return it.

### Deprecated

- `AshRpcChannel.call` (#153). Call the action's own function. It goes away in
  0.5.0.

### Removed

- The `input_field_formatter` setting (#152). `output_field_formatter` names both
  directions.
- The `rpc_action_before_request_hook` and `rpc_action_after_request_hook`
  settings, with the Kotlin types they generated (#152, part of #27). Nothing
  called them.
- The `field_names_callback` setting (#152). A type's own names come from
  `interop_field_names/0`.
- `AshKotlinMultiplatform.Rpc.Pipeline`, `Rpc.KeyNames`, `Rpc.RequestError` and
  `Rpc.Hooks` (#152). They were internal.
- `AshKotlinMultiplatform.Resource.Info.client_argument_name/3` (#151),
  `original_argument_name/3`, `get_original_field_name/2` and
  `kotlin_field_names/1` (#152). The manifest holds each name.
- The generated `AshMetadata` class (#152).

### Fixed

- A list or a map in the input of `AshRpcChannel.call`, or in a channel's join
  parameters, arrives as a list or a map (#153). It arrived as text.
- Requests sent at the same time over one `PhoenixSocket` each get their own answer
  (#153). Two could share a number, and one of them then timed out.
- `PhoenixSocket` escapes its parameters in the URL (#153), so a token may hold
  `&`, `+` or a space.
- A key in a free-form map is stored as the app sent it: `createdBy` stays
  `createdBy` (#76). It was stored as `created_by`.
- A `getBy` read works when `output_field_formatter` is `:snake_case` or
  `:pascal_case` (#152). The client sent `getBy` whatever the setting said.
- A generated union class decodes what the server sends, `{"note": {...}}`, and
  sends the same shape back (#151). It looked for a `type` key before and threw.
- The generated filter type of a renamed relationship uses the new name (#151).

## [0.3.0] - 2026-12-23

This is a **breaking** release, and the last one on `ash_introspection`. An app
now needs Ash 3.42.1 and Elixir 1.17 or later. Error types and some generated
class names change (below), so generate the client again. After moving to it, run
`mix ash_kotlin_multiplatform.upgrade <old> <new>` to see what changed —
`mix igniter.upgrade` alone will not always show it.

### Changed

- **Breaking: the floors move to Ash 3.42.1 and Elixir 1.17 (#150).** Ash below
  3.42.1 has published security advisories, and that release needs Elixir 1.17.
  `ash_phoenix` 2.3.27, `phoenix` 1.8.19, `plug` 1.21.0 and `mint` 1.12.1 are
  the new floors: each is the version we test on, with no advisory. Ash 3.42 brings Ecto 3.15, whose
  `validate_length` counts codepoints. This library validates nothing through
  Ecto; check your own changesets.
- **Breaking: `ash_introspection` moves to `~> 0.7` (#150).** A client meets
  these changes:
  - A `filter`, `sort` or `page` the action cannot use is refused with
    `filter_not_supported`, `sort_not_supported` or `pagination_not_supported`.
    The server ignored it before. A generated client never sends one.
  - An update or destroy of a record the actor's policies hide is `forbidden`.
    A destroy of a record that does not exist is `not_found`. Such a destroy
    succeeded before, with no data.
  - A relationship inside `fields` takes its own `filter`, `sort` and `page`:
    `{"books": {"fields": ["title"], "sort": "title"}}`. `enable_filter? false`
    and `enable_sort? false` refuse those too.
  - A `first` or `list` aggregate over an embedded resource or a union needs a
    field list.
  - `not_found`, a bad page option and a bad keyset send fixed texts.
- **Breaking: error `type` and `shortMessage` values follow the shared core
  (#28).** Every failure now goes through `ash_introspection`'s error protocol,
  the same one the TypeScript client reads. An app matching on the old values
  stops matching:

  | Failure | Before | Now |
  | ------- | ------ | --- |
  | attribute fails a constraint | `validation_error` / "Validation failed" | `invalid_attribute` / "Invalid attribute" |
  | required attribute missing | `validation_error` / "Validation failed" | `required` / "Required field" |
  | policy refuses | `forbidden` / "Access denied" | `forbidden` / "Forbidden" |
  | action returns an error term or string, or raises | `validation_error`, or HTTP 500 | `unknown_error` / "Unknown error", "Something went wrong" |
  | unknown input key | `validation_error` | `no_such_input` / "Unknown input", naming the key |
  | unknown filter field or sort field | `validation_error` | `no_such_field` / "Unknown field", naming the field |
  | unknown filter operator | `validation_error` | `no_such_filter_predicate` / "Unknown filter operator", naming the operator |
  | unknown action, missing parameter, identity checks | this library's wording | the core's wording, plus `details.suggestion` |
  | the action ran but its result cannot be formatted or encoded | `unknown_error`, or HTTP 500 | `result_unavailable` / "Result unavailable", with `errorId` |
  | `fields` sent as a string | `field_validation_error` | `invalid_fields_type` |

  `message` stays finished text. Each error also carries `vars`, `fields`,
  `path`, `details` and, for `internal_error`, `errorId`. `field` repeats the
  first of `fields`.

- **Breaking: error keys follow `output_field_formatter` (#57).** A success
  response's `data` keys already did; an error's did not, so an app on
  `:snake_case` got one casing in `data` and another in `errors`. An app
  already running `:snake_case` regenerates its client and gets the
  right-hand column below, on every error, in this release — the fix this
  ticket exists for. An app on the default `:camel_case` sees no change.

  | Failure | Before | Now |
  | ------- | ------ | --- |
  | error keys, under `output_field_formatter :snake_case` | always camelCase (`shortMessage`, `errorId`, and every nested `vars`/`details` key) | follow the formatter (`short_message`, `error_id`, `vars.allowed_fields`, …) |

- `Rpc.Runner.validate_action/3` takes `:context`, which reaches the error
  handlers (#28).
- A request error, such as an unknown field or a getBy check, passes through
  the resource's `handle_rpc_error/2` and the domain's `error_handler`, as an
  action's error does (#28). `action_not_found` and a missing `action` name no
  domain, so no handler sees them.
- Request errors name no resource, and a type without its module: "Unknown field
  nope", not "Unknown field nope for resource MyApp.Blog.Author" (#28, #150). `details.error` is gone.

- `get?`, `not_found_error?`, `enable_filter?` and `enable_sort?` on a
  create, update, destroy or generic action are compile errors: each was
  documented "Read actions only" but silently ignored there (#79).
- The request path reads the compile-time manifest instead of introspecting
  live (`ash_introspection#23` stage 5a, PR 4).
  `Rpc.Pipeline.request_config/0` and `/1` are `build_config/0` and `/1` plus
  `:manifest` and `:manifest_namespace`, and stages 2, 3 and 4 take them.
  `Rpc.Runner` looks an `rpc_action` up in the manifest's
  `:rpc_action_lookup` instead of scanning `Ash.Info.domains/1`, and its four
  remaining `Ash.Resource.Info` reads go through
  `AshIntrospection.ResourceInfo` with that config.

  Additive for a consumer whose `config :ash_kotlin_multiplatform, manifest:`
  is current, which code generation has required since 0.2.0. A stale or
  scoped manifest now answers requests too: an `rpc_action` it does not carry
  is `action_not_found` where the live scan found it. Recompile the manifest
  module, or widen its `:domains`, if a request stops resolving.

  With no `:manifest` configured at all a request raises the same
  `ArgumentError` code generation raises, naming the config line and the
  installer, rather than answering `action_not_found`. Such an app could never
  have generated a client to send the request with.

  `build_config/0` still carries no manifest and must not, because
  `Manifest.Transformers.DecorateManifest` calls it while the manifest module
  is compiling.

- `Rpc.Pipeline.execute_ash_action/2`, `Rpc.Pipeline.process_result/3`,
  `Rpc.Pipeline.format_output_with_request/3` and
  `Rpc.FieldProcessing.FieldSelector.process/4` raise
  `AshIntrospection.ManifestError` for a config carrying no `:manifest`
  (`ash_introspection#23` stage 5a, PR 8). `Rpc.Pipeline.request_config/0`
  carries it, so only code that calls these functions with its own config
  changes.

- **Breaking: an enum or union class is named after its resource, not its
  attribute alone (#33).** `TodoStatus`, not `Status`; `TodoContentUnion`,
  not `ContentUnion`. Before this release, two resources with a same-named
  attribute (two `:status` enums, two `:content` unions) silently shared
  one class: `Enum.uniq_by/2` kept one resource's values and dropped the
  other's. Regenerate the client; every reference to the old, unqualified
  class name needs the resource prefix.

### Added

- `mix ash_kotlin_multiplatform.upgrade <from> <to>` (#124), the first
  upgrade task this library ships. It prints each breaking release's notice
  to the shell as it runs, rather than through Igniter's notice queue, which
  ash_introspection #99 measured gets silently dropped under the usual
  `igniter_new` archive setup. Its first entry, `0.3.0`, is the error-format
  break above.
- `get_context/1` on `AshKotlinMultiplatform.Phoenix.Controller`, overridable,
  default `%{}`. Its map reaches the runner as `:context` (#28).
- `error_handler` and `show_raised_errors?` on the `kotlin_rpc` section (#28).
  `error_handler` transforms or drops each error before it reaches the client,
  and a handler that raises fails closed to `internal_error` with an error id
  the server log shares. `show_raised_errors? true` sends an exception's own
  message, for development only.
- Codegen now fails, instead of silently dropping or double-declaring, when
  two Elixir sources would generate the same Kotlin identifier — an
  attribute, a resource, an `rpc_action`, a typed query, a filter type or a
  name this library's own generated code references unqualified from a
  star import (`Json`, `Serializable`, `SerialName`, `Contextual`,
  `HttpClient`, `ContentType`, `ContentNegotiation`) (#33). The error names
  the Kotlin identifier and every Elixir source that declared it.
  `codegen`, `--check`, `--dry-run` and `mix ash.codegen` all stop and
  write nothing.

### Fixed

- `AshRpcError` declares `field` and `errorId`, and types `vars` as
  `Map<String, JsonElement>` (#61). kotlinx-serialization dropped `field` on
  decode, so an app could not tell which input failed; `vars` holds numbers
  (`"min": 3`), which a `Map<String, String>` cannot decode.

- `argument_names` works (#23). The option was read by nothing, so
  `argument :confirm?` generated `val confirm?: Boolean`, which does not
  compile, and the server answered `NoSuchInput` for any renamed key. Now
  `argument_names create: [confirm?: :confirmed]` generates `val confirmed`,
  and `run_action` and `validate_action` accept `"confirmed"` as well as the
  raw `"confirm?"`.

  Two new compile errors. An exposed action's argument whose name contains `?`
  and has no override fails the domain's build, naming the `argument_names`
  line to add. An `argument_names` entry naming no action, no argument on it,
  an invalid name, or a name another input of the action already sends fails
  the resource's build. Both were silent before.

- A request carrying both an override and the raw name of one input takes the
  override's value, for `argument_names` and `field_names` alike (#23). The
  raw name used to win whenever it came later in the map.

- `Rpc.Runner` parses a client key to one type instead of two (#77). The parser
  returned an atom when `String.to_existing_atom/1` found one and a string when
  it did not, so a single `input`, `filter`, `page`, `identity` or `getBy` map
  held `:retry_count` beside `"created_by"`, and which of the two a key got
  followed the modules the VM had loaded rather than the request. The parser
  moved to `Rpc.KeyNames` and returns a string for every key.

  The atoms named a known argument, attribute or option, so
  `KeyNames.resolve/2` does that lookup against a list the caller already
  holds: Ash's page options for `page`, the resource's attributes for
  `identity`, the DSL's own list for `getBy`, and a `:map` attribute's declared
  fields for the keys inside it. `input` and `filter` are handed to
  `Ash.Changeset.for_create/4` and `Ash.Query.filter_input/2`, which read
  string keys. `String.to_atom/1` is still called nowhere, so #18 stays closed.

  Not a wire change: Jason encodes an atom key and a string key identically, so
  a generated client sees the same JSON. **Breaking for Elixir code that
  pattern-matches these maps inside the request path** — a custom
  `AshIntrospection.Rpc.Pipeline` stage, or a test asserting on
  `%Request{input: %{title: "x"}}`, now reads `%{"title" => "x"}`. Nothing in a
  generated Kotlin or Swift client is affected.

- Two generated sections are emitted in a fixed order instead of in module load
  order (#43). The `object <Type>Rpc` wrappers sort by the type name the wrapper
  carries, and the `// <Resource> Typed Queries` sections by the resource name
  the header carries; the resource module is the tiebreak for both. Both piped
  `Enum.group_by/2` into `Enum.map/2`, and map iteration over atom keys follows
  the atom table rather than the alphabet, so a rebuild could reorder the blocks
  with their bodies byte-identical. A regenerated client moves those blocks once
  and then stops changing.

- A non-map `page` or `input` names the bad parameter instead of crashing
  (#122). A string, number, list or boolean `page` raised `FunctionClauseError`
  in `KeyNames.resolve/2`; a non-map `input` raised inside
  `Ash.Changeset.for_create/4` and the other action-type builders trying to
  enumerate it as params. Both used to be caught by #123's `rescue` and
  answered `unknown_error`, "Something went wrong", with a stack trace logged
  for a client mistake. Now `run_action/2` and `validate_action/2` alike
  answer `invalid_pagination` or `invalid_input_format`, naming the
  parameter, and nothing is logged.

### Security

- Errors no longer send internal detail to the client (#28). Before, a policy
  refusal sent a stack trace with file paths and dependency versions, and the
  actor in full when Ash policy breakdowns were on; an action's error term or
  string went out verbatim (a database host, an API key); every message began
  with bread crumbs naming the Elixir module. Now the core's error protocol
  words each error, anything it does not recognise is "Something went wrong",
  and the detail goes to the server log. A raise, throw or exit inside an
  action is a failed result instead of an HTTP 500, and so is an error handler
  that returns something other than a map or `nil`. The log line comes before
  any handler runs, so a handler cannot drop it.

## [0.2.0] - 2026-09-18

This is a **breaking** release. The generated RPC return types, several wire
formats between the generated client and `AshIntrospection.Rpc.Pipeline`, and
the generated Phoenix channel client's protocol all change. Read
"Upgrading from 0.1.3" below before bumping the requirement.

### Upgrading from 0.1.3

- Code generation now requires `config :ash_kotlin_multiplatform, :manifest`
  (#84). Run `mix igniter.install ash_kotlin_multiplatform` to add it.
- Every generated RPC function returns `RpcResult<T>` typed for its own
  action. Replace `result.dataAs<Todo>()` with `result.data`.
- A generic action's generated function returns `RpcResult<T>` named for the
  resource it returns, not the resource that owns the action (#87). Replace
  `result.dataAs<Summary>()` with `result.data`.
- A generic action called with no `fields` now sends the fields of what it
  returns instead of the owning resource's fields (#88). A client that read
  the owner's keys now reads the returned type's keys instead.
- A generic action returning a struct, tuple or keyword list with declared
  `fields`, called with no `fields`, now sends those fields instead of the
  owning resource's fields (#95).
- A generic action returning a union, called with no `fields`, now sends the
  active member's own fields instead of `null` or `[]` (#96). A client that
  read `null` or `[]` for such an action now reads the member instead.
- A union member name or a map member's field name that Kotlin cannot
  compile now fails the build with the attribute, the member and a
  suggested name. Rename any member or field the error names.
- A non-`public?` action named by `rpc_action`, its `read_action`, a
  `typed_query`, or a public relationship's read action now fails to
  compile. Mark the action `public? true` or drop the entry.
- The generated Phoenix channel client now speaks Phoenix's v2 protocol. A
  socket narrowed to `serializer:` v1 only must add v2.
- `PhoenixMessage` is no longer `@Serializable`. Encode and decode it
  through the generated `PhoenixSerializer` instead of serializing it
  directly; `Push`'s `JsonElement` constructor is unchanged.
- Every untyped shape (untyped maps and keywords, tuples, an unmapped
  union, `filter`/`page` configs, `AshRpcError.details`, action metadata)
  is now `JsonElement` instead of `@Contextual Any`. Read it with the
  `kotlinx.serialization.json` accessors, e.g.
  `todo.metadata?.get("retries")?.jsonPrimitive?.int`.
- Expect one new generated class, `PrivateMeta`, if your schema reaches an
  embedded type only through a `first` or `list` aggregate (#100). No
  action needed beyond accepting the new class.

### Added

- `AshKotlinMultiplatform.Manifest`, the Spark DSL module a consumer declares
  so this library reads one compile-time `%Ash.Info.Manifest{}` instead of
  introspecting per request. Two transformers build it from every domain's
  `kotlin_rpc` block, hand it to
  `AshIntrospection.Manifest.Decorator.decorate/3`, and persist the decorated
  result alongside `:rpc_action_lookup` and `:typed_query_lookup` (#73). This
  is stage 3 of five in `ash_introspection#23`; nothing on the request path
  reads the manifest yet, so the change is additive and reversible.

      defmodule MyApp.AshKotlinMultiplatformManifest do
        use AshKotlinMultiplatform.Manifest, otp_app: :my_app
      end

      # config/config.exs
      config :ash_kotlin_multiplatform,
        manifest: MyApp.AshKotlinMultiplatformManifest

- `mix ash_kotlin_multiplatform.install`, an Igniter task that writes both of
  those and nothing else. Run it with
  `mix igniter.install ash_kotlin_multiplatform`.

- Six `rpc_action` options, all additive — an `rpc_action` that sets none of
  them behaves exactly as before
  ([#25](https://github.com/udin-io/ash_kotlin_multiplatform/issues/25)). The
  shared core already honoured four of them and the DSL declared none, so
  those branches were unreachable: `AshIntrospection.Rpc.Pipeline` branches on
  `get?`, applies `get_by`, reads `identities` and reads `not_found_error?`
  off the config.

  - `get?` makes a read return one record or nothing instead of a list. The
    generated function's `data` becomes the resource rather than
    `AshPage<Resource>`, and `filter`, `sort` and `page` leave its config.
  - `get_by` names the fields the client sends to select that record, and
    implies `get?`. It generates a `@Serializable` lookup class —
    `GetAuthorGetBy` — so the fields are typed rather than a hand-assembled
    map. The request must carry exactly those fields: a missing one would
    widen the lookup into a `MultipleResults`, and an extra one reaches
    `Ash.Query.do_filter/2`, which reads a map operand as an operator
    expression and turns an exact lookup into an arbitrary predicate.
  - `not_found_error?` (default `true`) chooses between a not-found error and
    a successful `null` when a `get?` read matches nothing.
  - `identities` (default `[:_primary_key]`) lists the identities an update or
    destroy may be addressed by. `[]` means the action takes no identity and
    finds its record some other way, such as from the actor. The verifier that
    checks these names against the resource could never fail before, for want
    of a way to set the option.
  - `enable_filter?` and `enable_sort?` (both default `true`) remove that
    parameter from the generated config class. The server refuses a request
    that sends it anyway rather than dropping it: a stale client would
    otherwise be handed the whole table with no way to know it asked for a
    subset.

  These shape an action's **API surface**, typically to keep a parameter off an
  endpoint that has no use for it. They are **not** authorization — Ash
  policies run on every request regardless of what the DSL exposes.

  `allowed_loads` and `denied_loads` are not here. They need
  `ash_introspection` 0.4.0, whose bump is a separate and breaking change.

- **Breaking for existing users.** Compile-time check that every action
  reachable from the generated Kotlin client is `public?`. Ash documents
  `public? false` as "internal-only and must not be exposed by API
  extensions"; nothing enforced that here, so a `rpc_action` naming a
  non-public action produced a fully typed client function for it. Four
  places are checked: the action a `rpc_action` names, the `read_action` a
  `rpc_action` uses to find records, the action a `typed_query` names, and
  the read action behind a public relationship whose destination is itself
  a Kotlin resource. A project that was exposing a non-public action now
  fails to compile; the error names the offending action and says whether
  to mark it `public? true` or drop the entry.

- Binary payloads on the generated Phoenix channel client.
  `PhoenixChannel.pushBinary/3` and `AshRpcChannel.pushBinary/3` send a
  `ByteArray` as a Phoenix binary frame, which the server receives as
  `{:binary, data}` in `handle_in/3`; `onBinary/2` and `offBinary/1` bind
  incoming binary events, and `Push.awaitBinary/0`, `receiveBinary/2` and
  `awaitPayload/0` read a binary reply. Incoming binary frames were
  previously dropped by the socket's receive loop. The JSON path is
  unchanged: `push`, `on`, `receive` and `await` keep their signatures.

### Changed

- **Breaking, ships as 0.2.0.** Code generation requires
  `config :ash_kotlin_multiplatform, :manifest`
  ([#84](https://github.com/udin-io/ash_kotlin_multiplatform/issues/84)).
  `mix ash_kotlin_multiplatform.codegen` and `swift_codegen` read embedded
  resource types from the manifest and raise an `ArgumentError` when none is
  configured. The message names the config line and
  `mix igniter.install ash_kotlin_multiplatform`, which writes it.

  Both generators now declare a class for every embedded resource in the
  manifest's `types`, however it is reached: a nested embedded resource, a
  union member, a generic action argument or return, a calculation, or a
  relationship to a resource no `kotlin_rpc` block names. The one-level
  attribute walk they replace found only embedded resources held directly by
  an RPC resource's attributes. Expect new classes nothing names yet, and a
  one-time reorder of the embedded classes, now sorted by module.

- The `ash_introspection` floor is now `~> 0.5`.
  `AshIntrospection.Manifest.Decorator.decorate/3` ships in 0.4.1; under the
  previous `~> 0.3` the lock resolved 0.3.0, where the module does not
  exist. 0.5.0 deletes `AshIntrospection.Codegen.TypeDiscovery` and its
  warning helpers (ash_introspection#23 stage 4b); codegen here is
  manifest-only since #86, so this repo has zero callers of the deleted
  module.

- The `ash` floor is now `>= 3.33.6`, and generated output gains one class.
  Ships as part of 0.2.0
  ([#100](https://github.com/udin-io/ash_kotlin_multiplatform/issues/100)).
  3.33.6 is the first release whose reachability walk follows a `first` or
  `list` aggregate's embedded type, so that type reaches `manifest.types`
  (ash-project/ash#2950, fixing ash-project/ash#2949). Below it the aggregate's
  `type` is `nil` when the manifest is built and the type is dropped.

  Both generators declare a class for every embedded resource in
  `manifest.types`, so an embedded type your schema reaches only through such
  an aggregate now gets one where it got none. In this library's own fixtures
  that is one added class, `PrivateMeta`; nothing else in the generated file
  changes. A consumer whose lock already resolved 3.33.6 has had that class
  since, because the previous floor was `>= 3.33.4`.

- **Breaking.** Every generated RPC function now returns `RpcResult<T>` named
  for its own action, where it returned the same untyped `RpcResult` with
  `data: JsonElement?` before. `createTodo()` returns `RpcResult<Todo>`,
  `listTodos()` returns `RpcResult<AshPage<Todo>>`, and a mutation that
  exposes metadata returns `RpcResult<AshMetadata<Todo, CreateTodoMetadata>>`.
  Callers replace `result.dataAs<Todo>()` with `result.data`. `dataAs()`
  survives as an extension on `RpcResult<JsonElement>`, which is what the
  Phoenix channel client returns — it takes the action name as a string, so
  it has no type to name.

  Two new types carry the shapes the server chooses per request rather than
  per action. `AshPage<T>` reads both the bare JSON array a read sends
  without a `page` and the offset or keyset page object it sends with one.
  `AshMetadata<T, M>` reads both the `{data, metadata}` envelope a mutation
  sends and the bare record it falls back to when the client narrows the
  metadata away. Both are decoded from real `Rpc.Runner` responses by the CI
  round-trip gate.

  Removed along the way: the `{Action}Result` sealed classes and the
  `{Action}OffsetResult` / `{Action}KeysetResult` / `{Action}PaginatedResult`
  family. No generated function ever referenced them, and neither could have
  decoded what the server sends — the sealed classes need a class
  discriminator `Rpc.Runner` does not write, and the pagination classes
  declare `previousPage: String = ""` against a server that sends `null`.

- **Breaking, ships in 0.2.0.** A generated function for a generic action
  now returns `RpcResult<T>` named for the resource the action returns
  ([#87](https://github.com/udin-io/ash_kotlin_multiplatform/issues/87)).
  An action returning an embedded resource returned
  `RpcResult<JsonElement>`, and one returning a different resource named
  the resource that owns the action. With the test fixtures,
  `summarizeBook()` now returns `RpcResult<Summary>`, `summarizeAll()`
  returns `RpcResult<List<Summary>>`, and `sampleAuthor()` on `Book`
  returns `RpcResult<Author>` where it returned `RpcResult<Book>`.

  Callers replace `result.dataAs<Summary>()` with `result.data`. A caller
  that decoded the old owner type reads the returned resource's fields
  instead, which is what `Rpc.Runner` sends. A returned resource the file
  declares no class for, such as one no `kotlin_rpc` block names, stays
  `RpcResult<JsonElement>`.

- The `ash_introspection` floor moves to 0.5.1, as
  `~> 0.5 and >= 0.5.1`. 0.5.1 is the first release that extracts a union
  result: before it, `ResultProcessor.extract_union_value/4` matched a member
  template against the wire name while `%Ash.Union{type:}` carries the
  internal atom, so a read selecting a union member's nested fields read
  `null` and a generic action returning a union sent nothing
  (ash_introspection#84). The #96 fix below is built on it.

- **Breaking on the wire.** The generated channel client now speaks
  Phoenix's v2 protocol. It appends `vsn=2.0.0` on connect and frames text
  messages as the JSON array `[join_ref, ref, topic, event, payload]`.
  Previously it sent no `vsn`, so Phoenix negotiated v1 and the client was
  an unmarked v1 client; v1 has no binary frame at all. The stock Phoenix
  socket offers both versions and needs no change. A host that narrowed its
  socket's `serializer:` option to v1 only must add v2.
- **Breaking on the Kotlin API.** `PhoenixMessage` is no longer
  `@Serializable` — kotlinx.serialization can only emit the v1 object — and
  its `joinRef` field no longer carries `@SerialName("join_ref")`. Encode
  and decode it through the generated `PhoenixSerializer`. `Push.payload` is
  now a `ChannelPayload` rather than a `JsonElement`, so that a binary push
  stops reporting a JSON payload it never had; `Push`'s `JsonElement`
  constructor is kept, so no existing call site changes.

- **Breaking on the Kotlin API.** Every untyped shape is now `JsonElement`
  rather than `@Contextual Any`: untyped maps and keywords are
  `Map<String, JsonElement>`, tuples are `List<JsonElement>`, and a union
  without an owning attribute or an Ash type the mapper does not recognise is
  `JsonElement`. So are the `filter` and `page` config maps,
  `AshRpcError.details` and the action-result `metadata` map. `@Contextual`
  only deferred the failure: kotlinx-serialization has no serializer for
  `Any`, so a field holding a populated map threw
  `SerializationException: Serializer for class 'Any' is not found` at
  runtime. Read a value with the `kotlinx.serialization.json` accessors —
  `todo.metadata?.get("retries")?.jsonPrimitive?.int`. The
  `:untyped_map_type` default changed with it; a configured value naming
  `Any` still compiles.

### Removed

- `AshKotlinMultiplatform.Codegen.TypeDiscovery`, 618 lines of resource and
  type traversal with no caller
  ([#27](https://github.com/udin-io/ash_kotlin_multiplatform/issues/27)).
  The module was public in 0.1.3, but nothing in the library called it and
  no documented entry point reached it. `Codegen.ResourceSchemas` walks the
  types it needs on its own. Code that called `TypeDiscovery` directly no
  longer compiles.

- `AshKotlinMultiplatform.Codegen.ValidationSchemas`, the `with_validation`
  option on `KotlinStatic.generate_imports/1`, and the orphaned
  `generate_validation_annotations?/0` config accessor. Nothing in the
  library called any of the three, and the `javax.validation.constraints`
  annotations they would have emitted are JVM-only, so they could never
  compile in the common Kotlin Multiplatform source set this library
  targets. This is a breaking change on paper, since the module and the
  accessor were public API, but neither was reachable through any
  documented entry point.

### Fixed

- **Breaking on the wire, ships in 0.2.0.** A generic action returning an
  `Ash.Type.Union`, called with no `fields`, now sends the active member's own
  fields
  ([#96](https://github.com/udin-io/ash_kotlin_multiplatform/issues/96)).
  It sent `null` for a single union and `[]` for a list, whatever the member
  was, because `Rpc.Runner` sent the owning resource's attribute names and no
  member has them. Which member is active is decided at result time by
  `%Ash.Union{type:}`, so the runner now sends an empty extraction template and
  the member picks: a resource member its public attributes, a typed map member
  its declared fields, a scalar member the value. Those are the defaults #88
  and #95 already give those types.

  `book_note` sends `{"tally": {"bookCount": 2, "topTitle": "Kindred"}}` where
  it sent `null`, and `book_notes` sends one entry per item where it sent `[]`.
  A client that omitted `fields` on such an action and read `null` reads the
  member instead. An explicit `fields` selection is unchanged.

- **Breaking on the wire, ships in 0.2.0.** A generic action returning a
  struct, tuple or keyword list with declared `fields`, called with no
  `fields`, now sends those fields
  ([#95](https://github.com/udin-io/ash_kotlin_multiplatform/issues/95)).
  The #88 default covered only a map, so each of these sent Book's five
  attribute keys, all `null`. `book_stats` now sends
  `{"bookCount": 2, "topTitle": "Kindred"}`, and a list of any of the three
  sends a list of those. Untyped containers are unchanged. A union return
  takes the same default since #96, one member at a time.

- **Breaking on the wire, ships in 0.2.0.** A generic action called with no
  `fields` now sends the fields of what it returns
  ([#88](https://github.com/udin-io/ash_kotlin_multiplatform/issues/88)).
  `Rpc.Runner` took the default from the resource that owns the action, so
  `summarize_book` sent Book's five keys, all `null`, and the generated
  `RpcResult<Summary>` decoded `Summary(label=null)` with no error. It now
  sends `{"label": "Short"}`. `sample_author` on `Book` sends Author's public
  attributes, and a generic action returning a map with declared `fields`
  sends those fields. Reads, mutations, untyped maps and scalars are
  unchanged. A client that omitted `fields` on such an action and read the
  owner's keys reads the returned type's keys instead.

- Generated Kotlin compiles when an embedded resource is reached through
  another embedded resource, a union member or a generic action argument.
  With the test fixtures it named `Edition`, `UnionNote` and `SummaryOpts` and
  never declared them (#84).

- An enum or union field inside an embedded resource named a class nothing
  declared. Enum and sealed classes are now collected from the embedded
  resources too (#84).

- A type reached only through a resource no `kotlin_rpc` block names could
  drop out of the manifest when a file changed. `BuildManifest` compiled only
  the `kotlin_rpc` resources before generating; it now compiles every domain
  resource first (#84).

- A `get?` read that matches no record is a not-found error again when
  codegen warnings are off. `Rpc.Pipeline.build_config/0` wired the pipeline's
  `not_found_error?` to `AshKotlinMultiplatform.warn_on_missing_rpc_config?/0`,
  a codegen-time warning switch, so
  `config :ash_kotlin_multiplatform, warn_on_missing_rpc_config: false` also
  turned every not-found into a successful `null`. It is now per-action, via
  the `not_found_error?` option.

- A destroy's generated return type said `Boolean`. The server returns the
  destroyed record: `AshIntrospection.Rpc.Pipeline.execute_destroy_action/3`
  bulk-destroys with `return_records?: true`. Nothing had noticed, because
  `FunctionCore.determine_return_type/1` had no caller.

- Four Ash types no longer reach Kotlin as an opaque `JsonElement`
  ([#30](https://github.com/udin-io/ash_kotlin_multiplatform/issues/30)).
  `Ash.Type.Vector` maps to `List<Double>`, `AshPostgres.Ltree` to
  `List<String>`, `AshDoubleEntry.ULID` to `String`, and
  `AshMoney.Types.Money` to `AshMoney`, a new `@Serializable` data class the
  generator emits into every file with an `amount: String` and a
  `currency: String`, because a field naming a class the file does not
  declare does not compile. That shape is what ash_money sends: a decimal
  string and a currency code.

  A money, ltree or ULID field that a client unpacked from `JsonElement` by
  hand now arrives typed; that call site has to change. Vectors are typed but
  not yet transportable — a vector response still raises `Jason.EncodeError`
  ([#71](https://github.com/udin-io/ash_kotlin_multiplatform/issues/71)).

- The ash floor is now 3.33.4, the first release fixing EEF-CVE-2026-86338
  ([#81](https://github.com/udin-io/ash_kotlin_multiplatform/issues/81)):
  field policies did not filter-nil forbidden calculations and aggregates,
  which leaked information. The upgrade moved `reactor` 1.0.6 to 1.0.7 and
  `spark` 2.7.2 to 2.7.3 alongside it.

- An untyped `:map` attribute no longer comes back with a mix of atom and
  string keys. `Rpc.Runner` turned a data key into an atom whenever any loaded
  module had already created that atom. reactor 1.0.7 creates `:retry_count`,
  so a `metadata` map holding `retry_count` came back with mixed keys. Keys
  under an untyped map are now snake_cased and always kept as strings.

- Union member names that Kotlin cannot compile are now caught at compile
  time. A union attribute is the one place where a name inside
  `constraints` becomes a Kotlin identifier: the sealed class turns each
  member name into a subclass name and each field of a map member into a
  property, so a member `is_valid?` emitted `data class IsValid?(` and a
  member field `ok?` emitted `val ok?:`. Both are rejected now, with the
  attribute, the member and a suggested name in the message. **Breaking
  for existing users** whose union members carry such names — but their
  generated Kotlin did not compile either. Names the generator erases (a
  `:map` attribute's fields, a `:tuple`'s) are deliberately not checked.

- A calculation declared `field?: false` no longer reaches the generated
  Kotlin. Ash keeps such a calculation's value in the record's
  `calculations` map instead of as a struct key, so the generator had
  nowhere to read it from, yet it still appeared in the data class, the
  filter input, type discovery and field-name verification. The last of
  those could fail a build outright: a `field?: false` calculation named
  `score_1` was rejected for a name that never reached Kotlin.

- Every encode and decode path in the generated client now shares one `Json`,
  the public `ashRpcJson`, which carries the `SerializersModule`. Only
  `createHttpClient()` did before: `RpcResult.dataAs()` and the Phoenix
  channel client each built their own, and every request payload encoded
  through the `Json` companion, which is `Json.Default` and registers
  nothing. A date or any other `@Contextual` field down those paths threw at
  runtime — including `dataAs()`, the documented way to read a result.
- `Rpc.Runner` now honors the `metadataFields` param the generated Kotlin
  client sends. It narrows the metadata fields the DSL exposes and can never
  widen them: a field the DSL withholds is not returned and raises no error.
  Absent or `null` returns everything the DSL exposes, as before; `[]` returns
  no metadata.

## [0.1.3] - 2025-12-21

### Changed

- Updated contributing link in README

## [0.1.2] - 2025-12-21

### Fixed

- Improved Kotlin codegen for sparse RPC responses
- Simplified RpcResult from sealed class to data class with `dataAs<T>()` helper
- Made AshRpcError fields nullable for flexibility

## [0.1.1] - 2025-12-21

### Fixed

- Fixed GitHub URLs to point to correct repository
  (udin-io/ash_kotlin_multiplatform)

## [0.1.0] - 2025-12-21

> **Alpha Release** - This is an early alpha release. The API may change
> between versions.

### Added

- Initial release of AshKotlinMultiplatform
- `AshKotlinMultiplatform.Resource` extension for resource-level Kotlin
  configuration
  - `type_name` option for custom Kotlin class names
  - `field_names` option for mapping field names to valid Kotlin identifiers
  - `argument_names` option for mapping action argument names
- `AshKotlinMultiplatform.Rpc` extension for domain-level RPC configuration
  - `rpc_action` for exposing Ash actions as RPC endpoints
  - `typed_query` for defining pre-configured queries with filters
  - Metadata exposure control
- Code generation via `mix ash_kotlin_multiplatform.codegen`
  - Kotlin data classes with `@Serializable` annotations
  - Sealed classes for type-safe action results
  - Input configuration types for each action
  - Pagination support (offset and keyset)
  - Optional filter types for type-safe filtering
  - Optional validation functions and annotations
- Phoenix Channel client generation for WebSocket support
- HTTP client generation using Ktor
- kotlinx.serialization integration
- Support for kotlinx-datetime and java.time
- Configurable nullable strategies (explicit vs platform types)
- Field name formatters (camel case conversion)
- Lifecycle hooks for request/response processing
- Verifiers for compile-time validation
  - Field name validation
  - Unique type name validation
  - Action type compatibility validation
  - Resource identity validation

### Dependencies

- Requires Ash 3.7+
- Requires Spark 2.0+
- Requires Elixir 1.15+

[Unreleased]: https://github.com/udin-io/ash_kotlin_multiplatform/compare/v0.4.0...HEAD
[0.4.0]: https://github.com/udin-io/ash_kotlin_multiplatform/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/udin-io/ash_kotlin_multiplatform/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/udin-io/ash_kotlin_multiplatform/compare/v0.1.3...v0.2.0
[0.1.3]: https://github.com/udin-io/ash_kotlin_multiplatform/compare/v0.1.2...v0.1.3
[0.1.2]: https://github.com/udin-io/ash_kotlin_multiplatform/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/udin-io/ash_kotlin_multiplatform/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/udin-io/ash_kotlin_multiplatform/releases/tag/v0.1.0
