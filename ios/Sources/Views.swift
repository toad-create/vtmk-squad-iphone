import SwiftUI
import AVFoundation
import AVKit
import WebKit
import LiveKit

private let bg = Color(red: 0.043, green: 0.059, blue: 0.11)
private let card = Color(red: 0.075, green: 0.102, blue: 0.176)
private let brand = Color(red: 0.184, green: 0.42, blue: 1.0)
private let accent = Color(red: 1.0, green: 0.604, blue: 0.122)
private let muted = Color(red: 0.56, green: 0.6, blue: 0.71)
private let good = Color(red: 0.07, green: 0.72, blue: 0.42)

/// Egyszerű, három nyelvű feliratok (a rendszer nyelve szerint).
func L(_ hu: String, _ en: String, _ de: String) -> String {
    let chosen = UserDefaults.standard.string(forKey: "lang") ?? "auto"
    let code: Substring = chosen == "auto" ? (Locale.preferredLanguages.first?.prefix(2) ?? "en") : Substring(chosen)
    switch code {
    case "hu": return hu
    case "de": return de
    default: return en
    }
}

struct RootView: View {
    @EnvironmentObject var model: Model

    var body: some View {
        ZStack {
            bg.ignoresSafeArea()
            if model.loggedIn { MainView() } else { LoginView() }
        }
        .id(model.lang)
        .alert(isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Alert(title: Text("VTMK SQUAD"), message: Text(model.error ?? ""), dismissButton: .default(Text("OK")))
        }
    }
}

struct LoginView: View {
    @EnvironmentObject var model: Model
    @State private var server = ""
    @State private var login = ""
    @State private var name = ""
    @State private var password = ""
    @State private var registering = false
    @State private var showServer = false
    private static let defaultServer = "https://szerver.vtmk.hu"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("VTMK SQUAD").font(.system(size: 32, weight: .heavy)).foregroundColor(accent).padding(.top, 60)
                // Az alapértelmezett szerver el van rejtve; csak kérésre vagy más szerver esetén látszik a mező.
                if showServer {
                    field(L("Szerver címe", "Server address", "Serveradresse"), text: $server, secure: false, keyboard: .URL)
                } else {
                    Button(L("Szerver módosítása", "Change server", "Server ändern")) { showServer = true }
                        .font(.footnote).foregroundColor(muted)
                }
                if registering {
                    field(L("Felhasználónév", "Username", "Benutzername"), text: $name, secure: false, keyboard: .default)
                    field(L("E-mail", "E-mail", "E-Mail"), text: $login, secure: false, keyboard: .emailAddress)
                } else {
                    field(L("E-mail vagy felhasználónév", "E-mail or username", "E-Mail oder Benutzername"), text: $login, secure: false, keyboard: .emailAddress)
                }
                field(L("Jelszó", "Password", "Passwort"), text: $password, secure: true, keyboard: .default)
                Button(action: submit) {
                    Text(registering ? L("Fiók létrehozása", "Create account", "Konto erstellen") : L("Belépés", "Sign in", "Anmelden"))
                        .bold().frame(maxWidth: .infinity).padding().background(brand).foregroundColor(.white).cornerRadius(12)
                }.disabled(model.busy)
                Button(registering ? L("Már van fiókom", "I already have an account", "Ich habe schon ein Konto") : L("Még nincs fiókom", "I need an account", "Ich brauche ein Konto")) { registering.toggle() }
                if model.busy { Text(L("Csatlakozás…", "Connecting…", "Verbinde…")).foregroundColor(muted) }
            }.padding(24)
        }
        .onAppear {
            let saved = model.savedServer.trimmingCharacters(in: .whitespaces)
            server = saved.isEmpty ? Self.defaultServer : saved
            // Más szerver van mentve: mutassuk, hogy a felhasználó lássa, hova lép be.
            showServer = server.trimmingCharacters(in: CharacterSet(charactersIn: "/")) != Self.defaultServer
            login = model.savedLogin
        }
    }

    private func field(_ title: String, text: Binding<String>, secure: Bool, keyboard: UIKeyboardType) -> some View {
        Group {
            if secure { SecureField(title, text: text) } else {
                TextField(title, text: text).keyboardType(keyboard).autocapitalization(.none).disableAutocorrection(true)
            }
        }
        .padding(12).background(card).cornerRadius(10).foregroundColor(.white)
    }

    private func submit() {
        Task {
            if registering { await model.signUp(server: server, name: name, email: login, password: password) }
            else { await model.signIn(server: server, login: login, password: password) }
        }
    }
}

