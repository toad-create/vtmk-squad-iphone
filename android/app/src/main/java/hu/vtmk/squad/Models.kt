package hu.vtmk.squad

import org.json.JSONArray
import org.json.JSONObject

data class Room(
    val id: Long, val parentId: Long?, val name: String, val topic: String,
    val hasPassword: Boolean, val minPosition: Int, val maxUsers: Int, val position: Int,
)

data class Member(
    val id: Long, val name: String, val online: Boolean, val voiceRoom: Long?,
    val micMuted: Boolean, val soundMuted: Boolean, val serverMuted: Boolean,
)

data class Msg(
    val id: Long, val roomId: Long?, val userId: Long, val userName: String, val text: String,
    val createdAt: Long, val fileId: String?, val fileName: String?, val fileMime: String?,
)

data class Me(val id: Long, val name: String, val role: String, val position: Int, val perms: Set<String>)

private fun JSONObject.longOrNull(key: String): Long? = if (isNull(key) || !has(key)) null else getLong(key)

fun JSONObject.toRoom() = Room(
    id = getLong("id"), parentId = longOrNull("parent_id"), name = optString("name"), topic = optString("topic"),
    hasPassword = optBoolean("has_password"), minPosition = optInt("min_position"), maxUsers = optInt("max_users"),
    position = optInt("position"),
)

fun JSONObject.toMember() = Member(
    id = getLong("id"), name = optString("name"), online = optBoolean("online"), voiceRoom = longOrNull("voice_room"),
    micMuted = optBoolean("mic_muted"), soundMuted = optBoolean("sound_muted"), serverMuted = optBoolean("server_muted"),
)

fun JSONObject.toMsg(): Msg {
    val file = if (isNull("file")) null else optJSONObject("file")
    return Msg(
        id = getLong("id"), roomId = longOrNull("room_id"), userId = getLong("user_id"), userName = optString("user_name"),
        text = optString("text"), createdAt = optLong("created_at"),
        fileId = file?.optString("id"), fileName = file?.optString("name"), fileMime = file?.optString("mime"),
    )
}

fun JSONObject.toMe(): Me {
    val perms = HashSet<String>()
    val arr: JSONArray? = optJSONArray("perms")
    if (arr != null) for (i in 0 until arr.length()) perms.add(arr.getString(i))
    return Me(getLong("id"), optString("name"), optString("role"), optInt("position"), perms)
}

fun JSONArray.objects(): List<JSONObject> = (0 until length()).map { getJSONObject(it) }

/** A szobák fája: szülő előtt a gyerekek, mélységgel. */
fun treeOrder(rooms: List<Room>): List<Pair<Room, Int>> {
    val ids = rooms.map { it.id }.toSet()
    val kids = rooms.sortedWith(compareBy({ it.position }, { it.id })).groupBy { if (it.parentId != null && it.parentId in ids) it.parentId else 0L }
    val out = ArrayList<Pair<Room, Int>>()
    fun walk(parent: Long, depth: Int) {
        for (r in kids[parent].orEmpty()) { out.add(r to depth); walk(r.id, depth + 1) }
    }
    walk(0L, 0)
    return out
}
