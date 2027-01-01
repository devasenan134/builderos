package cc.craftingtable.builderos

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.util.concurrent.TimeUnit

data class ServerConfig(val baseUrl: String, val accessClientId: String = "", val accessClientSecret: String = "")

class ApiException(message: String) : Exception(message)

/** Talks to the BuilderOS server on the Mac mini, through Cloudflare Access with a service token. */
class Api(private val config: ServerConfig) {
    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false; encodeDefaults = true }
    private val http = OkHttpClient.Builder().callTimeout(20, TimeUnit.SECONDS).build()
    private val jsonType = "application/json".toMediaType()

    suspend fun state(): OrgState = json.decodeFromString(send("GET", "api/state"))
    suspend fun live(): LiveReport = json.decodeFromString(send("GET", "api/live"))
    suspend fun createTask(d: TaskDraft) { send("POST", "api/tasks", json.encodeToString(TaskDraft.serializer(), d)) }
    suspend fun updateTask(id: String, d: TaskDraft) { send("PATCH", "api/tasks/$id", json.encodeToString(TaskDraft.serializer(), d)) }
    suspend fun setStatus(id: String, s: TaskStatus) { send("PATCH", "api/tasks/$id", """{"status":"${s.wire}"}""") }
    suspend fun needs(): List<Need> = json.decodeFromString(send("GET", "api/needs"))
    suspend fun reply(id: String, text: String) { send("POST", "api/tasks/$id/reply", json.encodeToString(mapOf("text" to text))) }
    suspend fun snooze(id: String, until: String) { send("PATCH", "api/tasks/$id", json.encodeToString(mapOf("snoozed" to until))) }
    suspend fun archiveTask(id: String) { send("DELETE", "api/tasks/$id") }

    private suspend fun send(method: String, path: String, body: String? = null): String = withContext(Dispatchers.IO) {
        if (config.baseUrl.isBlank()) throw ApiException("Add your server's address in Settings")
        val req = Request.Builder().url(config.baseUrl.trimEnd('/') + "/" + path).header("Accept", "application/json").apply {
            if (config.accessClientId.isNotEmpty()) {
                header("CF-Access-Client-Id", config.accessClientId)
                header("CF-Access-Client-Secret", config.accessClientSecret)
            }
            method(method, body?.toRequestBody(jsonType))
        }.build()
        val resp = try { http.newCall(req).execute() } catch (e: Exception) {
            throw ApiException(e.message ?: "Can't reach the server")
        }
        resp.use { r ->
            val text = r.body.string()
            val html = r.header("Content-Type")?.contains("text/html") == true
            if (r.request.url.host.endsWith("cloudflareaccess.com") || html) {
                throw ApiException("Cloudflare Access wants a sign-in. Add the service token in Settings.")
            }
            if (!r.isSuccessful) {
                val detail = runCatching { json.parseToJsonElement(text).jsonObject["detail"]?.jsonPrimitive?.content }.getOrNull()
                throw ApiException("${detail ?: r.message} (${r.code})")
            }
            text
        }
    }
}