struct MainView: View {
    @EnvironmentObject var model: Model
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text(model.serverName.isEmpty ? "VTMK SQUAD" : model.serverName).font(.headline)
                    if !model.online { Text(L("Újracsatlakozás…", "Reconnecting…", "Verbinde neu…")).font(.caption).foregroundColor(accent) }
                    else if let me = model.me { Text(me.name).font(.caption).foregroundColor(muted) }
                }
                Spacer()
                Button("⚙︎") { showSettings = true }.font(.title3).padding(.trailing, 8)
                Button(L("Kilépés", "Sign out", "Abmelden")) { model.logout() }
            }
            .padding(.horizontal, 16).padding(.vertical, 10).background(Color.black.opacity(0.35))
            .sheet(isPresented: $showSettings) { SettingsView() }
            if let c = model.chatRoom { ChatView(roomId: c) } else { RoomListView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if !model.videos.isEmpty { VideoStrip().frame(height: 160) }
                if model.voiceRoom != nil { VoiceBar() }
            }
        }
        .sheet(item: $model.passwordFor) { room in PasswordSheet(room: room) }
        .sheet(isPresented: $model.showScreenPicker) { ScreenPickerSheet { model.stopScreen() } }
    }
}

struct RoomListView: View {
    @EnvironmentObject var model: Model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Szobák", "Rooms", "Räume")).font(.footnote).foregroundColor(muted)
                ForEach(treeOrder(model.rooms), id: \.room.id) { item in roomRow(item.room, item.depth) }
                let on = model.members.filter { $0.online == true }
                Text("\(L("Online", "Online", "Online")) — \(on.count)").font(.footnote).foregroundColor(muted).padding(.top, 8)
                ForEach(on) { m in
                    HStack { Circle().fill(good).frame(width: 9, height: 9); Text(m.name) }
                }
            }.padding(12)
        }
    }

    private func roomRow(_ room: RoomInfo, _ depth: Int) -> some View {
        let myPos = model.me?.position ?? 0
        let canAll = model.me?.perms?.contains("manage_rooms") == true
        let reserved = (room.minPosition ?? 0) > myPos && !canAll
        let inRoom = model.members.filter { $0.voiceRoom == room.id }
        let unread = model.unread[room.id] ?? 0
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(((room.hasPassword ?? false) || reserved) ? "🔒" : "#").foregroundColor(muted)
                Text(room.name).fontWeight(.semibold)
                Spacer()
                if unread > 0 { Text("\(unread)").font(.caption).padding(.horizontal, 7).padding(.vertical, 1).background(Color.red).clipShape(Capsule()) }
                if !reserved {
                    Button(action: { Task { await model.joinVoice(room, password: nil) } }) {
                        Text(model.voiceRoom == room.id ? "🔊" : "🎧").padding(6).overlay(RoundedRectangle(cornerRadius: 8).stroke(muted.opacity(0.5)))
                    }.buttonStyle(.plain)
                }
            }
            if reserved { Text(L("Magasabb rangnak fenntartva", "Reserved for a higher rank", "Für einen höheren Rang reserviert")).font(.caption).foregroundColor(muted) }
            else if let t = room.topic, !t.isEmpty { Text(t).font(.caption).foregroundColor(muted) }
            ForEach(inRoom) { m in
                let talking = model.speaking.contains(m.id)
                Text((talking ? "🔊 " : "• ") + m.name + ((m.micMuted == true || m.serverMuted == true) ? "  🔇" : ""))
                    .font(.subheadline).foregroundColor(talking ? good : Color.white.opacity(0.85)).padding(.leading, 12)
            }
        }
        .padding(12).background(card).cornerRadius(12).padding(.leading, CGFloat(depth) * 16)
        .contentShape(Rectangle())
        .onTapGesture { model.openRoom(room.id) }
    }
}

