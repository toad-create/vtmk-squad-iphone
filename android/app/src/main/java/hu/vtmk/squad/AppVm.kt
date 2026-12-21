package hu.vtmk.squad

import android.app.Application
import android.content.Intent
import androidx.compose.runtime.getValue
import androidx.core.content.ContextCompat
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONObject

enum class Screen { Login, Main }

class AppVm(private val app: Application) : AndroidViewModel(app) {
    val store = Store(app)

    var screen by mutableStateOf(Screen.Login)
    var busy by mutableStateOf(false)
    var error by mutableStateOf<String?>(null)
    var online by mutableStateOf(true)

    var serverName by mutableStateOf("")
    var me by mutableStateOf<Me?>(null)
    var rooms by mutableStateOf<List<Room>>(emptyList())
    var members by mutableStateOf<List<Member>>(emptyList())

    var chatRoom by mutableStateOf<Long?>(null)
    val messages = mutableStateMapOf<Long, List<Msg>>()
    val unread = mutableStateMapOf<Long, Int>()

    var voiceRoom by mutableStateOf<Long?>(null)
    var micMuted by mutableStateOf(false)
    var speaker by mutableStateOf(true)
    var speaking by mutableStateOf<Set<Long>>(emptySet())
    var passwordFor by mutableStateOf<Room?>(null)

    private var ws: WebSocket? = null
    private var generation = 0
    private var speakJob: Job? = null

    init {
        if (store.token.isNotEmpty() && store.server.isNotEmpty()) {
            Api.base = store.server
            Api.token = store.token
            screen = Screen.Main
            connectWs()
        }
    }

    // ------------------------------------------------------------------ belépés

    fun signIn(server: String, login: String, password: String) = authenticate(server, "/api/login", JSONObject().put("login", login.trim()).put("password", password), login)

    fun signUp(server: String, name: String, email: String, password: String) =
        authenticate(server, "/api/register", JSONObject().put("name", name.trim()).put("email", email.trim()).put("password", password), email)

    private fun authenticate(server: String, path: String, body: JSONObject, login: String) {
        val base = Api.normalize(server)
        if (base.isEmpty()) { error = app.getString(R.string.server); return }
        busy = true; error = null
        viewModelScope.launch {
            try {
                Api.base = base; Api.token = ""
                val res = Api.call("POST", path, body, auth = false)
                Api.token = res.getString("token")
                store.server = base; store.token = Api.token; store.login = login
                screen = Screen.Main
                connectWs()
            } catch (e: ApiException) {
                error = if (e.status == 402) app.getString(R.string.license_locked) else e.message
            } catch (e: Exception) {
                error = e.message ?: e.toString()
            } finally { busy = false }
        }
    }

    fun logout() {
        leaveVoice()
        generation++
        ws?.close(1000, null); ws = null
        store.token = ""; Api.token = ""
        rooms = emptyList(); members = emptyList(); me = null; chatRoom = null
        messages.clear(); unread.clear()
        screen = Screen.Login
    }

    // ------------------------------------------------------------------ élő kapcsolat

