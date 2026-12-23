// SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
//
// SPDX-License-Identifier: MIT

// Calls the generated functions against a running server, over the web and over a
// Phoenix channel, and exits non-zero on any throw or wrong answer. `mix ash_kotlin_multiplatform.live_roundtrip` starts
// the server and runs this.
//
// One source shared by both :datetime_library subprojects, so it must compile
// against java.time and kotlinx-datetime alike.

import com.ashkotlinmultiplatform.ash.*
import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO
import io.ktor.client.plugins.contentnegotiation.ContentNegotiation
import io.ktor.client.plugins.defaultRequest
import io.ktor.client.plugins.websocket.WebSockets
import io.ktor.serialization.kotlinx.json.json
import java.util.UUID
import kotlin.system.exitProcess
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.*

private var failures = 0

private suspend fun verify(name: String, body: suspend () -> String) {
    try {
        println("PASS $name -> ${body()}")
    } catch (e: Throwable) {
        failures++
        println("FAIL $name -> ${e::class.simpleName}: ${e.message?.lines()?.firstOrNull()}")
    }
}

private fun expect(what: String, actual: Any?, expected: Any?) {
    if (actual != expected) throw AssertionError("$what: expected <$expected>, got <$actual>")
}

private fun <T> RpcResult<T>.value(): T {
    expect("errors", errors, null)
    return data!!
}

private fun RpcResult<*>.refusal(type: String): AshRpcError {
    expect("success", success, false)
    expect("data", data, null)
    val error = errors!!.single()
    expect("type", error.type, type)
    return error
}

// One login's calls. Both kinds take the same configs and return the same types.
private interface Notes {
    suspend fun list(config: ListNotesConfig): RpcResult<AshPage<Note>>
    suspend fun get(config: GetNoteConfig): RpcResult<Note>
    suspend fun create(config: CreateNoteConfig): RpcResult<Note>
    suspend fun update(config: UpdateNoteConfig): RpcResult<Note>
    suspend fun delete(config: DeleteNoteConfig): RpcResult<Note>
    suspend fun count(config: CountNotesConfig): RpcResult<JsonElement>
    suspend fun validate(config: CreateNoteValidationConfig): ValidationResult
}

private class WebNotes(private val client: HttpClient, token: String) : Notes {
    private val login = if (token == "") emptyMap() else mapOf("Authorization" to "Bearer $token")

    override suspend fun list(config: ListNotesConfig) = listNotes(client, config.copy(headers = login))
    override suspend fun get(config: GetNoteConfig) = getNote(client, config.copy(headers = login))
    override suspend fun create(config: CreateNoteConfig) = createNote(client, config.copy(headers = login))
    override suspend fun update(config: UpdateNoteConfig) = updateNote(client, config.copy(headers = login))
    override suspend fun delete(config: DeleteNoteConfig) = deleteNote(client, config.copy(headers = login))
    override suspend fun count(config: CountNotesConfig) = countNotes(client, config.copy(headers = login))
    override suspend fun validate(config: CreateNoteValidationConfig) =
        validateCreateNote(client, config.copy(headers = login))
}

private class ChannelNotes(private val channel: AshRpcChannel) : Notes {
    override suspend fun list(config: ListNotesConfig) = NoteRpc.list(channel, config)
    override suspend fun get(config: GetNoteConfig) = getNote(channel, config)
    override suspend fun create(config: CreateNoteConfig) = createNote(channel, config)
    override suspend fun update(config: UpdateNoteConfig) = updateNote(channel, config)
    override suspend fun delete(config: DeleteNoteConfig) = deleteNote(channel, config)
    override suspend fun count(config: CountNotesConfig) = countNotes(channel, config)
    override suspend fun validate(config: CreateNoteValidationConfig) = validateCreateNote(channel, config)
}

private suspend fun joined(client: HttpClient, token: String): AshRpcChannel {
    val url = System.getProperty("ashRpcUrl").replaceFirst("http", "ws") + "/socket/websocket"
    val socket = PhoenixSocket(client, url, mapOf("token" to token))
    socket.connect()

    val channel = AshRpcChannel(socket, "rpc:lobby")
    expect("join", channel.join().await().first, PushStatus.OK)
    return channel
}

fun main(): Unit = runBlocking {
    val web = HttpClient(CIO) {
        install(ContentNegotiation) { json(ashRpcJson) }
        defaultRequest { url(System.getProperty("ashRpcUrl")) }
    }
    val sockets = HttpClient(CIO) { install(WebSockets) }

    noteChecks("web") { token -> WebNotes(web, token) }
    noteChecks("channel") { token -> ChannelNotes(joined(sockets, token)) }
    joinChecks(sockets)
    channelChecks(joined(sockets, "writer:${UUID.randomUUID()}"))

    if (failures > 0) println("$failures live check(s) failed")
    exitProcess(if (failures > 0) 1 else 0)
}

