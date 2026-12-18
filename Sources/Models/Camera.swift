import Foundation

struct Camera: Identifiable, Codable, Hashable {
    var id = UUID()
    var name = ""
    var serial = ""
    var host = ""            // IP, DNS-имя или Tailscale-адрес камеры
    var rtspPort = 554
    var username = "admin"
    var password = ""
    var channel = 1
    var relayHost = ""       // go2rtc, например "100.64.0.5:8554"
    var relayName = ""       // имя потока в go2rtc, например "door" (и "door_sub")

    /// main = основной поток (полный экран), иначе подпоток (плитка в сетке)
    func url(main: Bool) -> URL? {
        if !relayHost.isEmpty && !relayName.isEmpty {
            return URL(string: "rtsp://\(relayHost)/\(relayName)\(main ? "" : "_sub")")
        }
        guard !host.isEmpty else { return nil }
        let ok = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let u = username.addingPercentEncoding(withAllowedCharacters: ok) ?? ""
        let p = password.addingPercentEncoding(withAllowedCharacters: ok) ?? ""
        return URL(string: "rtsp://\(u):\(p)@\(host):\(rtspPort)/cam/realmonitor?channel=\(channel)&subtype=\(main ? 0 : 1)")
    }
}

@MainActor
final class CameraStore: ObservableObject {
    @Published var cameras: [Camera] = [] { didSet { save() } }
    private let fileURL = FileManager.default
        .urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("cameras.json")

    init() {
        if let d = try? Data(contentsOf: fileURL),
           let c = try? JSONDecoder().decode([Camera].self, from: d) {
            cameras = c
        }
    }

    func upsert(_ c: Camera) {
        if let i = cameras.firstIndex(where: { $0.id == c.id }) { cameras[i] = c }
        else { cameras.append(c) }
    }

    func remove(_ c: Camera) { cameras.removeAll { $0.id == c.id } }

    /// Добавляет пачку камер, пропуская уже существующие (тот же серийник + канал).
    func add(_ list: [Camera]) {
        var arr = cameras
        for c in list {
            if !c.serial.isEmpty, arr.contains(where: { $0.serial == c.serial && $0.channel == c.channel }) { continue }
            arr.append(c)
        }
        cameras = arr
    }

    /// Подставляет адрес и порт всем каналам одного устройства (по серийному номеру).
    func applyHost(_ host: String, port: Int, toSerial serial: String) {
        var arr = cameras
        for i in arr.indices where arr[i].serial == serial {
            arr[i].host = host
            arr[i].rtspPort = port
        }
        cameras = arr
    }

    /// Для камер без адреса ищет устройство в домашней сети по серийному номеру.
    func resolveHosts() async {
        let pending = cameras.filter { $0.host.isEmpty && $0.relayHost.isEmpty && !$0.serial.isEmpty }
        let groups = Dictionary(grouping: pending) { "\($0.serial)|\($0.username)|\($0.password)|\($0.rtspPort)" }
        for (_, list) in groups {
            let f = list[0]
            let r = await LanScanner.find(serial: f.serial, user: f.username, pass: f.password,
                                          port: UInt16(clamping: f.rtspPort))
            guard let h = r.host else { continue }
            let ids = Set(list.map { $0.id })
            var arr = cameras
            for i in arr.indices where ids.contains(arr[i].id) { arr[i].host = h }
            cameras = arr
        }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(cameras) {
            try? d.write(to: fileURL, options: [.atomic, .completeFileProtection])
        }
    }
}

// MARK: - Экспорт / импорт по QR (как «Экспорт устройства» в DMSS)
extension Camera {
    private struct Shared: Codable {
        var n: String, s: String, h: String
        var p: Int
        var u: String, pw: String
        var c: Int
        var rh: String, rn: String
    }

    private static let prefix = "mycams://camera?d="

    /// Строка для QR-кода. Внутри лежит пароль камеры!
    func exportString() -> String {
        let payload = Shared(n: name, s: serial, h: host, p: rtspPort, u: username,
                             pw: password, c: channel, rh: relayHost, rn: relayName)
        let data = (try? JSONEncoder().encode(payload)) ?? Data()
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return Camera.prefix + b64
    }

    /// Разбирает строку из QR, экспортированного другим телефоном.
    static func fromExport(_ raw: String) -> Camera? {
        guard raw.hasPrefix(prefix) else { return nil }
        var b64 = String(raw.dropFirst(prefix.count))
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64),
              let s = try? JSONDecoder().decode(Shared.self, from: data) else { return nil }
        return Camera(name: s.n, serial: s.s, host: s.h, rtspPort: s.p, username: s.u,
                      password: s.pw, channel: s.c, relayHost: s.rh, relayName: s.rn)
    }
}
