<!--
SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors

SPDX-License-Identifier: MIT
-->

# Decisions

The choices that still shape this code, one dated entry each: what was
decided, why, and what it cost. Reconstructed on 2026-09-09 from the commit
history and the code, as the source of truth issue #49 asked for. This file
replaces an ADR directory; git is already the journal, so a decision that no
longer shapes anything gets deleted rather than marked superseded. Add an
entry in the same PR as the change that makes the decision.

## 2025-12-20 — Mirror ash_typescript's modular codegen shape

Section generators, one module each, each returning a string, concatenated
in a fixed order by `Rpc.Codegen`. Chosen because `ash_typescript` had
already proven the shape and the port could follow it module for module.

Cost: the generators share no state, so anything that spans sections —
knowing that a referenced type was never emitted, or that two sections
picked the same Kotlin identifier — has no place to live. #33 and #44 both
came from that gap. The fix each time is to thread the fact in from
`Rpc.Codegen` rather than look it up in a generator.

## 2025-12-21 — Ship a Swift generator alongside the Kotlin one

`Swift.Codegen` and `Swift.TypeMapper` were added in the same release as the
Phoenix controller.

Cost: it is half a generator. It has two test files against the Kotlin
side's dozen, it is not in the compile gate, and no CI job compiles Swift at
all. Issue #31 is open on whether to finish it or delete it.

## 2026-09-09 — Raise dependency floors to the newest patched release