private suspend fun noteChecks(over: String, login: suspend (token: String) -> Notes) {
    suspend fun check(name: String, body: suspend () -> String) = verify("$over $name", body)

    // An org of this run's own, so the two subprojects can share one server. Its
    // name needs escaping in the socket's URL.
    val org = "${UUID.randomUUID()} & co+1"
    val otherOrg = UUID.randomUUID().toString()

    val writer = login("writer:$org")
    val reader = login("reader:$org")
    val nobody = login("")

    suspend fun titles(notes: Notes) =
        notes.list(ListNotesConfig(org, listOf("title"), sort = "title")).value().results.map { it.title }

    var id = ""

    check("create") {
        val details = mapOf<String, JsonElement>("created_by" to JsonPrimitive("ada"))
        val input = CreateNoteInput(title = "First", details = details, review = "good")
        val result = writer.create(CreateNoteConfig(org, input))
        val note = result.value()

        id = note.id!!
        expect("title", note.title, "First")
        expect("details", note.details, details)
        expect("metadata", result.metadataAs<CreateNoteMetadata>(), CreateNoteMetadata("A1"))

        "title=${note.title} metadata=${result.metadata}"
    }

    check("list, filtered, sorted and paged") {
        writer.create(CreateNoteConfig(org, CreateNoteInput("Second"))).value()

        val page = writer.list(
            ListNotesConfig(
                tenant = org,
                filter = mapOf("title" to buildJsonObject { put("in", buildJsonArray { add("First"); add("Second") }) }),
                sort = "-title",
                page = mapOf("limit" to JsonPrimitive(1), "count" to JsonPrimitive(true))
            )
        ).value()

        expect("results", page.results.map { it.title }, listOf("Second"))
        expect("count", page.count, 2)
        expect("hasMore", page.hasMore, true)

        "results=${page.results.map { it.title }} count=${page.count}"
    }

    check("get") {
        val note = writer.get(GetNoteConfig(org, GetNoteGetBy(id))).value()
        expect("title", note.title, "First")
        "title=${note.title}"
    }

    check("update") {
        val config = UpdateNoteConfig(org, id, UpdateNoteInput(title = "Changed"))
        val note = writer.update(config).value()

        expect("title", note.title, "Changed")
        expect("review is kept", note.review, "good")

        "title=${note.title} review=${note.review}"
    }

    check("a generic action") {
        val count = writer.count(CountNotesConfig(org)).value()
        expect("count", count.jsonPrimitive.int, 2)
        "count=$count"
    }

    check("a field policy hides a value") {
        val note = reader.get(GetNoteConfig(org, GetNoteGetBy(id))).value()
        expect("title", note.title, "Changed")
        expect("review", note.review, null)
        "review=${note.review}"
    }

    check("validate a form, valid and invalid") {
        val valid = writer.validate(CreateNoteValidationConfig(org, CreateNoteInput("Third")))
        expect("valid", valid.valid, true)

        val invalid = writer.validate(CreateNoteValidationConfig(org, CreateNoteInput("")))
        val error = (invalid as ValidationInvalid).errors.single()
        expect("fields", error.fields, listOf("title"))
        expect("nothing was created", titles(writer), listOf("Changed", "Second"))

        "invalid: ${error.fields} ${error.message}"
    }

    check("refused: no login") {
        val error = nobody.create(CreateNoteConfig(org, CreateNoteInput("No"))).refusal("unauthorized")
        expect("nothing was created", titles(writer), listOf("Changed", "Second"))
        "${error.shortMessage}"
    }

    check("refused: the policy") {
        val error = reader.create(CreateNoteConfig(org, CreateNoteInput("No"))).refusal("forbidden")
        reader.delete(DeleteNoteConfig(org, id)).refusal("forbidden")
        expect("nothing changed", titles(writer), listOf("Changed", "Second"))
        "${error.shortMessage}"
    }

    // The client names `org`, and the server answers for the org logged in to.
    check("refused: another tenant") {
        val stranger = login("writer:$otherOrg")
        expect("list", titles(stranger), emptyList<String>())

        val error = stranger.get(GetNoteConfig(org, GetNoteGetBy(id))).refusal("not_found")
        stranger.delete(DeleteNoteConfig(org, id)).refusal("not_found")

        login("writer").list(ListNotesConfig(org)).refusal("tenant_required")
        expect("nothing changed", titles(writer), listOf("Changed", "Second"))

        "${error.shortMessage}"
    }

    check("refused: a wrong field, the same for a private one") {
        val messages = listOf("nope", "secret").map { name ->
            val config = ListNotesConfig(org, listOf("title", name))
            val error = writer.list(config).refusal("unknown_field")
            expect("the message names it", error.message!!.contains(name), true)
            error.message!!.replace(name, "?")
        }
        expect("one message", messages.distinct().size, 1)
        messages.first()
    }

    check("delete") {
        val note = writer.delete(DeleteNoteConfig(org, id)).value()
        expect("title", note.title, "Changed")
        expect("left", titles(writer), listOf("Second"))
        "title=${note.title}"
    }
}

