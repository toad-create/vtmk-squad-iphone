import Foundation
import Security
import UIKit

@MainActor
enum SquadDevice {
    private static let key = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "hu.vtmk.squad.device",
        kSecAttrAccount as String: "vendor-id"
    ] as [String: Any]

    static func identifier() throws -> String {
        if let stored = storedID() { return format(stored) }
        guard let id = UIDevice.current.identifierForVendor else {
            throw ApiError(status: 0, code: "device_unavailable", message: "Device identifier is unavailable.")
        }
        var attributes = key
        attributes[kSecValueData as String] = Data(id.uuidString.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if SecItemAdd(attributes as CFDictionary, nil) == errSecDuplicateItem, let stored = storedID() {
            return format(stored)
        }
        return format(id)
    }

    private static func storedID() -> UUID? {
        var query = key
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let value = String(data: data, encoding: .utf8) else { return nil }
        return UUID(uuidString: value)
    }

    private static func format(_ id: UUID) -> String {
        "ios:" + id.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }
}
