import Foundation

/// Разбор экспортного QR из DMSS: base64( gzip( JSON-массив устройств ) ).
/// Поле "ip" у P2P-устройств содержит серийный номер, а не IP.
enum DMSSImport {
    private struct Device: Decodable {
        let port: Int?
        let userName: String?
        let deviceName: String?
        let channelCount: Int?
        let passWord: String?
        let ip: String?
    }

    /// Возвращает по одной камере на каждый канал устройства (регистратор на 16 каналов = 16 камер).
    static func cameras(from raw: String) -> [Camera]? {
        let cleaned = raw.filter { !$0.isWhitespace }
        guard cleaned.hasPrefix("H4sI"),
              let gz = Data(base64Encoded: cleaned),
              let json = gunzip(gz),
              let devices = try? JSONDecoder().decode([Device].self, from: json),
              !devices.isEmpty else { return nil }

        var result: [Camera] = []
        for d in devices {
            let n = max(1, min(d.channelCount ?? 1, 64))
            let addr = d.ip ?? ""
            let isIP = addr.split(separator: ".").count == 4 && addr.allSatisfy { $0.isNumber || $0 == "." }
            for ch in 1...n {
                var c = Camera()
                let base = (d.deviceName?.isEmpty == false) ? d.deviceName! : "Камера"
                c.name = n > 1 ? "\(base) \(ch)" : base
                c.channel = ch
                c.username = d.userName ?? "admin"
                c.password = d.passWord ?? ""
                if isIP { c.host = addr } else { c.serial = addr.uppercased() }
                result.append(c)
            }
        }
        return result
    }

    /// gzip → данные (заголовок и хвост снимаем сами, дальше raw deflate через Compression).
    static func gunzip(_ d: Data) -> Data? {
        let b = [UInt8](d)
        guard b.count > 18, b[0] == 0x1f, b[1] == 0x8b, b[2] == 8 else { return nil }
        let flg = b[3]
        var i = 10
        if flg & 4 != 0 {
            guard i + 2 <= b.count else { return nil }
            i += 2 + (Int(b[i]) | (Int(b[i + 1]) << 8))
        }
        if flg & 8 != 0 { while i < b.count && b[i] != 0 { i += 1 }; i += 1 }
        if flg & 16 != 0 { while i < b.count && b[i] != 0 { i += 1 }; i += 1 }
        if flg & 2 != 0 { i += 2 }
        guard i < b.count - 8 else { return nil }
        let deflated = Data(b[i..<(b.count - 8)])
        guard let out = try? (deflated as NSData).decompressed(using: .zlib) else { return nil }
        return out as Data
    }
}