`mix.exs` sets a floor for `ash`, `ash_phoenix`, `phoenix`, `plug` and `mint`,
each annotated with why. The numbers are only there, so this entry cannot name
a floor `mix.exs` no longer has (#85). The `ash` floor rose to 3.33.4 for
EEF-CVE-2026-86338 (#81, PR #82) and is 3.42.1 since 0.3.0 (#150).

Why: a library's floor is what every consumer inherits, so a low floor
silently permits a vulnerable transitive version in an app that never
audited it.

Cost: consumers on older Ash cannot upgrade this library without upgrading
Ash first. Accepted while the package is alpha. Ash 3.42.1 needs Elixir 1.17,
so `elixir:` moved with it.

## 2026-09-09 — Compile the generated Kotlin in CI, and block on it

`test/fixtures/kotlin_compile` is a Gradle project with one subproject per
`datetime_library` setting; the `kotlin-compile-gate` job runs
`gradle compileKotlin`. It shipped with `continue-on-error: true` because the
generated Kotlin did not compile, and lost it in #52 once the sixteen errors
it found (#44, #45) were fixed.

Why: this library's entire product is Kotlin source and nothing had ever
compiled it. Five "does not compile" defects had all been found by a human
reading emitted strings.

Cost: CI now needs a JDK and a Gradle, and the gate only compiles what the
test domain's resources produce. A generated shape no test resource has is
still unchecked.

## 2026-09-09 — An unpublished relationship is dropped, not generated

`Author` has a public `has_many :secrets` to a resource the Kotlin DSL never
publishes. `ResourceSchemas.generate_data_class/2` now omits the field
rather than emitting `List<Secret>` against a class that exists nowhere.

Why: the server already refuses it. `Rpc.Runner`'s field selector gates on
`Resource.Info.kotlin_multiplatform_resource?/1`, so a nested request into
`Author.secrets` comes back `unknown_field`. A field no round trip can
deliver is worth nothing to a client. Generating the missing type would
contradict the DSL, and a verifier error would turn any public Ash
relationship into a build break.

Cost: the omission is silent. A developer who expects the field has to know
the destination must carry the `kotlin_multiplatform` extension.

## 2026-09-09 — The channel client owns Phoenix's v2 format by hand

`PhoenixMessage` lost `@Serializable`; the generated `PhoenixSerializer`
encodes text frames as the JSON array v2 expects and the socket sends
`vsn=2.0.0`.

Why: a `@Serializable` data class can only emit a JSON object, which is the
v1 shape, and v1's serializer has no binary frame at all. Binary payloads
(#49) are impossible without v2, and v2's text frame is an array.

Cost: the client now hand-writes a format that lives in the `phoenix`
package, so a Phoenix change to it is invisible here. The mitigation is a
test block asserting the format against `Phoenix.Socket.V2.JSONSerializer`
itself, and it is the reason that risk is written down.

## 2026-09-09 — A separate `pushBinary`, not a widened payload type

`channel.push(event, jsonElement)` is unchanged; `channel.pushBinary(event,
byteArray)` is new. `Push.payload` became a `ChannelPayload` so it stops
claiming a binary push carried JSON, but its `JsonElement` constructor and
its `await()`/`receive()` signatures are kept.

Why: the JSON path is every existing user of this library. Widening
`push`'s parameter to a sealed type would have made the common call read
`push(event, ChannelPayload.Json(x))` — a worse API for everyone, to serve
the rarer case.

Cost: two lanes to keep in step. `await()` returns null for a reply the
server sent as binary, and `awaitBinary()` returns null for a JSON one;
`awaitPayload()` is the one that never hides a reply.

## 2026-09-10 — `JsonElement` for every untyped shape, not an `Any` serializer

Untyped maps, keywords, tuples, unions and unmapped Ash types now reach
Kotlin as `JsonElement` (`Map<String, JsonElement>` for the first three).
This replaces the 2026-09-09 decision to annotate them `@Contextual Any`,
which bought the compile and nothing else: #51 measured a populated untyped
map still throwing `SerializationException: Serializer for class 'Any' is
not found`.

The alternative was registering a hand-written `Any` serializer on the
module. It was prototyped and measured against the real response on
2026-09-10 rather than argued about, and it loses data: a JSON integer past
`Long.MAX_VALUE` decodes to a `Double` and re-encodes as
`1.2345678901234567E19`, a different number. Every integer lands as `Long`,
so the obvious `as Int` throws. Encoding is a closed `when` over
String/Number/Boolean/Map/List that throws on anything else, with no
compile-time signal. And it works only while the value travels through the
one configured `Json` — the type says `Any?`, and nothing in the type warns
that `Json.decodeFromString<Todo>(text)` will throw.

`JsonElement` has none of that. It needs no `SerializersModule`, so it
decodes through any `Json` a consumer builds; `JsonPrimitive` keeps the
literal a number arrived as; and the type states the truth, which is that the
shape is unknown.

Cost: breaking for anyone reading these fields today —
`metadata["retries"] as Int` becomes
`metadata["retries"]?.jsonPrimitive?.int` — and every call site is more
verbose than an `Any` that happened to work. `:untyped_map_type` and
`:type_mapping_overrides` still accept a value naming `Any`, and
`annotate_contextual_types/1` still annotates it, so a consumer who wants
the old shape keeps compiling and takes the decoding on themselves.

## 2026-09-10 — One `Json` in the generated file, and it is public

`val ashRpcJson` carries the `SerializersModule`, and every generated encode
and decode path uses it: `createHttpClient()`, `RpcResult.dataAs()`, the
Phoenix channel client, and all 46 request-payload encodes.

Why: four paths each built their own, and only `createHttpClient()`
registered the module (#54). Public rather than private because `dataAs()` is
`inline` and an inline body can only reach public declarations — and because
a consumer decoding by hand should be able to reach the same configuration
rather than rebuild it wrong.

Cost: the channel client's `encodeDefaults = true` is gone. That is
deliberate, because carrying it to the HTTP payloads would send every unset
input field as an explicit `null`, which Ash reads as "set this attribute to
nil"; the channel encodes no `@Serializable` class, so it loses nothing. If a
future path does need different settings it must copy `ashRpcJson` with
`Json(from = ashRpcJson) { ... }`, never build a fresh one.

## 2026-09-10 — The CI gate runs the generated Kotlin, not only compiles it

`gradle run` decodes real `Rpc.Runner` responses with the generated classes,
after `gradle compileKotlin` compiles them (#58).

Why: `kotlinc` has no opinion about whether a `@SerialName` matches the key
the server sends. Six filed defects were compile failures and the compile
gate catches all six; three (#24, #51, #54) compiled and then threw or
silently read `null`, and nothing caught those.

Cost: a fixture that has to stay in step. The mix task writes responses and
`roundtrip/Roundtrip.kt` reads them, and a response added without a matching
check proves nothing. The harness is one source compiled into both
`:datetime_library` subprojects, so every check has to assert on `toString()`
rather than on a concrete date class.

## 2026-09-11 — `RpcResult<T>`, not a result class per action

Every generated RPC function returns `RpcResult<T>` with `T` named for that
action: `RpcResult<Author>`, `RpcResult<AshPage<Author>>` (#22). A write's
metadata sits beside `data`, read with `metadataAs<M>()` (#152).

Why not the `{Action}Result` sealed classes the generator already emitted?
Because nothing could write a helper over them. Fifteen unrelated classes
with the same three properties cannot be the parameter of a
`fun <T> handle(result: RpcResult<T>)`, and every consumer would write the
same `when` fifteen times. They were also wrong on the wire: a
`@Serializable sealed class` makes kotlinx look for a class discriminator,
and `Rpc.Runner` sends none — the defect that made every `validateX()` call
throw in #24. The Swift generator has emitted `RpcResult<T: Codable>` since
it was written, so this is also the two generators agreeing.

Cost: breaking for every caller. `result.dataAs<Todo>()` becomes
`result.data`, and a caller who held an `RpcResult` now holds an
`RpcResult<Todo>`. `dataAs()` survives as an extension on
`RpcResult<JsonElement>`, which is what the channel client returns.

## 2026-09-11 — One page type, with a hand-written serializer

`AshPage<T>` is what every paginated read returns. It carries a hand-written
`KSerializer` that reads two JSON shapes into one type.

Why: which shape the server sends is decided by the request, not by the action,
so a generated function cannot name one. A read answers with a bare JSON array
when the request carried no `page` and a page object when it did, and Ash 3
defaults every read to offset **and** keyset pagination, so that is nearly every
read. The alternative, declaring one shape and letting the other throw, is the
defect class of #24, #51 and #54.

Cost: one serializer this repository maintains by hand. The round-trip gate
decodes both shapes from real `Runner` responses.

## 2026-09-11 — A switched-off read parameter is refused, not dropped

`enable_filter? false` and `enable_sort? false` remove the property from the
generated config class *and* make the server reject a request that sends it
anyway (#25).

Why: no current client can send the parameter, so only a stale one reaches
this error — and dropping it in silence would hand that client the whole
table with no way to know it had asked for a subset.

These options shape an action's API surface. They are not authorization. Ash
policies run on every request regardless of what the DSL exposes, and
`enable_filter? false` hides no rows — it removes the client's ability to ask
for fewer. The README and the `rpc_action` moduledoc both say so, because
someone will otherwise reach for it as a security control.

Cost: one error type per switched-off parameter, `filter_not_supported` and
`sort_not_supported`, that every client has to be able to read. Both are
decoded by the round-trip gate.

## 2026-09-11 — `getBy` is a generated lookup class, not a map

A `get_by` read gets its own `@Serializable` data class — `FetchAuthorGetBy`
for the test domain's `rpc_action :fetch_author` — rather than the
`Map<String, JsonElement>` the config's `filter` still uses.

Why: the server requires exactly the configured fields and refuses anything
else, so a client assembling that map by hand would learn at runtime what the
compiler could have told it. A missing field widens the lookup into a
`MultipleResults` naming nothing the caller can act on; an extra one reaches
`Ash.Query.do_filter/2`, which reads a map operand as an operator expression
and turns an exact lookup into an arbitrary predicate.

Cost: one more generated class per `get_by` action. The round-trip check
`#25 getBy encodes the key the server reads` re-encodes the class and compares it
to the payload the fixture's hit was produced by.

## 2026-09-11 — A shared `AshMoney` class, and no union for an ltree

Four types left the unknown-type fallback in #30. Three map to a built-in:
`Ash.Type.Vector` to `List<Double>`, `AshPostgres.Ltree` to `List<String>`,
`AshDoubleEntry.ULID` to `String`. `AshMoney.Types.Money` maps to `AshMoney`,
a `@Serializable data class` `KotlinStatic.generate_money_type/0` emits into
every generated file.

Why a class and not an alias: money is two values. `amount` is a decimal
string and `currency` a code, which is what ash_money's `Jason.Encoder` sends
and what `AshMoney.Types.Money.json_schema/1` documents. `amount` stays a
`String` for the reason `Ash.Type.Decimal` does — reading a currency amount
into a `Double` would round it.

Why `AshMoney` and not upstream's `Money`: the generated file already prefixes
its own shared classes `Ash` — `AshRpcError`, `AshPage` —
and a consumer's own `Money` class is likelier than a clash on that prefix.

Why `List<String>` for an ltree under both `escape?` settings: upstream types
the unescaped case `string | string[]`, because `AshPostgres.Ltree.cast_input/2`
also accepts a dotted string. Kotlin has no untagged union, and the value is a
list of segments in memory either way, so the output type is the same under
both and a generated client always sends segments.

Cost: `AshMoney` is emitted whether or not a consumer uses money, because the
generator cannot see ash_money without depending on it. A Money field cannot
be checked end to end here for the same reason — the round-trip gate has no
money response to decode, so `client_server_contract_test.exs` holds the class
to ash_money's documented shape instead.

## 2026-09-12 — One manifest module per app, which the app declares

`ash_rpc` answers from a manifest it is handed and builds none itself. So
`AshKotlinMultiplatform.Manifest` sits next to `AshKotlinMultiplatform.Rpc`, which
names the client-facing actions. It is a standalone `use Spark.Dsl` module rather
than a domain extension: one domain cannot see the others, and two manifests
would disagree when one resource appears in two `kotlin_rpc` blocks. A domain
transformer also has nowhere to hang a compile-time dependency on the *other*
domains, which is the whole point of the edges.

**Cost.** A consumer has a module and a config line to declare, and
`mix ash_kotlin_multiplatform.install` exists to write both. A full reachability
walk runs on every compile of that module.

## 2026-09-12 — The compile edges are measured, not asserted

The `8c07331` edges are the difference between a manifest that tracks its
domains and one that goes stale with no error, and until this PR the claim that
they work rested on a code comment — upstream's. Both are now measured by
tests:

- The domain edge, with `mix xref graph --label compile`, which shows
  `todo.ex` → `test_domain.ex (compile)` → `test_manifest.ex (compile)`. The
  middle link is Ash's, not ours; the test fails with the instruction to add a
  per-resource `module_info/1` edge if Ash ever drops it. None is needed today.
- The config edge, against Elixir's own compiler manifest, which is the file
  `mix` reads to decide what a config change invalidates.

**Cost.** One test shells out to `mix xref` and reads a `_build` file, so it is
coupled to Elixir's compiler-manifest layout and will need updating if that
changes. That is the price of proving the thing rather than asserting it.

One trap worth recording, because it cost a detour and briefly had this branch
claiming upstream's placement was broken: the compile-env entry's shape is
`{app, key_path_list, {:ok, value}}`. Looking for a bare
`{app, :ash_domains, value}` finds nothing and reads as a missing edge.
`handle_opts/1` registers the edge correctly through `Code.eval_quoted`,
exactly as upstream has it.

## 2026-09-12 — No `SpecCache`

Upstream added a `persistent_term` spec cache in `199f9cd` and deleted it in
`b7104a8`, moving the lookups onto the manifest module's persisted Spark DSL
state. `Spark.Dsl.Extension.get_persisted/3` reads a compiled module attribute,
which is already free at runtime, so a second cache would buy nothing and add a
second thing to go stale. Not ported.

## 2026-09-12 — `get_by` is a read-only option, enforced at compile time

`get_by` names the fields a client sends to select one record. The generator
emits that field for read actions only
(`Rpc.Codegen.Helpers.ConfigBuilder.get_action_context/3`), so the other half of
the DSL had two ways to go: teach the generator to emit `getBy` for writes, or
refuse the combination. `Rpc.Verifiers.VerifyIdentities` now refuses it (#69).

Why: an update or destroy already has a lookup key — `identities` — and a
create looks up nothing. A second lookup mechanism on the same action would
give two DSL options that select a record, with no rule saying which wins. The
old behaviour was worse than either: the action compiled, shipped a client that
could not send the field, and failed every call with `{:missing_get_by_fields,
...}`.

Cost: a project that set `get_by` on a write and never called the action now
fails to compile. That build was already broken; it just had not been run yet.

## 2026-09-17 — Codegen reads embedded types from a required manifest

Both generators declare one class per `kind: :embedded_resource` entry in the
persisted manifest's `types`, through `Manifest.embedded_resources/1` (#84).
They used to walk the RPC resources' public attributes one level deep. With
nine embedded fixtures that walk found 1 type and the manifest found 8, and
the generated Kotlin named `Edition`, `UnionNote` and `SummaryOpts` without
declaring them.

We accept the widening, as `ash_typescript` does. `Cover`, `Summary` and
`SecretNote` now get classes although no generated data class field names them;
the Kotlin compile gate checks every one. The alternative is a deeper walk of our
own beside the one Ash already does.

The manifest is now required. `Manifest.manifest_module/0` raises when
`config :ash_kotlin_multiplatform, :manifest` is unset, naming the config line
and `mix igniter.install ash_kotlin_multiplatform`. There is no fallback to the
live walk, because a fallback would keep the defect it replaces.

**Cost.** Breaking: an app without the config key cannot generate code, so
this ships as 0.2.0. `BuildManifest` compiles every domain resource before
generating, which widens the deadlock surface in [risks.md](risks.md). A type
reached only through a `first` aggregate is still missing, because Ash leaves
the aggregate's `type` `nil` at build time. The embedded classes in a
generated file reorder once, sorted by module instead of `MapSet` order.

*Settled 2026-09-18.* That last cost is paid. ash 3.33.6 fills the
aggregate's `type` before the walk runs (ash-project/ash#2950, for
ash-project/ash#2949), so the route this decision could not cover now
resolves upstream where it belongs. `mix.exs` floors ash there and
`Test.PrivateMeta` gets a class (#100).

## 2026-09-17 — A generic action's return is classified once, in `Resource.Info`

`Resource.Info.returned_resource/1` names the resource a generic action
returns: a bare resource module, a `:struct` whose `instance_of` is a
resource, a NewType over either, or a list of any of them. Codegen names the
Kotlin class from it (#87), and the config's default `fields` come from the same
resource (#88). Before #88 `summarize_book` asked for Book's five keys, all null,
and Kotlin decoded `Summary(label=null)` with no error.

A generic action returning a map, struct, keyword list or tuple with declared
`fields` defaults to those names, for the same reason (#95). A union lists each
member with that member's own fields, because which one is active is decided when
the action answers (#96).

## 2026-09-26 — Four read-only `rpc_action` options, enforced at compile time

All four are documented "Read actions only", the same claim `get_by` made
before #69. Nothing enforced it: `get?` shaped the generated client into a
single-record call while `ConfigBuilder` and the runner both kept
matching on `type: :read` only, so the server ran the action untouched — a
decode mismatch at runtime, not a compile error. `not_found_error?`,
`enable_filter?` and `enable_sort?` have no reader on a non-read at all; a
value set there did nothing, silently (#79).

`Rpc.Verifiers.VerifyIdentities` now refuses all four the way it already
refused `get_by` (#69): a data-driven list of `{struct key, default, DSL
name}` checked against each option's own default, since Spark applies
defaults into the `RpcAction` struct before the verifier runs and a value
equal to the default is indistinguishable from never having been set.

Same cost as #69: a project that set one of these on a write and never
called the action now fails to compile. That build was already broken; it
just had not been run yet.

## 2026-09-27 — An unpublished resource reaches the client as raw JSON

A field, argument or union member typed as a `:struct` of a resource no
`kotlin_rpc` block publishes named that resource's class, and the file never
declared it, so the Kotlin did not compile (#91). `TypeMapper` now names a
class only for a resource in `Manifest.published_resources/1`, the
`kotlin_rpc` resources plus the manifest's embedded resources. Anything else
is `JsonElement`, as every untyped shape has been since #51.

A generic action may return such a resource (#92). The server sends its public
attributes and the generated function returns `RpcResult<JsonElement>`. The
owner chose this over a compile-time or request-time refusal: the action's
author wrote code that returns the resource, so returning it is their choice,
and no app that works today breaks. Both answers were given in chat on
2026-09-27.

This leaves two paths that disagree on purpose. Nested selection still refuses
to walk a relationship into an unpublished resource (the 2026-09-09 decision),
because that walk is one the author never wrote. A `:struct` attribute of one
is readable, with nested fields, like any struct.

Cost: a client cannot tell an unpublished resource from any other untyped
shape. Publishing the resource in a `kotlin_rpc` block turns the
`JsonElement` into its class.

## 2026-09-27 — `fields` gets the `when` the 2026-09-10 decision rejected

`config.fields: List<Any>` encoded a non-`String` element with
`ashRpcJson.encodeToJsonElement(field)`, which resolves a serializer for
`Any` and throws `SerializationException: Serializer for class 'Any' is not
found` — the same failure the 2026-09-10 decision measured for untyped
response data, and moved to `JsonElement` to avoid (#62).

`fields` stays `List<Any>` here rather than following that fix, and instead
gets `PayloadBuilder.field_to_json_element_source/1`: a closed `when` over
String/Boolean/Number/Map/List that throws on anything else — the exact
shape the 2026-09-10 decision called out as the rejected alternative's
weakness ("no compile-time signal").

The difference is direction. That decision was about decoding response
data a consumer reads back through whichever `Json` it builds; losing
precision on a large integer was a cost the consumer paid with no warning.
`fields` only ever goes one way — the caller supplies literal strings and
maps to select what a request returns — so there is no decode symmetry to
keep, no consumer-facing type to mislead, and the "throws on anything else"
branch only fires on a
generator bug, never on a value the DSL can express. Changing `fields`'
declared type would touch `ConfigBuilder` and every call site for no
behaviour gain.

## 2026-09-27 — `444fc60`'s name-validation walk does not apply here (#63)

Upstream (`ash_typescript`, `444fc60`) walks a map's field names through
`NewType` wrappers and array `:items` constraints before validating them,
because upstream generates a **typed object** from those names. Measured
against this repo's own generator: `TypeMapper.map_type/2` erases every
`Ash.Type.Map` to `AshKotlinMultiplatform.untyped_map_type()` regardless of
`NewType` or array wrapping, and `is_union_type?/1` (`type ==
Ash.Type.Union` exactly) means an array-of-union or `NewType`-wrapped union
attribute never gets a sealed class either — both fall to the same untyped
`JsonElement` / `List<JsonElement>` path. An `{:array, :union}` attribute, a
`NewType` wrapping `:union`, and a union member typed `{:array, :map}` or a
`NewType`-wrapped map all compiled clean on `main` (`d70ce8b6`), and no
constraint field name — including a deliberately invalid one, `is_valid?` —
ever reached the generated Kotlin.

Porting the walk as written would validate identifiers that can never
appear in generated code — the exact over-eager rejection `6200290` already
warns against. **Closed unported.** The real question underneath — should
an array-of-union or `NewType`-wrapped union attribute get a typed sealed
class instead of falling back to `JsonElement`? — is a new generator
feature, not this bug fix, and stays an unfiled idea rather than a ticket:
nothing is broken today, and no resource in this repo needs it yet. Both
answers were given in chat on 2026-09-27, on `#63`.

Cost: an array-of-union or `NewType`-wrapped union attribute keeps reaching
the client as untyped `JsonElement` rather than a checked sealed class, same
as before this ticket.

## 2026-09-28 — The upgrade task prints straight to the shell

`Mix.Tasks.AshKotlinMultiplatform.Upgrade` (#124) calls `Mix.shell().info/1`
from a private `notify/2`, never `Igniter.add_notice/2`. Copied from
ash_introspection #99's own decision on the same shape.

ash_introspection #99 measured why: under the usual `igniter_new` archive
setup, `Igniter.CopiedTasks.upgrade/1` runs the new copy of a package's
upgrade task but never calls `Igniter.do_or_dry_run/2`, so anything added to
the notice queue is collected and dropped, never reaching the screen.
Printing directly is the only path that reaches a developer running
`mix igniter.upgrade ash_kotlin_multiplatform` under that setup.

Cost: a consumer without the archive installed still gets nothing during
that same upgrade — the old copy of the task stays loaded in the VM and
runs instead of the new one, and prints nothing about a release it does not
know. The task's fallback notice and the README's "Upgrading" section are
what reach that consumer, on their next direct run of the task.

## 2026-09-30 — Kotlin identifiers are checked at codegen time (#33)

`Codegen.Declarations.check/1` scans the rendered Kotlin fragments every
section generator emits and fails codegen when two sources declare the same
top-level `class`, `interface`, `object` or `typealias`. A Spark verifier
was considered and rejected: `VerifyUniqueTypeNames`, the one verifier that
already reaches across resources, does so through `Mix.Project.config()`,
which the ticket itself flags as unverified when a resource compiles as a
dependency; the set of names a generation pass declares depends on codegen
inputs (the manifest's embedded list, `generate_filter_types`,
`generate_validation_functions`, typed queries) that only `Rpc.Codegen`
holds, matching the standing decision below that a cross-section fact is
threaded through `Rpc.Codegen`, not looked up inside a generator; and Spark
2.7.3 turns a verifier error into a compile *warning*
(`deps/spark/lib/spark/dsl.ex:557-574`), never a failed `mix compile`.
Checking the rendered fragments, rather than a second list of naming rules,
also cannot drift from what the generators emit — `declaration_fragments/2`
calls the exact same per-item generator function the real output already
calls.

Owner's answer, given in chat, 2026-09-29: every enum and union class is
named after its resource (`TodoStatus`, not `Status`; `TodoContentUnion`,
not `ContentUnion`) — a one-time breaking rename for consumers, since it
removes the most common cross-resource clash outright rather than only
detecting it. A clash fails codegen, `--check` and `--dry-run`; no
`mix compile` warning is added. Porting ash_typescript's
`VerifyMappableTypes` is its own ticket, outside #129.

Owner's answer, given in chat, 2026-09-30: row 19 (a generated class
shadowing a star-imported name) moves in scope, through the same
`Declarations.check/1` path as every other row, rather than staying
deferred. `KotlinStatic.reserved_top_level_names/1` builds the reserved
list from `generate_imports/1`'s own output — the packages actually
star-imported for the run's options — not a fixed list typed by hand.
Verified for real, not assumed: appending `class Json` to the generated
fixture and running `gradle compileKotlin` gives
`INITIALIZER_TYPE_MISMATCH`; `class Serializable` and `class SerialName`
each give `NOT_AN_ANNOTATION_CLASS`, since every `@Serializable` and
`@SerialName` in the file resolves to the shadowing class instead. The
owner's decision named `Instant` alongside `Json` and `HttpClient` as an
example; checked against the real generated fixture, every datetime
reference this generator emits is fully qualified
(`kotlinx.datetime.Instant`, `java.time.Instant`) under both
`:datetime_library` settings, so nothing today references `Instant`
unqualified and a resource typed `Instant` shadows nothing real — flagged
on the PR rather than silently reserved anyway.

Cost: every consumer regenerates and re-imports the renamed enum and union
classes once. A resource typed `Json`, `HttpClient`, `Serializable`,
`SerialName`, `Contextual`, `ContentType` or `ContentNegotiation` — already
a de facto conflict before this ticket, just one that failed silently or
late — now fails codegen instead of shipping broken Kotlin.

## 2026-12-23 — The generated client's names come from the manifest

A generated input used to send `starts_on` while the response carried
`startsOn`. The old server turned any spelling back into a field name, so the
difference cost nothing. `ash_rpc` matches a name exactly, and answers
`starts_on` with an unknown-field error. The generators now read every name
from the manifest `ash_rpc` decorated, which is the one it matches against.

`ash_rpc` also refuses a request without `fields`, where the old server chose
for the client. A config's `fields` therefore starts as the list the old server
chose: the public attributes. Relationships stay out, because loading one costs
a query the app did not ask for.

We considered leaving the default empty and making the app choose. Every
existing call without `fields` would then fail, so we did not.

Cost: a new public attribute reaches an app only after it generates its client
again. An app that wants a small response has to say so.

## 2026-12-24 — Requests run through `ash_rpc`, and the runner stays the way in

`ash_rpc` is the code this library shared with `ash_introspection`, maintained by
the Ash team. Every request now goes through it, and about 1,800 lines of ours
are gone (#152). `Rpc.Runner.run_action/3` and `validate_action/3` keep their
names and arguments, because an app's own channel code calls them.

We did not mount `AshRpc.Plug` in place of the controller. It raises again after
it replies, and it answers 500 when a result cannot be encoded. The controller's
overrides, `get_actor/1`, `get_tenant/1`, `get_context/1` and
`handle_unauthorized/1`, are also what every app already wrote.

Cost: the runner calls the four stages of `AshRpc.run_action/4` in
`AshRpc.Pipeline`, which `ash_rpc` marks as private. Nothing public says whether
the action had run when something failed. Every runner test goes through them, so
an upgrade that changes one fails here.

## 2026-12-24 — A tenant in the request is dropped, not refused

`ash_rpc` lets the request's `tenant` replace the one the server chose. In a
trial, a user of tenant B sent "tenant A" and read tenant A's records. The runner
removes it before `ash_rpc` sees the request, under every key it could arrive as
(#152). An app that lets users pick a tenant reads it in `get_tenant/1`, after
checking that the user belongs there.

We drop it rather than refuse it because the generated config of a multitenant
action has a `tenant`, so every such request carries one.

Cost: a client that sends the wrong tenant gets its own tenant's rows, with no
error to say so.

## 2026-12-24 — The manifest carries public fields only

`ash_rpc` serves every relationship the manifest holds and does not look at
`public?`. This library used to build the manifest with
`include_private_relationships?: true`, and with that on, a client could select
`Book.editor` through the new runner. The option is off now (#152).

Cost: a type that only a private relationship reaches gets no generated class.
No request could return one.

## 2026-12-24 — A failure after the action ran has an error of its own

`result_unavailable` tells the client that the action ran and its result could
not be sent. `ash_rpc` answers `internal_error` for that, the same as for an
action that never ran, and an app that retries on it writes twice. The runner
knows which it is because it runs the stages itself. We first inferred it from the
exception, on the belief that Ash wraps whatever an action raises. It does not: a
destroy whose change raised left the record in place and told the client it had
run.

Cost: it covers what happens after the action returned. A notifier or an
`after_transaction` hook that raises after the commit is inside the action, and
answers `internal_error`.

## 2026-12-24 — Errors send names, never details

`Rpc.Profile` turns off `ash_rpc`'s error details, hints and policy reports. An
error names what the client sent and nothing else, and a private name gets the
answer a name that does not exist gets. The message has places that `vars` fills
in, and the generated `AshRpcError.message` fills them, so an app can still show
it as it is.

Cost: every error type and text changed once more in 0.4.0.

## 2026-12-24 — A channel function has the name and the config of the web one

`createNote(channel, config)` and `createNote(client, config)` are one name with
two first parameters (#153). An app switches by passing the other, and learns one
shape. We considered `createNoteChannel`, as `ash_typescript` names it. TypeScript
has no overloads and Kotlin does.

`AshRpcChannel.call`, which took the action name as text, stays for one release and
is marked deprecated.

Cost: a config's `headers` have no effect over a channel, and only the
documentation says so.

## 2026-12-24 — We ship our own channel module, not `AshRpc.Channel`

`AshRpc.Channel` lets the request's `tenant` replace the socket's, has no login
check, and stops the channel when a result cannot be encoded.
`AshKotlinMultiplatform.Phoenix.Channel` calls `Rpc.Runner`, as the controller
does, so a request gets one answer whichever way it arrives (#153).

Cost: each response is encoded twice. Phoenix encodes a reply after our code
returns, so trying first is the only way to answer `result_unavailable`.
