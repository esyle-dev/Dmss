import SwiftUI

struct ImportScanView: View {
    @EnvironmentObject private var store: CameraStore
    @Environment(\.dismiss) private var dismiss
    var onResult: (Int) -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            QRScannerView { raw in
                if let cam = Camera.fromExport(raw) {
                    store.add([cam])
                    onResult(1)
                } else if let list = DMSSImport.cameras(from: raw) {
                    store.add(list)
                    onResult(list.count)
                } else {
                    onResult(0)
                }
                dismiss()
            }
            .ignoresSafeArea()
            Text("Наведите на QR из MyCams или из DMSS («Экспорт устройства»)")
                .font(.footnote)
                .padding(8)
                .background(.black.opacity(0.6))
                .foregroundColor(.white)
                .clipShape(Capsule())
                .padding(.bottom, 30)
        }
    }
}