    private fun connectWs() {
        val gen = ++generation
        ws?.close(1000, null)
        val url = Api.base.replaceFirst("http", "ws") + "/ws?token=" + Api.token
        ws = Api.http.newWebSocket(Request.Builder().url(url).build(), object : WebSocketListener() {
            override fun onMessage(webSocket: WebSocket, text: String) {
                viewModelScope.launch(Dispatchers.Main) { if (gen == generation) handle(text) }
            }
            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) { lost(gen, response?.code) }
            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) { lost(gen, null) }
        })
    }

    private fun lost(gen: Int, code: Int?) {
        viewModelScope.launch(Dispatchers.Main) {
            if (gen != generation) return@launch
            online = false
            if (code == 401) { logout(); return@launch }
            delay(3000)
            if (gen == generation && screen == Screen.Main) connectWs()
        }
    }

    private fun applyState(s: JSONObject) {
        serverName = s.optJSONObject("server")?.optString("name").orEmpty()
        s.optJSONObject("me")?.let { me = it.toMe() }
        s.optJSONArray("rooms")?.let { rooms = it.objects().map { o -> o.toRoom() } }
        s.optJSONArray("members")?.let { members = it.objects().map { o -> o.toMember() } }
    }

    private fun handle(text: String) {
        val ev = try { JSONObject(text) } catch (e: Exception) { return }
        when (ev.optString("type")) {
            "hello" -> {
                online = true
                applyState(ev.getJSONObject("state"))
                chatRoom?.let { loadMessages(it) }
                sendState()
            }
            "presence" -> {
                val m = ev.getJSONObject("member").toMember()
                members = if (members.any { it.id == m.id }) members.map { if (it.id == m.id) m else it } else members + m
            }
            "member_removed" -> { val id = ev.getLong("id"); members = members.filter { it.id != id } }
            "room" -> {
                val r = ev.getJSONObject("room").toRoom()
                rooms = if (rooms.any { it.id == r.id }) rooms.map { if (it.id == r.id) r else it } else rooms + r
            }
            "room_deleted" -> { val id = ev.getLong("id"); rooms = rooms.filter { it.id != id }; if (chatRoom == id) chatRoom = null }
            "server" -> serverName = ev.optJSONObject("server")?.optString("name").orEmpty().ifEmpty { serverName }
            "message" -> {
                val m = ev.getJSONObject("message").toMsg()
                val room = m.roomId ?: return
                val list = messages[room]
                if (list != null && list.none { it.id == m.id }) messages[room] = list + m
                if (chatRoom != room && m.userId != me?.id) unread[room] = (unread[room] ?: 0) + 1
            }
            "message_deleted" -> {
                val id = ev.getLong("id")
                val room = if (ev.isNull("room_id")) return else ev.getLong("room_id")
                messages[room]?.let { l -> messages[room] = l.filter { it.id != id } }
            }
            "kicked", "server_muted" -> if (ev.optString("type") == "kicked") leaveVoice()
            "moved" -> rooms.firstOrNull { it.id == ev.optLong("room_id") }?.let { joinVoice(it, null) }
            "banned" -> logout()
        }
    }

    private fun sendState() {
        ws?.send(JSONObject().put("type", "state").put("mic_muted", micMuted).put("sound_muted", false).toString())
    }

    // ------------------------------------------------------------------ chat

    fun openRoom(id: Long) {
        chatRoom = id
        unread.remove(id)
        loadMessages(id)
    }

    fun closeRoom() { chatRoom = null }

    private fun loadMessages(room: Long) {
        viewModelScope.launch {
            try {
                val res = Api.call("GET", "/api/rooms/$room/messages?limit=80")
                messages[room] = res.getJSONArray("messages").objects().map { it.toMsg() }
            } catch (e: ApiException) {
                error = e.message
            } catch (_: Exception) { }
        }
    }

    fun send(text: String) {
        val room = chatRoom ?: return
        val t = text.trim()
        if (t.isEmpty()) return
        viewModelScope.launch {
            try { Api.call("POST", "/api/rooms/$room/messages", JSONObject().put("text", t)) }
            catch (e: ApiException) { error = e.message } catch (_: Exception) { }
        }
    }

    // ------------------------------------------------------------------ hang

    fun joinVoice(room: Room, password: String?) {
        viewModelScope.launch {
            try {
                val body = JSONObject()
                if (!password.isNullOrEmpty()) body.put("password", password)
                val res = Api.call("POST", "/api/rooms/${room.id}/join", body)
                Voice.connect(app, res.getString("url"), res.getString("token"), micMuted, speaker)
                voiceRoom = room.id
                passwordFor = null
                ContextCompat.startForegroundService(app, Intent(app, VoiceService::class.java).putExtra("room", room.name))
                startSpeakingPoll()
                sendState()
            } catch (e: ApiException) {
                if (e.code == "room_locked") passwordFor = room else error = e.message
            } catch (e: Exception) {
                error = e.message ?: e.toString()
            }
        }
    }

    fun leaveVoice() {
        if (voiceRoom == null && !Voice.connected) return
        voiceRoom = null
        speaking = emptySet()
        speakJob?.cancel()
        Voice.disconnect()
        app.stopService(Intent(app, VoiceService::class.java))
        viewModelScope.launch { try { Api.call("POST", "/api/voice/leave") } catch (_: Exception) { } }
    }

    fun toggleMic() {
        micMuted = !micMuted
        Voice.setMic(!micMuted)
        sendState()
    }

    fun toggleSpeaker() {
        speaker = !speaker
        Voice.setSpeaker(speaker)
    }

    private fun startSpeakingPoll() {
        speakJob?.cancel()
        speakJob = viewModelScope.launch {
            while (isActive) {
                speaking = Voice.speakingUsers(me?.id)
                delay(400)
            }
        }
    }

    override fun onCleared() { ws?.close(1000, null); Voice.disconnect() }
}
