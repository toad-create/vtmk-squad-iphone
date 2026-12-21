package hu.vtmk.squad

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import coil.compose.AsyncImage
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private val Bg = Color(0xFF0B0F1C)
private val Card = Color(0xFF131A2D)
private val Line = Color(0xFF222C45)
private val Brand = Color(0xFF2F6BFF)
private val Accent = Color(0xFFFF9A1F)
private val Mut = Color(0xFF8F9AB5)
private val Good = Color(0xFF12B76A)

@Composable
fun SquadTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = darkColorScheme(primary = Brand, secondary = Accent, background = Bg, surface = Card, onBackground = Color(0xFFE8ECF6), onSurface = Color(0xFFE8ECF6)),
        content = content,
    )
}

@Composable
fun App(vm: AppVm) {
    Box(Modifier.fillMaxSize().background(Bg).statusBarsPadding().navigationBarsPadding()) {
        when (vm.screen) {
            Screen.Login -> LoginScreen(vm)
            Screen.Main -> MainScreen(vm)
        }
        vm.error?.let { msg ->
            AlertDialog(
                onDismissRequest = { vm.error = null },
                confirmButton = { TextButton(onClick = { vm.error = null }) { Text(stringResource(R.string.ok)) } },
                text = { Text(msg) },
            )
        }
    }
}

