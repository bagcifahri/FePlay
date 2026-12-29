import SwiftUI

/// Ayarlar'daki Voice Dream'den aktarma bölümü.
struct VoiceDreamSection: View {
    let importer: VoiceDreamImporter

    @State private var isConfirming = false
    @State private var isPicking = false

    var body: some View {
        Section {
            Button("Voice Dream'den Kitap Aktar") { isConfirming = true }
                .disabled(importer.status != nil)
                .alert("Voice Dream'deki kitaplar aktarılsın mı?", isPresented: $isConfirming) {
                    Button("Klasörü Seç") { isPicking = true }
                    Button("Vazgeç", role: .cancel) {}
                } message: {
                    Text("Açılan pencerede iCloud Drive'a, oradan Voice Dream klasörüne gir. İçindeki Library klasörünü açıp Aç düğmesine bas. Voice Dream'deki hiçbir şey değişmez.")
                }
                .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder]) { result in
                    switch result {
                    case let .success(url): importer.start(url)
                    case let .failure(error): importer.message = .init(title: "Klasör açılamadı", detail: error.localizedDescription)
                    }
                }
            if let status = importer.status {
                ProgressView(status).frame(maxWidth: .infinity, alignment: .leading)
                Button("Aktarmayı Durdur") { importer.cancel() }
            }
        } header: {
            Text("Voice Dream").foregroundStyle(Color.primary)
        } footer: {
            Text("Kitaplar adları, kaldığın yerler ve yer işaretleriyle Kaydedilenler'e eklenir. iCloud'daki kitaplar önce telefona iner; bitene kadar FePlay açık kalsın.")
                .foregroundStyle(Color.primary)
        }
    }
}
