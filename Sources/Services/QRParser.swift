import Foundation

enum QRParser {
    /// Достаёт серийный номер из содержимого QR (URL с sn=..., "SN:XXXX" или просто строка).
    static func serial(from raw: String) -> String? {
        if let items = URLComponents(string: raw)?.queryItems {
            for key in ["sn", "serialNumber", "serial", "deviceId", "devId"] {
                if let v = items.first(where: { $0.name.lowercased() == key.lowercased() })?.value,
                   !v.isEmpty { return v.uppercased() }
            }
        }
        let tokens = raw
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 10 && $0.count <= 24 }
        if let t = tokens.first(where: { $0.count == 15 }) { return t.uppercased() }
        return tokens.max(by: { $0.count < $1.count })?.uppercased()
    }
}
