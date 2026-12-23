// SPDX-FileCopyrightText: 2025 ash_kotlin_multiplatform contributors
//
// SPDX-License-Identifier: MIT

// Calls the generated functions against a running server, and exits non-zero on
// any throw or wrong answer. `mix ash_kotlin_multiplatform.live_roundtrip` starts
// the server and runs this.
//
// One source shared by both :datetime_library subprojects, so it must compile
// against java.time and kotlinx-datetime alike.

import com.ashkotlinmultiplatform.ash.*
import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO
import io.ktor.client.plugins.contentnegotiation.ContentNegotiation
import io.ktor.client.plugins.defaultRequest
import io.ktor.serialization.kotlinx.json.json
import java.util.UUID
import kotlin.system.exitProcess
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*

private var failures = 0

private suspend fun check(name: String, body: suspend () -> String) {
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

fun main(): Unit = runBlocking {
    // An org of this run's own, so the two subprojects can share one server.
    val org = UUID.randomUUID().toString()
    val otherOrg = UUID.randomUUID().toString()

    fun login(role: String, org: String) = mapOf("Authorization" to "Bearer $role:$org")

    val writer = login("writer", org)
    val reader = login("reader", org)

    val client = HttpClient(CIO) {
        install(ContentNegotiation) { json(ashRpcJson) }
        defaultRequest { url(System.getProperty("ashRpcUrl")) }
    }

    suspend fun titles(headers: Map<String, String>) =
        listNotes(client, ListNotesConfig(org, listOf("title"), sort = "title", headers = headers))
            .value().results.map { it.title }

    var id = ""

    check("create") {
        val details = mapOf<String, JsonElement>("created_by" to JsonPrimitive("ada"))
        val input = CreateNoteInput(title = "First", details = details, review = "good")
        val result = createNote(client, CreateNoteConfig(org, input, headers = writer))
        val note = result.value()

        id = note.id!!
        expect("title", note.title, "First")
        expect("details", note.details, details)
        expect("metadata", result.metadataAs<CreateNoteMetadata>(), CreateNoteMetadata("A1"))

        "title=${note.title} metadata=${result.metadata}"
    }

    check("list, filtered, sorted and paged") {
        createNote(client, CreateNoteConfig(org, CreateNoteInput("Second"), headers = writer)).value()

        val page = listNotes(
            client,
            ListNotesConfig(
                tenant = org,
                filter = mapOf("title" to buildJsonObject { put("in", buildJsonArray { add("First"); add("Second") }) }),
                sort = "-title",
                page = mapOf("limit" to JsonPrimitive(1), "count" to JsonPrimitive(true)),
                headers = writer
            )
        ).value()

        expect("results", page.results.map { it.title }, listOf("Second"))
        expect("count", page.count, 2)
        expect("hasMore", page.hasMore, true)

        "results=${page.results.map { it.title }} count=${page.count}"
    }

    check("get") {
        val note = getNote(client, GetNoteConfig(org, GetNoteGetBy(id), headers = writer)).value()
        expect("title", note.title, "First")
        "title=${note.title}"
    }

    check("update") {
        val config = UpdateNoteConfig(org, id, UpdateNoteInput(title = "Changed"), headers = writer)
        val note = updateNote(client, config).value()

        expect("title", note.title, "Changed")
        expect("review is kept", note.review, "good")

        "title=${note.title} review=${note.review}"
    }

    check("a generic action") {
        val count = countNotes(client, CountNotesConfig(org, headers = writer)).value()
        expect("count", count.jsonPrimitive.int, 2)
        "count=$count"
    }

    check("a field policy hides a value") {
        val note = getNote(client, GetNoteConfig(org, GetNoteGetBy(id), headers = reader)).value()
        expect("title", note.title, "Changed")
        expect("review", note.review, null)
        "review=${note.review}"
    }

    check("validate a form, valid and invalid") {
        val valid = validateCreateNote(client, CreateNoteValidationConfig(org, CreateNoteInput("Third"), writer))
        expect("valid", valid.valid, true)

        val invalid = validateCreateNote(client, CreateNoteValidationConfig(org, CreateNoteInput(""), writer))
        val error = (invalid as ValidationInvalid).errors.single()
        expect("fields", error.fields, listOf("title"))
        expect("nothing was created", titles(writer), listOf("Changed", "Second"))

        "invalid: ${error.fields} ${error.message}"
    }

    check("refused: no login") {
        val error = createNote(client, CreateNoteConfig(org, CreateNoteInput("No"))).refusal("unauthorized")
        expect("nothing was created", titles(writer), listOf("Changed", "Second"))
        "${error.shortMessage}"
    }

    check("refused: the policy") {
        val error = createNote(client, CreateNoteConfig(org, CreateNoteInput("No"), headers = reader))
            .refusal("forbidden")
        deleteNote(client, DeleteNoteConfig(org, id, headers = reader)).refusal("forbidden")
        expect("nothing changed", titles(writer), listOf("Changed", "Second"))
        "${error.shortMessage}"
    }

    // The client names `org`, and the server answers for the org logged in to.
    check("refused: another tenant") {
        val stranger = login("writer", otherOrg)
        expect("list", titles(stranger), emptyList<String>())

        val error = getNote(client, GetNoteConfig(org, GetNoteGetBy(id), headers = stranger))
            .refusal("not_found")
        deleteNote(client, DeleteNoteConfig(org, id, headers = stranger)).refusal("not_found")

        val nowhere = mapOf("Authorization" to "Bearer writer")
        listNotes(client, ListNotesConfig(org, headers = nowhere)).refusal("tenant_required")
        expect("nothing changed", titles(writer), listOf("Changed", "Second"))

        "${error.shortMessage}"
    }

    check("refused: a wrong field, the same for a private one") {
        val messages = listOf("nope", "secret").map { name ->
            val config = ListNotesConfig(org, listOf("title", name), headers = writer)
            val error = listNotes(client, config).refusal("unknown_field")
            expect("the message names it", error.message!!.contains(name), true)
            error.message!!.replace(name, "?")
        }
        expect("one message", messages.distinct().size, 1)
        messages.first()
    }

    check("delete") {
        val note = deleteNote(client, DeleteNoteConfig(org, id, headers = writer)).value()
        expect("title", note.title, "Changed")
        expect("left", titles(writer), listOf("Second"))
        "title=${note.title}"
    }

    client.close()

    if (failures > 0) println("$failures live check(s) failed")
    exitProcess(if (failures > 0) 1 else 0)
}
