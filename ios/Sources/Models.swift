import Foundation

struct RoomInfo: Codable, Identifiable, Equatable {
    let id: Int
    var parentId: Int?
    var name: String
    var topic: String?
    var hasPassword: Bool?
    var minPosition: Int?
    var maxUsers: Int?
    var position: Int?
}

struct Member: Codable, Identifiable, Equatable {
    let id: Int
    var name: String
    var online: Bool?
    var voiceRoom: Int?
    var micMuted: Bool?
    var soundMuted: Bool?
    var serverMuted: Bool?
}

struct FileInfo: Codable, Equatable {
    let id: String
    var name: String?
    var mime: String?
}

struct Msg: Codable, Identifiable, Equatable {
    let id: Int
    var roomId: Int?
    var userId: Int
    var userName: String
    var text: String
    var createdAt: Int
    var file: FileInfo?
}

struct Me: Codable, Equatable {
    let id: Int
    var name: String
    var role: String?
    var position: Int?
    var perms: [String]?
}

func decodeJSON<T: Decodable>(_ type: T.Type, from any: Any?) -> T? {
    guard let any = any, JSONSerialization.isValidJSONObject(any),
          let data = try? JSONSerialization.data(withJSONObject: any) else { return nil }
    let d = JSONDecoder()
    d.keyDecodingStrategy = .convertFromSnakeCase
    return try? d.decode(T.self, from: data)
}

func decodeJSON<T: Decodable>(_ type: T.Type, data: Data) -> T? {
    let d = JSONDecoder()
    d.keyDecodingStrategy = .convertFromSnakeCase
    return try? d.decode(T.self, from: data)
}

/// A szobák fája: szülő után a gyerekek, mélységgel.
func treeOrder(_ rooms: [RoomInfo]) -> [(room: RoomInfo, depth: Int)] {
    let ids = Set(rooms.map { $0.id })
    let sorted = rooms.sorted { ($0.position ?? 0, $0.id) < ($1.position ?? 0, $1.id) }
    var kids: [Int: [RoomInfo]] = [:]
    for r in sorted {
        let parent = (r.parentId != nil && ids.contains(r.parentId!)) ? r.parentId! : 0
        kids[parent, default: []].append(r)
    }
    var out: [(room: RoomInfo, depth: Int)] = []
    func walk(_ parent: Int, _ depth: Int) {
        for r in kids[parent] ?? [] { out.append((r, depth)); walk(r.id, depth + 1) }
    }
    walk(0, 0)
    return out
}