struct ChatView: View {
    @EnvironmentObject var model: Model
    let roomId: Int
    @State private var text = ""

    var body: some View {
        let room = model.rooms.first { $0.id == roomId }
        let list = model.messages[roomId] ?? []
        VStack(spacing: 0) {
            HStack {
                Button("‹ " + L("Vissza", "Back", "Zurück")) { model.chatRoom = nil }
                Text("# " + (room?.name ?? "")).bold().frame(maxWidth: .infinity)
                if let room = room {
                    Button("🎧") { Task { await model.joinVoice(room, password: nil) } }
                }
            }.padding(.horizontal, 12).padding(.vertical, 8)
            if list.isEmpty {
                Text(L("Még nincs üzenet.", "No messages yet.", "Noch keine Nachrichten.")).foregroundColor(muted).frame(maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(list) { m in MessageRow(m: m).id(m.id) }
                        }.padding(.horizontal, 12)
                    }
                    .onChange(of: list.count) { _ in if let last = list.last { proxy.scrollTo(last.id, anchor: .bottom) } }
                    .onAppear { if let last = list.last { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            HStack {
                TextField(L("Üzenet", "Message", "Nachricht"), text: $text).padding(10).background(card).cornerRadius(10)
                Button(L("Küldés", "Send", "Senden")) { model.send(text); text = "" }
                    .padding(.horizontal, 12).padding(.vertical, 10).background(brand).foregroundColor(.white).cornerRadius(10)
            }.padding(8)
        }
    }
}

/// Egy lejátszandó videó: beágyazott weboldal (YouTube/Vimeo) vagy feltöltött videófájl.
struct VideoItem: Identifiable {
    enum Kind { case embed(String), file(URL) }
    let id = UUID()
    let kind: Kind

    /// YouTube és Vimeo hivatkozásokból beágyazható lejátszó (az eredeti oldalra nem kell elnavigálni).
    static func parse(_ url: URL) -> VideoItem? {
        guard let host = url.host?.lowercased() else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        var embed: String?
        if host.hasSuffix("youtube.com") || host.hasSuffix("youtube-nocookie.com") {
            if parts.first == "watch", let v = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "v" })?.value {
                embed = "https://www.youtube.com/embed/\(v)"
            } else if parts.count >= 2, ["shorts", "embed", "live", "v"].contains(parts[0]) {
                embed = "https://www.youtube.com/embed/\(parts[1])"
            }
        } else if host == "youtu.be", let id = parts.first {
            embed = "https://www.youtube.com/embed/\(id)"
        } else if host.hasSuffix("vimeo.com"), let id = parts.last, id.allSatisfy({ $0.isNumber }) {
            embed = "https://player.vimeo.com/video/\(id)"
        }
        guard let e = embed else { return nil }
        let html = "<html><head><meta name='viewport' content='width=device-width,initial-scale=1'></head><body style='margin:0;background:#000'><iframe src='\(e)?autoplay=1&playsinline=1' style='position:absolute;inset:0;width:100%;height:100%;border:0' allow='autoplay; fullscreen; picture-in-picture' allowfullscreen></iframe></body></html>"
        return VideoItem(kind: .embed(html))
    }
}

struct EmbedWebView: UIViewRepresentable {
    let html: String
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.isOpaque = false; v.backgroundColor = .black; v.scrollView.isScrollEnabled = false
        // A baseURL adja a lejátszónak a hivatkozó (Referer) oldalt, enélkül a YouTube hibát ad.
        v.loadHTMLString(html, baseURL: URL(string: "https://vtmk.hu"))
        return v
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct FilePlayer: View {
    let url: URL
    @State private var player: AVPlayer?
    var body: some View {
        Group { if let p = player { VideoPlayer(player: p) } else { Color.black } }
            .onAppear { let p = AVPlayer(url: url); player = p; p.play() }
            .onDisappear { player?.pause() }
    }
}

struct VideoSheet: View {
    let item: VideoItem
    @Environment(\.presentationMode) private var presentation
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            switch item.kind {
            case .embed(let html): EmbedWebView(html: html).ignoresSafeArea(edges: .bottom).padding(.top, 44)
            case .file(let url): FilePlayer(url: url).padding(.top, 44)
            }
            Button(L("Kész", "Done", "Fertig")) { presentation.wrappedValue.dismiss() }
                .padding(12).foregroundColor(.white)
        }
    }
}

