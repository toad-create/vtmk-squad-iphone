package hu.vtmk.squad

import android.app.Application
import com.twilio.audioswitch.AudioDevice
import io.livekit.android.LiveKit
import io.livekit.android.LiveKitOverrides
import io.livekit.android.audio.AudioSwitchHandler
import io.livekit.android.room.Room as LkRoom
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/** A LiveKit hangkapcsolat. Egyszerre egy hangszoba lehet nyitva. */
object Voice {
    private var room: LkRoom? = null
    private var audio: AudioSwitchHandler? = null
    private val scope = CoroutineScope(Dispatchers.Default)

    val connected: Boolean get() = room != null

    suspend fun connect(app: Application, url: String, token: String, muted: Boolean, speaker: Boolean) {
        disconnect()
        val handler = AudioSwitchHandler(app)
        handler.preferredDeviceList = if (speaker) {
            listOf(AudioDevice.BluetoothHeadset::class.java, AudioDevice.WiredHeadset::class.java,
                AudioDevice.Speakerphone::class.java, AudioDevice.Earpiece::class.java)
        } else {
            listOf(AudioDevice.BluetoothHeadset::class.java, AudioDevice.WiredHeadset::class.java,
                AudioDevice.Earpiece::class.java, AudioDevice.Speakerphone::class.java)
        }
        val r = LiveKit.create(appContext = app, overrides = LiveKitOverrides(audioHandler = handler))
        r.connect(url, token)
        room = r
        audio = handler
        try { r.localParticipant.setMicrophoneEnabled(!muted) } catch (_: Exception) { }
    }

    fun setMic(on: Boolean) {
        val r = room ?: return
        scope.launch { try { r.localParticipant.setMicrophoneEnabled(on) } catch (_: Exception) { } }
    }

    fun setSpeaker(on: Boolean) {
        val h = audio ?: return
        val want = h.availableAudioDevices.firstOrNull { if (on) it is AudioDevice.Speakerphone else it is AudioDevice.Earpiece }
        if (want != null) h.selectDevice(want)
    }

    fun disconnect() {
        val r = room
        room = null
        audio = null
        if (r != null) { try { r.disconnect() } catch (_: Exception) { }; try { r.release() } catch (_: Exception) { } }
    }

    /** Azok a felhasználók (azonosító), akik éppen beszélnek. */
    fun speakingUsers(selfId: Long?): Set<Long> {
        val r = room ?: return emptySet()
        val out = HashSet<Long>()
        for (p in r.remoteParticipants.values) {
            if (p.isSpeaking) p.identity?.value?.removePrefix("u")?.toLongOrNull()?.let { out.add(it) }
        }
        if (selfId != null && r.localParticipant.isSpeaking) out.add(selfId)
        return out
    }
}
