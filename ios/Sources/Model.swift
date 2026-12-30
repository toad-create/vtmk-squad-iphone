import Foundation
import SwiftUI
import LiveKit
import CoreMedia
import UIKit
import CoreVideo
import AVFoundation
import os

@MainActor
final class Model: ObservableObject {
    @Published var loggedIn = false
    @Published var busy = false
    @Published var error: String?
    @Published var online = true

    @Published var serverName = ""
    @Published var me: Me?
    @Published var rooms: [RoomInfo] = []
    @Published var members: [Member] = []

    @Published var chatRoom: Int?
    @Published var messages: [Int: [Msg]] = [:]
    @Published var unread: [Int: Int] = [:]

    @Published var voiceRoom: Int? { didSet { UIApplication.shared.isIdleTimerDisabled = (voiceRoom != nil) } }
    @Published var micMuted = false
    @Published var speakerOn = false
    @Published var speaking: Set<Int> = []
    @Published var passwordFor: RoomInfo?
    @Published var cameraOn = false
    @Published private(set) var cameraChanging = false
    @Published var screenOn = false
    @Published var showScreenPicker = false
    private var screenReceiver: ScreenReceiver?
    private var screenTrack: LocalVideoTrack?
    private var screenPub: LocalTrackPublication?
    private var joinSound: AVAudioPlayer?
    private let speakerIdleFilter = SpeakerIdleNoiseFilter()
    private let mediaLog = Logger(subsystem: "hu.vtmk.squad", category: "Media")
    @Published var videos: [VideoTile] = []

    struct VideoTile: Identifiable {
        let id: String
        let name: String
        let isScreen: Bool
        let track: VideoTrack
    }

