package hu.vtmk.squad

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.util.concurrent.TimeUnit

class ApiException(val status: Int, val code: String, message: String) : Exception(message)

object Api {
    var base: String = ""
    var token: String = ""

    val http: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .pingInterval(25, TimeUnit.SECONDS)
        .build()

    private val jsonType = "application/json; charset=utf-8".toMediaType()

    /** A beírt címből teljes URL: séma nélkül https, záró perjel nélkül. */
    fun normalize(input: String): String {
        var s = input.trim().trimEnd('/')
        if (s.isEmpty()) return s
        // séma nélkül: IP-cím (vagy IP:port) esetén http, egyébként https
        if (!s.contains("://")) s = if (Regex("^\\d{1,3}(\\.\\d{1,3}){3}(:\\d+)?(/.*)?$").matches(s)) "http://$s" else "https://$s"
        return s
    }

    suspend fun call(method: String, path: String, body: JSONObject? = null, auth: Boolean = true): JSONObject =
        withContext(Dispatchers.IO) {
            val rb = when {
                body != null -> body.toString().toRequestBody(jsonType)
                method != "GET" -> "".toRequestBody(null)
                else -> null
            }
            val builder = Request.Builder().url(base + path).method(method, rb)
            if (auth && token.isNotEmpty()) builder.header("Authorization", "Bearer $token")
            http.newCall(builder.build()).execute().use { resp ->
                val text = resp.body?.string().orEmpty()
                val json = try { JSONObject(text) } catch (e: Exception) { JSONObject() }
                if (!resp.isSuccessful) {
                    throw ApiException(resp.code, json.optString("error"), json.optString("message", "HTTP ${resp.code}"))
                }
                json
            }
        }

    fun fileUrl(id: String) = "$base/api/files/$id?token=$token"
}