/// A szövegben lévő hivatkozásokat kattinthatóvá teszi.
func linkified(_ text: String) -> AttributedString {
    var attr = AttributedString(text)
    guard let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return attr }
    for match in det.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) {
        guard let url = match.url, let r = Range(match.range, in: attr) else { continue }
        attr[r].link = url
        attr[r].foregroundColor = brand
        attr[r].underlineStyle = .single
    }
    return attr
}

struct MessageRow: View {
    let m: Msg
    @State private var video: VideoItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(m.userName).bold().foregroundColor(accent)
                Text(Self.time(m.createdAt)).font(.caption).foregroundColor(muted)
            }
            if !m.text.isEmpty {
                Text(linkified(m.text))
                    .environment(\.openURL, OpenURLAction { url in
                        if let v = VideoItem.parse(url) { video = v; return .handled }
                        return .systemAction
                    })
            }
            if let f = m.file, let url = Api.fileURL(f.id) {
                let mime = f.mime ?? ""
                if mime.hasPrefix("image/") {
                    AsyncImage(url: url) { img in img.resizable().scaledToFit() } placeholder: { ProgressView() }
                        .frame(maxHeight: 220)
                } else if mime.hasPrefix("video/") {
                    Button { video = VideoItem(kind: .file(url)) } label: {
                        Text("▶ " + (f.name ?? L("Videó", "Video", "Video"))).foregroundColor(brand)
                    }
                } else {
                    Link("📎 " + (f.name ?? ""), destination: url).foregroundColor(brand)
                }
            }
        }
        .sheet(item: $video) { VideoSheet(item: $0) }
    }

    static func time(_ secs: Int) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(secs)))
    }
}

struct VoiceBar: View {
    @EnvironmentObject var model: Model

    var body: some View {
        let name = model.rooms.first { $0.id == model.voiceRoom }?.name ?? ""
        VStack(spacing: 6) {
            Text(L("Hangban: ", "In voice: ", "In Sprache: ") + name).font(.footnote).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                barButton(model.micMuted ? "🔇" : "🎤") { model.toggleMic() }
                barButton(model.screenOn ? "🟥🖥" : "🖥") { model.toggleScreen() }
                barButton(model.cameraOn ? "📹" : "📷") { model.toggleCamera() }
                    .disabled(model.cameraChanging)
                    .accessibilityLabel(model.cameraOn ? L("Kamera kikapcsolása", "Turn camera off", "Kamera ausschalten") : L("Kamera bekapcsolása", "Turn camera on", "Kamera einschalten"))
                barButton(model.speakerOn ? "🔊" : "📞") { model.toggleSpeaker() }
                    .accessibilityLabel(model.speakerOn ? L("Kihangosítás kikapcsolása", "Turn speakerphone off", "Freisprechen ausschalten") : L("Kihangosítás bekapcsolása", "Turn speakerphone on", "Freisprechen einschalten"))
                Button(action: { Task { await model.leaveVoice() } }) {
                    Text("✕").frame(maxWidth: .infinity).padding(.vertical, 8).background(Color.red).cornerRadius(8)
                }.buttonStyle(.plain)
            }
        }
        .padding(10).background(Color(red: 0.086, green: 0.129, blue: 0.23))
    }

    private func barButton(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).frame(maxWidth: .infinity).padding(.vertical, 8).overlay(RoundedRectangle(cornerRadius: 8).stroke(muted.opacity(0.5)))
        }.buttonStyle(.plain)
    }
}