@Composable
fun LoginScreen(vm: AppVm) {
    var server by remember { mutableStateOf(vm.store.server) }
    var login by remember { mutableStateOf(vm.store.login) }
    var name by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var register by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().padding(24.dp), verticalArrangement = Arrangement.Center) {
        Text("VTMK SQUAD", fontSize = 30.sp, fontWeight = FontWeight.ExtraBold, color = Accent)
        Spacer(Modifier.height(20.dp))
        OutlinedTextField(server, { server = it }, label = { Text(stringResource(R.string.server)) }, placeholder = { Text(stringResource(R.string.server_hint)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Spacer(Modifier.height(8.dp))
        if (register) {
            OutlinedTextField(name, { name = it }, label = { Text(stringResource(R.string.username)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
            Spacer(Modifier.height(8.dp))
            OutlinedTextField(login, { login = it }, label = { Text(stringResource(R.string.email)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        } else {
            OutlinedTextField(login, { login = it }, label = { Text(stringResource(R.string.login_name)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        }
        Spacer(Modifier.height(8.dp))
        OutlinedTextField(password, { password = it }, label = { Text(stringResource(R.string.password)) }, singleLine = true, visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth())
        Spacer(Modifier.height(16.dp))
        Button(
            onClick = { if (register) vm.signUp(server, name, login, password) else vm.signIn(server, login, password) },
            enabled = !vm.busy, modifier = Modifier.fillMaxWidth(),
            colors = ButtonDefaults.buttonColors(containerColor = Brand),
        ) { Text(stringResource(if (register) R.string.sign_up else R.string.sign_in)) }
        TextButton(onClick = { register = !register }) { Text(stringResource(if (register) R.string.have_account else R.string.no_account)) }
        if (vm.busy) Text(stringResource(R.string.connecting), color = Mut)
    }
}

@Composable
fun MainScreen(vm: AppVm) {
    val ctx = LocalContext.current
    var pending by remember { mutableStateOf<Room?>(null) }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { result ->
        val room = pending
        pending = null
        if (room != null && result[Manifest.permission.RECORD_AUDIO] != false) vm.joinVoice(room, null)
    }
    fun requestJoin(room: Room) {
        val needed = ArrayList<String>()
        if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) needed.add(Manifest.permission.RECORD_AUDIO)
        if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(ctx, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) needed.add(Manifest.permission.POST_NOTIFICATIONS)
        if (needed.isEmpty()) vm.joinVoice(room, null) else { pending = room; permission.launch(needed.toTypedArray()) }
    }

    BackHandler(enabled = vm.chatRoom != null) { vm.closeRoom() }
    Column(Modifier.fillMaxSize()) {
        TopBar(vm)
        Box(Modifier.weight(1f)) {
            val chat = vm.chatRoom
            if (chat == null) RoomList(vm, ::requestJoin) else ChatView(vm, chat, ::requestJoin)
        }
        if (vm.voiceRoom != null) VoiceBar(vm)
    }
    vm.passwordFor?.let { room ->
        var pw by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { vm.passwordFor = null },
            title = { Text(room.name) },
            text = { OutlinedTextField(pw, { pw = it }, label = { Text(stringResource(R.string.room_password)) }, singleLine = true, visualTransformation = PasswordVisualTransformation()) },
            confirmButton = { TextButton(onClick = { vm.joinVoice(room, pw) }) { Text(stringResource(R.string.ok)) } },
            dismissButton = { TextButton(onClick = { vm.passwordFor = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
private fun TopBar(vm: AppVm) {
    Row(Modifier.fillMaxWidth().background(Color(0xFF080B16)).padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(vm.serverName.ifEmpty { "VTMK SQUAD" }, fontWeight = FontWeight.Bold, fontSize = 18.sp)
            if (!vm.online) Text(stringResource(R.string.reconnecting), color = Accent, fontSize = 12.sp)
            else vm.me?.let { Text(it.name, color = Mut, fontSize = 12.sp) }
        }
        TextButton(onClick = { vm.logout() }) { Text(stringResource(R.string.logout)) }
    }
}

@Composable
private fun RoomList(vm: AppVm, join: (Room) -> Unit) {
    val myPos = vm.me?.position ?: 0
    val canAll = vm.me?.perms?.contains("manage_rooms") == true
    LazyColumn(Modifier.fillMaxSize().padding(horizontal = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        item { Spacer(Modifier.height(4.dp)); Text(stringResource(R.string.rooms), color = Mut, fontSize = 13.sp) }
        items(treeOrder(vm.rooms), key = { it.first.id }) { (room, depth) ->
            val reserved = room.minPosition > myPos && !canAll
            val inRoom = vm.members.filter { it.voiceRoom == room.id }
            val unread = vm.unread[room.id] ?: 0
            Column(
                Modifier.fillMaxWidth().padding(start = (depth * 16).dp)
                    .background(Card, RoundedCornerShape(12.dp)).clickable { vm.openRoom(room.id) }.padding(12.dp),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(if (room.hasPassword || reserved) "🔒 " else "# ", color = Mut)
                    Text(room.name, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                    if (unread > 0) Text("$unread", color = Color.White, modifier = Modifier.background(Color(0xFFE5484D), RoundedCornerShape(10.dp)).padding(horizontal = 7.dp, vertical = 1.dp), fontSize = 12.sp)
                    Spacer(Modifier.padding(4.dp))
                    if (!reserved) OutlinedButton(onClick = { join(room) }) {
                        Text(if (vm.voiceRoom == room.id) "🔊" else "🎧", fontSize = 16.sp)
                    }
                }
                if (reserved) Text(stringResource(R.string.restricted), color = Mut, fontSize = 12.sp)
                else if (room.topic.isNotEmpty()) Text(room.topic, color = Mut, fontSize = 12.sp)
                for (m in inRoom) {
                    val talking = m.id in vm.speaking
                    Text(
                        (if (talking) "🔊 " else "• ") + m.name + (if (m.micMuted || m.serverMuted) "  🔇" else ""),
                        color = if (talking) Good else Color(0xFFCBD5EE), fontSize = 14.sp,
                        modifier = Modifier.padding(start = 12.dp, top = 2.dp),
                    )
                }
            }
        }
        item {
            Spacer(Modifier.height(8.dp))
            val on = vm.members.filter { it.online }
            Text("${stringResource(R.string.members_online)} — ${on.size}", color = Mut, fontSize = 13.sp)
        }
        items(vm.members.filter { it.online }, key = { "m" + it.id }) { m ->
            Row(Modifier.fillMaxWidth().padding(vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.padding(end = 8.dp).background(Good, RoundedCornerShape(5.dp)).padding(4.dp))
                Text(m.name)
            }
        }
        item { Spacer(Modifier.height(12.dp)) }
    }
}

@Composable
private fun ChatView(vm: AppVm, roomId: Long, join: (Room) -> Unit) {
    val room = vm.rooms.firstOrNull { it.id == roomId }
    val list = vm.messages[roomId].orEmpty()
    val state = rememberLazyListState()
    var text by remember { mutableStateOf("") }
    LaunchedEffect(list.size) { if (list.isNotEmpty()) state.scrollToItem(list.size - 1) }
    Column(Modifier.fillMaxSize().imePadding()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = { vm.closeRoom() }) { Text("‹ " + stringResource(R.string.back)) }
            Text("# " + (room?.name ?: ""), fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
            if (room != null) OutlinedButton(onClick = { join(room) }) { Text("🎧 " + stringResource(R.string.join_voice), fontSize = 12.sp) }
        }
        if (list.isEmpty()) Text(stringResource(R.string.no_messages), color = Mut, modifier = Modifier.padding(16.dp).weight(1f))
        else LazyColumn(Modifier.weight(1f).padding(horizontal = 12.dp), state = state) {
            items(list, key = { it.id }) { m -> MessageRow(m) }
        }
        Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(text, { text = it }, placeholder = { Text(stringResource(R.string.message_hint)) }, modifier = Modifier.weight(1f), maxLines = 4)
            Spacer(Modifier.padding(4.dp))
            Button(onClick = { vm.send(text); text = "" }, colors = ButtonDefaults.buttonColors(containerColor = Brand)) { Text(stringResource(R.string.send)) }
        }
    }
}

private val timeFmt = SimpleDateFormat("HH:mm", Locale.getDefault())

@Composable
private fun MessageRow(m: Msg) {
    Column(Modifier.fillMaxWidth().padding(vertical = 5.dp)) {
        Row {
            Text(m.userName, fontWeight = FontWeight.Bold, color = Accent, fontSize = 14.sp)
            Text("  " + timeFmt.format(Date(m.createdAt * 1000)), color = Mut, fontSize = 12.sp)
        }
        if (m.text.isNotEmpty()) Text(m.text)
        if (m.fileId != null) {
            if (m.fileMime?.startsWith("image/") == true) {
                AsyncImage(model = Api.fileUrl(m.fileId), contentDescription = m.fileName, contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxWidth().height(220.dp).padding(top = 4.dp))
            } else Text("📎 " + (m.fileName ?: ""), color = Brand)
        }
    }
}

@Composable
private fun VoiceBar(vm: AppVm) {
    val name = vm.rooms.firstOrNull { it.id == vm.voiceRoom }?.name ?: ""
    Row(Modifier.fillMaxWidth().background(Color(0xFF16213B)).padding(10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(stringResource(R.string.in_voice, name), modifier = Modifier.weight(1f), fontSize = 13.sp, maxLines = 1)
        OutlinedButton(onClick = { vm.toggleMic() }) { Text(if (vm.micMuted) "🔇" else "🎤") }
        OutlinedButton(onClick = { vm.toggleSpeaker() }) { Text(if (vm.speaker) "🔊" else "📞") }
        Button(onClick = { vm.leaveVoice() }, colors = ButtonDefaults.buttonColors(containerColor = Color(0xFFE5484D))) { Text("✕") }
    }
}
