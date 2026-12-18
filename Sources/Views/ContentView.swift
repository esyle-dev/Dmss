import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: CameraStore
    @State private var showAdd = false
    @State private var editing: Camera?
    @State private var fullscreen: Camera?
    @State private var exporting: Camera?
    @State private var showImport = false
    @State private var importResult: Int?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                if store.cameras.isEmpty {
                    Text("Камер пока нет.\nНажмите «+», чтобы добавить по QR или серийному номеру.")
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                        .padding(.top, 80)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 8)], spacing: 8) {
                    ForEach(store.cameras) { cam in
                        ZStack(alignment: .bottomLeading) {
                            PlayerView(camera: cam, main: false, active: fullscreen == nil)
                                .aspectRatio(16 / 9, contentMode: .fit)
                            Text(cam.name.isEmpty ? cam.serial : cam.name)
                                .font(.caption.bold())
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(.black.opacity(0.55))
                                .foregroundColor(.white)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                        .onTapGesture { fullscreen = cam }
                        .contextMenu {
                            Button("Изменить") { editing = cam }
                            Button("Экспорт (QR)") { exporting = cam }
                            Button("Удалить", role: .destructive) { store.remove(cam) }
                        }
                    }
                }
                .padding(8)
            }
            .navigationTitle("Камеры")
            .toolbar {
                Menu {
                    Button { showAdd = true } label: { Label("Добавить камеру", systemImage: "plus") }
                    Button { showImport = true } label: { Label("Импорт по QR", systemImage: "qrcode.viewfinder") }
                } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showAdd) { AddCameraView(initial: nil) }
        .sheet(item: $editing) { AddCameraView(initial: $0) }
        .sheet(item: $exporting) { ExportView(camera: $0) }
        .sheet(isPresented: $showImport) {
            ImportScanView { n in
                importResult = n
                if n > 0 { Task { await store.resolveHosts() } }
            }
        }
        .task { await store.resolveHosts() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await store.resolveHosts() } }
        }
        .fullScreenCover(item: $fullscreen) { FullscreenView(camera: $0) }
        .alert("Импорт камеры", isPresented: Binding(get: { importResult != nil }, set: { if !$0 { importResult = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text((importResult ?? 0) > 0 ? "Добавлено камер: \(importResult ?? 0). Адрес в сети подставится автоматически." : "Не удалось распознать QR.")
        }
    }
}

struct FullscreenView: View {
    let camera: Camera
    @Environment(\.dismiss) private var dismiss
    @State private var muted = true

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            PlayerView(camera: camera, main: true, muted: muted)
            HStack(spacing: 18) {
                Button { muted.toggle() } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
            }
            .font(.title2)
            .foregroundColor(.white)
            .padding()
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