private suspend fun joinChecks(client: HttpClient) {
    val url = System.getProperty("ashRpcUrl").replaceFirst("http", "ws") + "/socket/websocket"
    val socket = PhoenixSocket(client, url, mapOf("token" to "writer:${UUID.randomUUID()}"))
    socket.connect()

    verify("channel join parameters arrive as they are") {
        val params = mapOf("tags" to listOf("a", 1), "device" to mapOf("os" to "android"))
        val sent = buildJsonObject {
            put("tags", buildJsonArray { add("a"); add(1) })
            put("device", buildJsonObject { put("os", "android") })
        }
        expect("reply", AshRpcChannel(socket, "rpc:params", params).join().await().second, sent)
        "params=$sent"
    }

    verify("channel a join that answers late still joins") {
        val channel = AshRpcChannel(socket, "rpc:slow")
        expect("first", channel.join(timeout = 50L).await().first, PushStatus.TIMEOUT)

        withTimeout(5_000) { while (!channel.isJoined()) delay(20) }
        listNotes(channel, ListNotesConfig("")).value()
        "joined=${channel.isJoined()}"
    }
}

private suspend fun channelChecks(channel: AshRpcChannel) {
    val titles = suspend {
        listNotes(channel, ListNotesConfig("", listOf("title"), sort = "title")).value().results.map { it.title }
    }

    verify("channel a list and a map arrive as they are, by action name too") {
        val details = mapOf("tags" to listOf("a", 1, null), "owner" to mapOf("name" to "Ada"))
        val sent = buildJsonObject {
            put("tags", buildJsonArray { add("a"); add(1); add(JsonNull) })
            put("owner", buildJsonObject { put("name", "Ada") })
        }

        val typed = createNote(channel, CreateNoteConfig("", CreateNoteInput("Typed", details = sent))).value()
        expect("typed", JsonObject(typed.details!!), sent)

        val named = channel.call("create_note", mapOf("title" to "Named", "details" to details), listOf("details"))
        expect("named", named.value().jsonObject["details"], sent)

        "details=$sent"
    }

    verify("channel keeps running after each failure") {
        val answers = listOf(
            faultUnencodable(channel, FaultUnencodableConfig()).refusal("result_unavailable"),
            faultRaise(channel, FaultRaiseConfig()).refusal("internal_error"),
            faultExit(channel, FaultExitConfig()).refusal("internal_error"),
            faultThrow(channel, FaultThrowConfig()).refusal("internal_error")
        )
        expect("each has an id", answers.mapNotNull { it.errorId }.distinct().size, 4)
        expect("still answers", titles(), listOf("Named", "Typed"))
        "${answers.map { it.type }}"
    }

    verify("channel many requests at once each get their own answer") {
        val answers = withContext(Dispatchers.Default) {
            (1..500).map { n ->
                async { validateCreateNote(channel, CreateNoteValidationConfig("", CreateNoteInput(if (n % 2 == 0) "x" else ""))).valid }
            }.awaitAll()
        }
        expect("answers", answers, (1..500).map { it % 2 == 0 })
        "answers=${answers.size}"
    }

    verify("channel a request with no reply times out") {
        val result = channel.request<RpcResult<JsonElement>>("announce", buildJsonObject {}, 200L) {
            RpcResult(success = false, errors = listOf(it))
        }
        result.refusal("timeout").message!!
    }

    verify("channel bytes and events") {
        val reply = channel.pushBinary("reverse", byteArrayOf(1, 2, 3)).awaitBinary().second
        expect("reply", reply?.toList(), listOf<Byte>(3, 2, 1))

        val event = CompletableDeferred<JsonElement>()
        val bytes = CompletableDeferred<ByteArray>()
        channel.on("announced") { event.complete(it) }.onBinary("announced_bytes") { bytes.complete(it) }
        channel.request<JsonElement>("announce", buildJsonObject { put("n", 1) }, 1L) { JsonNull }

        withTimeout(5_000) {
            expect("event", event.await(), buildJsonObject { put("n", 1) })
            expect("bytes", bytes.await().toList(), listOf<Byte>(1, 2, 3))
        }
        "reply=${reply?.toList()}"
    }
}
