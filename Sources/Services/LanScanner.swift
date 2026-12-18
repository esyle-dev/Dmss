import Foundation
import Network
import Darwin

/// Простейший запрос к Dahua HTTP API (digest/basic авторизация).
enum DahuaAPI {
    private final class Auth: NSObject, URLSessionTaskDelegate {
        let user: String, pass: String
        init(_ u: String, _ p: String) { user = u; pass = p }
        func urlSession(_ s: URLSession, task: URLSessionTask,
                        didReceive ch: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            if ch.previousFailureCount > 0 { completionHandler(.cancelAuthenticationChallenge, nil) }
            else { completionHandler(.useCredential, URLCredential(user: user, password: pass, persistence: .forSession)) }
        }
    }

    static func serial(host: String, user: String, pass: String) async -> String? {
        guard let url = URL(string: "http://\(host)/cgi-bin/magicBox.cgi?action=getSerialNo") else { return nil }
        let session = URLSession(configuration: .ephemeral, delegate: Auth(user, pass), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var req = URLRequest(url: url); req.timeoutInterval = 3
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        return text.split(separator: "=").last?
            .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}

enum LanScanner {
    private final class Once {
        private let lock = NSLock(); private var done = false
        func run(_ f: () -> Void) { lock.lock(); defer { lock.unlock() }; if !done { done = true; f() } }
    }

    static func probe(host: String, port: UInt16, timeout: Double = 0.7) async -> Bool {
        await withCheckedContinuation { cont in
            let conn = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
            let once = Once()
            func finish(_ ok: Bool) { once.run { conn.cancel(); cont.resume(returning: ok) } }
            conn.stateUpdateHandler = { st in
                switch st {
                case .ready: finish(true)
                case .failed, .cancelled: finish(false)
                default: break
                }
            }
            conn.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }

    static func localIPv4() -> String? {
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return nil }
        defer { freeifaddrs(addrs) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            let ifa = cur.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
               String(cString: ifa.ifa_name) == "en0" {
                var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(addr, socklen_t(addr.pointee.sa_len), &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST)
                return String(cString: buf)
            }
            p = ifa.ifa_next
        }
        return nil
    }

    /// Ищет в локальной /24 камеру с нужным серийным номером.
    /// Возвращает (адрес, сколько устройств с открытым RTSP-портом найдено).
    static func find(serial: String, user: String, pass: String, port: UInt16) async -> (host: String?, openCount: Int) {
        guard let ip = localIPv4() else { return (nil, 0) }
        let prefix = ip.split(separator: ".").prefix(3).joined(separator: ".")
        let open: [String] = await withTaskGroup(of: String?.self) { group in
            for i in 1...254 {
                let h = "\(prefix).\(i)"
                group.addTask { await probe(host: h, port: port) ? h : nil }
            }
            var r: [String] = []
            for await h in group { if let h { r.append(h) } }
            return r
        }
        let want = serial.uppercased()
        for h in open {
            if let sn = await DahuaAPI.serial(host: h, user: user, pass: pass), sn == want { return (h, open.count) }
        }
        return (nil, open.count)
    }
}