    // Beállítások (UserDefaults): a hangbeállítások a következő csatlakozáskor lépnek életbe.
    /// "auto" (a rendszer nyelve), "hu", "en" vagy "de".
    @Published var lang: String = UserDefaults.standard.string(forKey: "lang") ?? "auto" {
        didSet { UserDefaults.standard.set(lang, forKey: "lang") }
    }
    @Published var autoJoin: Bool = UserDefaults.standard.object(forKey: "autoJoin") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoJoin, forKey: "autoJoin") }
    }
    @Published var noiseSuppression: Bool = UserDefaults.standard.object(forKey: "ns") as? Bool ?? true {
        didSet { UserDefaults.standard.set(noiseSuppression, forKey: "ns") }
    }
    @Published var echoCancellation: Bool = UserDefaults.standard.object(forKey: "ec") as? Bool ?? true {
        didSet { UserDefaults.standard.set(echoCancellation, forKey: "ec") }
    }
    @Published var autoGain: Bool = UserDefaults.standard.object(forKey: "agc") as? Bool ?? false {
        didSet { UserDefaults.standard.set(autoGain, forKey: "agc") }
    }
    private var autoJoinDone = false
    private var voicePassword: String?
    private var lastVoiceRoom: Int? {
        get { defaults.object(forKey: "lastVoice") as? Int }
        set { if let v = newValue { defaults.set(v, forKey: "lastVoice") } else { defaults.removeObject(forKey: "lastVoice") } }
    }
    private var pingTask: Task<Void, Never>?
    private var joiningVoice = false

    private var wsTask: URLSessionWebSocketTask?
    private var generation = 0
    private var lk: Room?
    private var speakTask: Task<Void, Never>?

    private let defaults = UserDefaults.standard
    var savedLogin: String { defaults.string(forKey: "login") ?? "" }

    init() {
        // A korábbi verzióban mentett másik szerver munkamenetét ne használjuk a VTMK szerveren.
        if defaults.string(forKey: "server") != Api.base {
            defaults.removeObject(forKey: "server")
            defaults.removeObject(forKey: "token")
            defaults.removeObject(forKey: "login")
            defaults.removeObject(forKey: "lastVoice")
        }
        if let token = defaults.string(forKey: "token"), !token.isEmpty {
            busy = true
            Task { await restoreSession(token) }
        }
    }

    // MARK: belépés

    private func restoreSession(_ token: String) async {
        Api.token = token
        defer { busy = false }
        do {
            try await verifySession()
            loggedIn = true
            connectWs()
        } catch let failure as ApiError {
            if failure.status == 401 || failure.status == 403 { logout() }
            error = sessionError(failure)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func verifySession() async throws {
        try await Api.call("GET", "/api/state")
    }

    private func sessionError(_ failure: ApiError) -> String {
        switch failure.code {
        case "device_banned":
            return L("Ez az eszköz ki van tiltva a VTMK Squadból.", "This device is banned from VTMK Squad.", "Dieses Gerät ist für VTMK Squad gesperrt.")
        case "device_unavailable":
            return L("Az eszközazonosító nem érhető el. Oldd fel az iPhone-t, majd próbáld újra.", "The device ID is unavailable. Unlock your iPhone and try again.", "Die Geräte-ID ist nicht verfügbar. Entsperre dein iPhone und versuche es erneut.")
        case "device_required", "unauthorized":
            return L("Jelentkezz be újra az eszköz összekapcsolásához.", "Sign in again to link this device.", "Melde dich erneut an, um dieses Gerät zu verknüpfen.")
        default:
            if failure.status == 401 && failure.code != "bad_credentials" {
                return sessionError(ApiError(status: 401, code: "unauthorized", message: ""))
            }
            return failure.status == 402 ? "This server is locked: the licence is not active." : failure.message
        }
    }

    func signIn(login: String, password: String) async {
        await authenticate(path: "/api/login", body: ["login": login.trimmingCharacters(in: .whitespaces), "password": password], login: login)
    }

    func signUp(name: String, email: String, password: String) async {
        await authenticate(path: "/api/register", body: ["name": name.trimmingCharacters(in: .whitespaces), "email": email.trimmingCharacters(in: .whitespaces), "password": password], login: email)
    }

    private func authenticate(path: String, body: [String: Any], login: String) async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            Api.token = ""
            let data = try await Api.call("POST", path, body: body, auth: false)
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            guard let token = obj?["token"] as? String else { error = "Invalid answer"; return }
            Api.token = token
            defaults.set(Api.base, forKey: "server")
            defaults.set(token, forKey: "token")
            defaults.set(login, forKey: "login")
            loggedIn = true
            connectWs()
        } catch let e as ApiError {
            error = sessionError(e)
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// A szerver a WebSocket megszakadásakor (pl. zárolt képernyő) kiveszi a felhasználót a hangszobából, miközben a
    /// hangkapcsolat él. Újracsatlakozáskor ezért jelezzük neki, hogy még bent vagyunk (a meglévő hangkapcsolatot nem bontjuk).
    private func reassertVoice() {
        guard let room = voiceRoom, lk != nil else { return }
        var body: [String: Any] = [:]
        if let p = voicePassword, !p.isEmpty { body["password"] = p }
        Task { _ = try? await Api.call("POST", "/api/rooms/\(room)/join", body: body) ; sendState() }
    }

    /// Az app előtérbe kerülésekor azonnal újracsatlakozik, ha a WebSocket közben megszakadt.
    func appBecameActive() {
        if loggedIn && !online { connectWs() }
    }

    func logout() {
        Task { await leaveVoice() }
        generation += 1
        wsTask?.cancel(with: .goingAway, reason: nil); wsTask = nil
        pingTask?.cancel(); pingTask = nil
        defaults.removeObject(forKey: "token"); Api.token = ""
        rooms = []; members = []; me = nil; chatRoom = nil; messages = [:]; unread = [:]
        loggedIn = false
    }

    // MARK: élő kapcsolat

    private func connectWs() {
        generation += 1
        let gen = generation
        wsTask?.cancel(with: .goingAway, reason: nil)
        var wsBase = Api.base
        if wsBase.hasPrefix("http") { wsBase = "ws" + wsBase.dropFirst(4) }
        var comps = URLComponents(string: wsBase + "/ws")
        comps?.queryItems = [URLQueryItem(name: "token", value: Api.token)]
        guard let url = comps?.url else { return }
        let task = URLSession.shared.webSocketTask(with: url)
        wsTask = task
        task.resume()
        Task { await receiveLoop(task, gen) }
        pingTask?.cancel()
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self = self, gen == self.generation else { return }
                self.wsTask?.sendPing { _ in }
            }
        }
    }

    private func receiveLoop(_ task: URLSessionWebSocketTask, _ gen: Int) async {
        while gen == generation {
            do {
                let msg = try await task.receive()
                if gen != generation { return }
                switch msg {
                case .string(let text): handle(text)
                case .data(let data): if let t = String(data: data, encoding: .utf8) { handle(t) }
                @unknown default: break
                }
            } catch {
                if gen != generation { return }
                online = false
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard gen == generation, loggedIn else { return }
                do {
                    try await verifySession()
                } catch let failure as ApiError where failure.status == 401 || failure.status == 403 {
                    if gen == generation {
                        logout()
                        self.error = sessionError(failure)
                    }
                    return
                } catch { }
                if gen == generation && loggedIn { connectWs() }
                return
            }
        }
    }

    private func applyState(_ s: [String: Any]) {
        if let srv = s["server"] as? [String: Any], let n = srv["name"] as? String { serverName = n }
        if let m = decodeJSON(Me.self, from: s["me"]) { me = m }
        if let arr = s["rooms"] as? [Any] { rooms = arr.compactMap { decodeJSON(RoomInfo.self, from: $0) } }
        if let arr = s["members"] as? [Any] { members = arr.compactMap { decodeJSON(Member.self, from: $0) } }
        autoJoinFirstRoom()
    }

    /// Belépés után egyszer automatikusan az első szabad (jelszó nélküli, nem rangzáras) szobához csatlakozik.
    private func autoJoinFirstRoom() {
        guard (autoJoin || lastVoiceRoom != nil), !autoJoinDone, voiceRoom == nil, !rooms.isEmpty, me != nil else { return }
        let myPos = me?.position ?? 0
        let all = me?.perms?.contains("manage_rooms") == true
        if let last = lastVoiceRoom, let info = rooms.first(where: { $0.id == last }) {
            autoJoinDone = true
            Task { await joinVoice(info, password: nil) }
            return
        }
        guard let first = treeOrder(rooms).map({ $0.room }).first(where: { ($0.hasPassword ?? false) == false && (all || ($0.minPosition ?? 0) <= myPos) }) else { return }
        autoJoinDone = true
        Task { await joinVoice(first, password: nil) }
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8),
              let ev = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = ev["type"] as? String else { return }
        switch type {
        case "hello":
            online = true
            if let st = ev["state"] as? [String: Any] { applyState(st) }
            reassertVoice()
            if let c = chatRoom { loadMessages(c) }
            sendState()
        case "presence":
            if let m = decodeJSON(Member.self, from: ev["member"]) {
                if let i = members.firstIndex(where: { $0.id == m.id }) { members[i] = m } else { members.append(m) }
            }
        case "member_removed":
            if let id = ev["id"] as? Int { members.removeAll { $0.id == id } }
        case "room":
            if let r = decodeJSON(RoomInfo.self, from: ev["room"]) {
                if let i = rooms.firstIndex(where: { $0.id == r.id }) { rooms[i] = r } else { rooms.append(r) }
            }
        case "room_deleted":
            if let id = ev["id"] as? Int { rooms.removeAll { $0.id == id }; if chatRoom == id { chatRoom = nil } }
        case "server":
            if let srv = ev["server"] as? [String: Any], let n = srv["name"] as? String { serverName = n }
        case "message":
            if let m = parseMsg(ev["message"]), let room = m.roomId {
                if var list = messages[room], !list.contains(where: { $0.id == m.id }) { list.append(m); messages[room] = list }
                if chatRoom != room && m.userId != me?.id { unread[room, default: 0] += 1 }
            }
        case "message_deleted":
            if let id = ev["id"] as? Int, let room = ev["room_id"] as? Int { messages[room]?.removeAll { $0.id == id } }
        case "kicked":
            Task { await leaveVoice() }
        case "moved":
            if let id = ev["room_id"] as? Int, let r = rooms.first(where: { $0.id == id }) { Task { await joinVoice(r, password: nil) } }
        case "device_banned", "device_required":
            logout()
            error = sessionError(ApiError(status: 403, code: type, message: ""))
        case "banned":
            logout()
        default: break
        }
    }

    private func sendState() {
        let body: [String: Any] = ["type": "state", "mic_muted": micMuted, "sound_muted": false]
        if let data = try? JSONSerialization.data(withJSONObject: body), let s = String(data: data, encoding: .utf8) {
            wsTask?.send(.string(s)) { _ in }
        }
    }

    // MARK: chat

    func openRoom(_ id: Int) {
        chatRoom = id
        unread[id] = nil
        loadMessages(id)
    }

    func loadMessages(_ room: Int) {
        Task {
            do {
                let data = try await Api.call("GET", "/api/rooms/\(room)/messages?limit=80")
                if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let arr = obj["messages"] as? [Any] {
                    messages[room] = arr.compactMap { parseMsg($0) }
                }
            } catch let e as ApiError { error = e.message } catch { }
        }
    }

    func send(_ text: String) {
        guard let room = chatRoom else { return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return }
        Task {
            do { try await Api.call("POST", "/api/rooms/\(room)/messages", body: ["text": t]) }
            catch let e as ApiError { error = e.message } catch { }
        }
    }

    // MARK: hang

    func joinVoice(_ room: RoomInfo, password: String?) async {
        guard !joiningVoice, voiceRoom != room.id || lk?.connectionState != .connected else { return }
        let announce = voiceRoom != room.id
        joiningVoice = true
        defer { joiningVoice = false }
        do {
            var body: [String: Any] = [:]
            if let p = password, !p.isEmpty { body["password"] = p }
            let data = try await Api.call("POST", "/api/rooms/\(room.id)/join", body: body)
            guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let url = j["url"] as? String, let token = j["token"] as? String else { return }
            await disconnectLK()
            let audio = AudioManager.shared
            audio.isSpeakerOutputPreferred = speakerOn
            if echoCancellation && !audio.isPlatformVoiceProcessingAllowed {
                do { try audio.setPlatformVoiceProcessingAllowed(true) }
                catch { mediaLog.warning("Apple voice processing unavailable: \((error as NSError).code, privacy: .public)") }
            }
            let opts = AudioCaptureOptions(
                echoCancellation: echoCancellation, autoGainControl: autoGain,
                noiseSuppression: noiseSuppression, highpassFilter: noiseSuppression
            )
            let r = Room(roomOptions: RoomOptions(defaultAudioCaptureOptions: opts))
            try await r.connect(url: url, token: token)
            lk = r
            voiceRoom = room.id
            voicePassword = password
            lastVoiceRoom = room.id
            passwordFor = nil
            try? await r.localParticipant.setMicrophone(enabled: !micMuted)
            guard lk === r else { return }
            applySpeaker()
            if announce { playJoinSound() }
            startSpeakPoll(r)
            sendState()
        } catch let e as ApiError {
            if e.code == "room_locked" { passwordFor = room } else { error = e.message }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func leaveVoice() async {
        lastVoiceRoom = nil
        if voiceRoom == nil && lk == nil { return }
        voiceRoom = nil
        stopScreen()
        videos = []
        speaking = []
        speakTask?.cancel()
        await disconnectLK()
        do { try await Api.call("POST", "/api/voice/leave") } catch { }
    }

    private func disconnectLK() async {
        guard let r = lk else { return }
        stopScreen()
        lk = nil
        cameraOn = false
        videos = []
        speaking = []
        await r.disconnect()
        removeSpeakerIdleFilter()
    }

    func toggleMic() {
        micMuted.toggle()
        let on = !micMuted
        if let r = lk { Task { try? await r.localParticipant.setMicrophone(enabled: on) } }
        sendState()
    }

    func toggleCamera() {
        guard let r = lk, !cameraChanging else { return }
        cameraChanging = true
        let enable = !cameraOn
        if enable && !canShare(.camera, in: r) {
            cameraChanging = false
            return
        }
        Task {
            defer { cameraChanging = false }
            let participant = r.localParticipant
            do {
                if enable {
                    guard try await participant.setCamera(enabled: true) != nil else {
                        if lk === r {
                            error = L("A kamera nem indult el.", "The camera did not start.", "Die Kamera wurde nicht gestartet.")
                        }
                        return
                    }
                    mediaLog.info("Camera published")
                } else if let camera = participant.trackPublications.values.first(where: { $0.source == .camera }) as? LocalTrackPublication {
                    // Removing the publication tells other clients to remove the video tile.
                    // LiveKit also stops local camera capture when unpublishing.
                    try await participant.unpublish(publication: camera)
                }
            } catch {
                mediaLog.error("Camera operation failed: \((error as NSError).code, privacy: .public)")
                if lk === r { self.error = error.localizedDescription }
            }
            guard lk === r else { return }
            if let camera = participant.trackPublications.values.first(where: { $0.source == .camera }) {
                cameraOn = camera.track != nil && !camera.isMuted
            } else {
                cameraOn = false
            }
            refreshVideos(r)
        }
    }

    func switchCamera() {
        guard cameraOn, !cameraChanging, let r = lk, r.connectionState == .connected,
              let publication = r.localParticipant.trackPublications.values.first(where: { $0.source == .camera }),
              let track = publication.track as? LocalVideoTrack,
              let capturer = track.capturer as? CameraCapturer else { return }

        cameraChanging = true
        let previousOptions = capturer.options
        Task {
            defer { cameraChanging = false }
            do {
                // Keep the published track so remote viewers stay subscribed.
                if try await capturer.switchCameraPosition() { return }
            } catch {
                mediaLog.error("Camera switch failed: \((error as NSError).code, privacy: .public)")
            }

            guard lk === r else { return }
            _ = try? await capturer.set(options: previousOptions)
            guard lk === r else { return }
            error = L("A kameraváltás nem sikerült.", "Could not switch cameras.", "Die Kamera konnte nicht gewechselt werden.")
        }
    }

    /// Teljes képernyő megosztása: az iOS rendszer-közvetítő (ReplayKit) képkockákat küld a kiegészítőn át ide.
    func toggleScreen() {
        if screenOn { stopScreen(); return }
        guard let r = lk, canShare(.screenShareVideo, in: r) else { return }
        guard BroadcastPicker.uploadExtensionID() != nil else {
            error = L("Hiányzik az iOS képernyőmegosztó kiegészítő.",
                      "The iOS screen sharing extension is missing.",
                      "Die iOS-Bildschirmfreigabe-Erweiterung fehlt.")
            return
        }
        let rec = ScreenReceiver()
        rec.onFrame = { [weak self, weak rec] pixels in
            guard let self, let rec, self.screenReceiver === rec else { return }
            self.pushScreenFrame(pixels)
        }
        rec.onConnected = { [weak self, weak rec] in
            guard let self, let rec, self.screenReceiver === rec else { return }
            self.showScreenPicker = false
            self.mediaLog.info("ReplayKit connected")
        }
        rec.onEnded = { [weak self, weak rec] in
            guard let self, let rec, self.screenReceiver === rec else { return }
            self.stopScreen()
        }
        do { try rec.start() } catch { self.error = "A képernyőmegosztás nem indítható: \(error.localizedDescription)"; return }
        screenReceiver = rec
        screenOn = true
        showScreenPicker = true
        // Ha egy perc alatt nem indul el a rendszer-közvetítés, leáll a várakozás.
        Task { [weak self, weak rec] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard let self, let rec, self.screenReceiver === rec, self.screenTrack == nil else { return }
            self.stopScreen()
            self.mediaLog.error("ReplayKit did not deliver a frame")
            self.error = L("Az iOS közvetítő nem küldött képet.",
                           "The iOS broadcast did not send any video.",
                           "Die iOS-Übertragung hat keine Bilder gesendet.")
        }
    }

    func stopScreen() {
        screenReceiver?.stop(); screenReceiver = nil
        showScreenPicker = false
        screenOn = false
        let pub = screenPub, r = lk
        screenTrack = nil; screenPub = nil
        if let pub = pub, let r = r { Task { try? await r.localParticipant.unpublish(publication: pub) } }
    }

    private func pushScreenFrame(_ pixels: CVPixelBuffer) {
        guard screenOn, let r = lk else { return }
        // A LiveKit a közzétételkor az első képkockából tudja meg a kép méretét, ezért a képkockákat
        // a közzététel közben is folyamatosan küldjük a sávba.
        if screenTrack == nil {
            let track = LocalVideoTrack.createBufferTrack()
            screenTrack = track
            Task { [weak self] in
                do {
                    let pub = try await r.localParticipant.publish(videoTrack: track)
                    guard let self = self else { return }
                    if self.lk === r && self.screenOn && self.screenTrack === track {
                        self.screenPub = pub
                        self.mediaLog.info("Screen published")
                    } else {
                        try? await r.localParticipant.unpublish(publication: pub)
                    }
                } catch {
                    guard let self = self, self.screenTrack === track else { return }
                    self.mediaLog.error("Screen publication failed: \((error as NSError).code, privacy: .public)")
                    self.error = error.localizedDescription
                    self.stopScreen()
                }
            }
        }
        if let cap = screenTrack?.capturer as? BufferCapturer, let sample = ScreenReceiver.sampleBuffer(from: pixels) { cap.capture(sample) }
    }

    private func canShare(_ source: Track.Source, in room: Room) -> Bool {
        guard room.connectionState == .connected else {
            error = L("A hangszoba még csatlakozik.", "The voice room is still connecting.",
                      "Die Verbindung zum Sprachraum wird noch aufgebaut.")
            return false
        }
        let permissions = room.localParticipant.permissions
        guard permissions.canPublish,
              permissions.canPublishSources.isEmpty || permissions.canPublishSources.contains(source.rawValue) else {
            error = L("Ebben a hangszobában nincs jogosultságod ehhez a megosztáshoz.",
                      "You do not have permission for this type of sharing in this voice room.",
                      "Du hast keine Berechtigung für diese Freigabe in diesem Sprachraum.")
            mediaLog.error("Sharing denied for source \(source.rawValue, privacy: .public)")
            return false
        }
        return true
    }

    private func refreshVideos(_ r: Room) {
        var out: [VideoTile] = []
        func collect(_ p: Participant, _ name: String) {
            for pub in p.trackPublications.values {
                guard let t = pub.track as? VideoTrack, !pub.isMuted else { continue }
                out.append(VideoTile(id: (p.identity?.stringValue ?? name) + "/" + String(describing: pub.sid), name: name, isScreen: pub.source == .screenShareVideo, track: t))
            }
        }
        collect(r.localParticipant, me?.name ?? "")
        for p in r.remoteParticipants.values {
            let uid = Int((p.identity?.stringValue ?? "").dropFirst()) ?? -1
            collect(p, members.first { $0.id == uid }?.name ?? (p.name ?? ""))
        }
        out.sort { $0.id < $1.id }
        if out.count != videos.count || zip(out, videos).contains(where: { pair in
            pair.0.id != pair.1.id || pair.0.name != pair.1.name || pair.0.track !== pair.1.track
        }) { videos = out }
    }

    func toggleSpeaker() {
        speakerOn.toggle()
        applySpeaker()
    }

    private func applySpeaker() {
        let audio = AudioManager.shared
        audio.isSpeakerOutputPreferred = speakerOn
        if audio.isVoiceProcessingAGCEnabled != autoGain {
            audio.isVoiceProcessingAGCEnabled = autoGain
        }
        if speakerOn {
            if audio.renderPreProcessingDelegate !== speakerIdleFilter {
                audio.renderPreProcessingDelegate = speakerIdleFilter
                mediaLog.info("Speakerphone idle-noise attenuation enabled")
            }
        } else {
            removeSpeakerIdleFilter()
        }
    }

    private func removeSpeakerIdleFilter() {
        let audio = AudioManager.shared
        if audio.renderPreProcessingDelegate === speakerIdleFilter {
            audio.renderPreProcessingDelegate = nil
        }
    }

    private func playJoinSound() {
        if joinSound == nil, let url = Bundle.main.url(forResource: "room-join", withExtension: "wav") {
            joinSound = try? AVAudioPlayer(contentsOf: url)
        }
        if let joinSound {
            joinSound.currentTime = 0
            joinSound.play()
        }
    }

    private func startSpeakPoll(_ initialRoom: Room) {
        speakTask?.cancel()
        var peers = Set(initialRoom.remoteParticipants.keys)
        speakTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self = self else { return }
                if let r = self.lk, r.connectionState == .disconnected, let room = self.voiceRoom, !self.joiningVoice,
                   let info = self.rooms.first(where: { $0.id == room }) {
                    // A hangkapcsolat megszakadt (pl. zárolt képernyő): magától újracsatlakozik ugyanabba a szobába.
                    await self.joinVoice(info, password: self.voicePassword)
                }
                if let r = self.lk, r.connectionState == .connected {
                    let connectedPeers = Set(r.remoteParticipants.keys)
                    if !connectedPeers.isSubset(of: peers) { self.playJoinSound() }
                    peers = connectedPeers
                    var out = Set<Int>()
                    for p in r.remoteParticipants.values where p.isSpeaking {
                        if let s = p.identity?.stringValue, s.hasPrefix("u"), let id = Int(s.dropFirst()) { out.insert(id) }
                    }
                    if r.localParticipant.isSpeaking, let my = self.me?.id { out.insert(my) }
                    self.speaking = out
                    self.refreshVideos(r)
                }
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
    }
}
