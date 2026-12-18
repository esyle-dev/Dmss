import SwiftUI

struct AddCameraView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: CameraStore
    @State private var cam: Camera
    @State private var showScanner = false
    @State private var scanning = false
    @State private var info = ""

    private let initial: Camera?

    init(initial: Camera?) { self.initial = initial; _cam = State(initialValue: initial ?? Camera()) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Серийный номер") {
                    TextField("SN", text: $cam.serial)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Button { showScanner = true } label: {
                        Label("Сканировать QR с камеры", systemImage: "qrcode.viewfinder")
                    }
                }

                Section("Подключение") {
                    TextField("Название", text: $cam.name)
                    TextField("IP или адрес камеры", text: $cam.host)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Порт RTSP", value: $cam.rtspPort, format: .number.grouping(.never))
                        .keyboardType(.numberPad)
                    TextField("Логин", text: $cam.username)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Пароль", text: $cam.password)
                    Stepper("Канал: \(cam.channel)", value: $cam.channel, in: 1...64)
                    Button {
                        findInLan()
                    } label: {
                        if scanning { ProgressView() }
                        else { Label("Найти в сети по серийному номеру", systemImage: "wifi") }
                    }
                    .disabled(scanning || cam.serial.isEmpty || cam.password.isEmpty)
                    if !info.isEmpty { Text(info).font(.footnote).foregroundColor(.secondary) }
                }

                Section {
                    TextField("Сервер go2rtc (host:8554)", text: $cam.relayHost)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Имя потока (например door)", text: $cam.relayName)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: {
                    Text("Удалённый доступ (через свой сервер)")
                } footer: {
                    Text("Если заполнено, приложение берёт rtsp://сервер/имя (основной) и /имя_sub (сетка) вместо прямого подключения к камере.")
                }
            }
            .navigationTitle(cam.name.isEmpty ? "Новая камера" : cam.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { save() }
                        .disabled(cam.host.isEmpty && (cam.relayHost.isEmpty || cam.relayName.isEmpty))
                }
            }
            .sheet(isPresented: $showScanner) {
                QRScannerView { raw in
                    showScanner = false
                    if var imported = Camera.fromExport(raw) {
                        imported.id = cam.id
                        cam = imported
                        info = "Данные камеры импортированы из QR."
                        return
                    }
                    if let list = DMSSImport.cameras(from: raw), var first = list.first {
                        first.id = cam.id
                        cam = first
                        info = list.count > 1
                            ? "QR из DMSS: каналов \(list.count). Чтобы добавить все сразу, используйте «+» → «Импорт по QR»."
                            : "Данные из QR DMSS импортированы."
                        return
                    }
                    let sn = QRParser.serial(from: raw) ?? raw
                    cam.serial = sn
                    if cam.name.isEmpty { cam.name = "Камера \(sn.suffix(4))" }
                    info = "Серийный номер получен. Укажите пароль и нажмите «Найти в сети»."
                }
                .ignoresSafeArea()
            }
        }
    }

    private func save() {
        let oldHost = initial?.host ?? ""
        store.upsert(cam)
        // Регистратор: адрес, заданный у одного канала, применяется ко всем каналам с тем же серийником
        if !cam.serial.isEmpty, !cam.host.isEmpty, cam.host != oldHost {
            store.applyHost(cam.host, port: cam.rtspPort, toSerial: cam.serial)
        }
        dismiss()
    }

    private func findInLan() {
        scanning = true
        info = "Сканирую сеть…"
        let sn = cam.serial, u = cam.username, p = cam.password
        let port = UInt16(clamping: cam.rtspPort)
        Task {
            let r = await LanScanner.find(serial: sn, user: u, pass: p, port: port)
            await MainActor.run {
                scanning = false
                if let h = r.host {
                    cam.host = h
                    info = "Найдено: \(h)"
                } else if r.openCount == 0 {
                    info = "В этой сети камер не найдено. Вы подключены к домашнему Wi-Fi? Для удалённого доступа заполните блок «go2rtc»."
                } else {
                    info = "Найдено устройств: \(r.openCount), но серийник не совпал (проверьте логин и пароль)."
                }
            }
        }
    }
}
