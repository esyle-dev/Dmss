import SwiftUI
import VLCKitSPM

/// Плеер с низкой задержкой, аппаратным декодированием и watchdog-ом:
/// если картинка замерла или поток оборвался — переподключается сам.
final class PlayerController: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let player = VLCMediaPlayer()
    @Published var status = "Подключение…"

    private var url: URL?
    private var muted = true
    private var timer: Timer?
    private var wantsPlay = false
    private var reconnecting = false
    private var live = false
    private var lastTime: Int32 = -1
    private var stall = 0
    private var retries = 0

    func start(url: URL?, muted: Bool) {
        guard let url else { status = "Ищу камеру в сети…"; return }
        self.url = url
        self.muted = muted
        wantsPlay = true
        retries = 0
        player.delegate = self
        open()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func stop() {
        wantsPlay = false
        timer?.invalidate(); timer = nil
        player.stop()
    }

    func setMuted(_ m: Bool) {
        muted = m
        player.audio?.volume = m ? 0 : 100
    }

    private func open() {
        guard let url, wantsPlay else { return }
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=150")   // маленький буфер = малая задержка
        media.addOption(":live-caching=150")
        media.addOption(":rtsp-tcp")              // TCP: без потерь пакетов и «ряби» по Wi-Fi/VPN
        media.addOption(":avcodec-hw=any")        // VideoToolbox
        media.addOption(":clock-jitter=0")
        media.addOption(":clock-synchro=0")
        player.media = media
        player.play()
        reconnecting = false
        live = false
        lastTime = -1
        stall = 0
        status = "Подключение…"
    }

    private func tick() {
        guard wantsPlay, !reconnecting else { return }
        let t = player.time.intValue
        if player.isPlaying && t != lastTime {
            lastTime = t; stall = 0; retries = 0
            if !live { live = true; status = "" }
            return
        }
        stall += 1
        if stall >= (live ? 4 : 8) { reconnect() }
    }

    private func reconnect() {
        guard wantsPlay, !reconnecting else { return }
        reconnecting = true
        retries += 1
        live = false
        status = "Переподключение…"
        player.stop()
        let delay = min(Double(1 << min(retries, 3)), 8)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.open() }
    }

    func mediaPlayerStateChanged(_ aNotification: Notification) {
        DispatchQueue.main.async {
            switch self.player.state {
            case .playing: self.player.audio?.volume = self.muted ? 0 : 100
            case .error, .ended: self.reconnect()
            default: break
            }
        }
    }
}

struct VLCSurface: UIViewRepresentable {
    let player: VLCMediaPlayer
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .black
        player.drawable = v
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct PlayerView: View {
    let camera: Camera
    let main: Bool
    var active = true
    var muted = true
    @StateObject private var ctrl = PlayerController()

    var body: some View {
        ZStack {
            VLCSurface(player: ctrl.player)
            if !ctrl.status.isEmpty {
                VStack(spacing: 6) {
                    ProgressView().tint(.white)
                    Text(ctrl.status).font(.caption)
                }
                .foregroundColor(.white)
            }
        }
        .onAppear { if active { ctrl.start(url: camera.url(main: main), muted: muted) } }
        .onDisappear { ctrl.stop() }
        .onChange(of: active) { on in
            if on { ctrl.start(url: camera.url(main: main), muted: muted) } else { ctrl.stop() }
        }
        .onChange(of: muted) { ctrl.setMuted($0) }
        .onChange(of: camera) { _ in
            if active { ctrl.start(url: camera.url(main: main), muted: muted) }
        }
    }
}