struct PasswordSheet: View {
    @EnvironmentObject var model: Model
    let room: RoomInfo
    @State private var password = ""

    var body: some View {
        VStack(spacing: 16) {
            Text(room.name).font(.headline)
            SecureField(L("Szobajelszó", "Room password", "Raumpasswort"), text: $password).padding(12).background(card).cornerRadius(10)
            HStack {
                Button(L("Mégse", "Cancel", "Abbrechen")) { model.passwordFor = nil }
                Spacer()
                Button("OK") { Task { await model.joinVoice(room, password: password) } }
            }
        }.padding(24)
    }
}

struct VideoStrip: View {
    @EnvironmentObject var model: Model
    @State private var big: String?

    var body: some View {
        let enlarged = model.videos.first { $0.id == big }
        let shown = enlarged.map { [$0] } ?? model.videos
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(shown) { v in
                    ZStack(alignment: .bottomLeading) {
                        SwiftUIVideoView(v.track, layoutMode: .fit).background(Color.black)
                        Text((v.isScreen ? "🖥 " : "📹 ") + v.name).font(.caption).padding(4).background(Color.black.opacity(0.6))
                    }
                    .frame(width: enlarged == nil ? 240 : UIScreen.main.bounds.width - 16, height: 135)
                    .cornerRadius(8)
                    .onTapGesture { big = enlarged == nil ? v.id : nil }
                }
            }.padding(8)
        }
        .background(Color.black.opacity(0.4))
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: Model
    @Environment(\.presentationMode) private var presentation

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(L("Nyelv", "Language", "Sprache"))) {
                    Picker(L("Nyelv", "Language", "Sprache"), selection: $model.lang) {
                        Text(L("Automatikus (rendszer)", "Automatic (system)", "Automatisch (System)")).tag("auto")
                        Text("Magyar").tag("hu")
                        Text("English").tag("en")
                        Text("Deutsch").tag("de")
                    }
                }
                Section(header: Text(L("Csatlakozás", "Joining", "Beitreten"))) {
                    Toggle(L("Belépéskor automatikus csatlakozás az első szobához", "Join the first room automatically", "Beim Start automatisch dem ersten Raum beitreten"), isOn: $model.autoJoin)
                }
                Section(header: Text(L("Mikrofon", "Microphone", "Mikrofon")),
                        footer: Text(L("A hangbeállítások a következő csatlakozáskor lépnek életbe (lépj ki a szobából és vissza).", "Audio options apply the next time you join a room.", "Audio-Optionen gelten beim nächsten Beitritt."))) {
                    Toggle(L("Zajszűrés (pl. zörej, ha a kezedben van)", "Noise suppression (e.g. handling noise)", "Rauschunterdrückung (z. B. Griffgeräusche)"), isOn: $model.noiseSuppression)
                    Toggle(L("Visszhangszűrés", "Echo cancellation", "Echounterdrückung"), isOn: $model.echoCancellation)
                    Toggle(L("Automatikus mikrofonerősítés", "Automatic microphone gain", "Automatische Mikrofonverstärkung"), isOn: $model.autoGain)
                    Button(L("iOS mikrofonmód (Hangkiemelés)…", "iOS microphone mode (Voice Isolation)…", "iOS-Mikrofonmodus (Stimmisolierung)…")) {
                        if #available(iOS 15.0, *) { AVCaptureDevice.showSystemUserInterface(.microphoneModes) }
                    }
                }
                Section(footer: Text(L("A Hangkiemelés iPhone XS-től és újabb készülékeken érhető el. iPhone 7-en a fenti zajszűrés működik.", "Voice Isolation needs iPhone XS or newer. On iPhone 7 the noise suppression above is used.", "Stimmisolierung ab iPhone XS. Beim iPhone 7 gilt die Rauschunterdrückung oben."))) { EmptyView() }
            }
            .navigationBarTitle(L("Beállítások", "Settings", "Einstellungen"), displayMode: .inline)
            .navigationBarItems(trailing: Button(L("Kész", "Done", "Fertig")) { presentation.wrappedValue.dismiss() })
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}
