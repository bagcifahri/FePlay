import SwiftUI
import UniformTypeIdentifiers

/// Ayarlar'daki yedekleme bölümü.
struct BackupSection: View {
    let manager: BackupManager
    /// Kilitli klasör ya da liste varsa kimlik sorar.
    let authorize: () async -> Bool

    @State private var prepared: URL?
    @State private var isExporting = false
    @State private var isConfirmingRestore = false
    @State private var isPicking = false
    /// Dosyalı yedek klasör, kayıtların yedeği tek bir dosyadır.
    @State private var pickedType = UTType.folder
    @State private var message: Message?

    private struct Message {
        let title: String
        let detail: String
    }

    var body: some View {
        Section {
            Button("Dosyalarla Birlikte Yedekle") { create(includingFiles: true) }
                .disabled(manager.status != nil)
                .fileMover(isPresented: $isExporting, file: prepared) { result in
                    finishExport(result)
                } onCancellation: {
                    Backup.removeLeftovers()
                }
            Button("Yalnızca Kayıtları Yedekle") { create(includingFiles: false) }
                .disabled(manager.status != nil)
                .alert(message?.title ?? "", isPresented: isShowingMessage) {
                    Button("Tamam") {}
                } message: {
                    Text(message?.detail ?? "")
                }
            Button("Yedekten Geri Yükle") { isConfirmingRestore = true }
                .disabled(manager.status != nil)
                .alert("Yedekten geri yüklensin mi?", isPresented: $isConfirmingRestore) {
                    Button("Dosyalı Yedek Klasörünü Seç") { pick(.folder) }
                    Button("Kayıtların Yedeğini Seç") { pick(.json) }
                    Button("Vazgeç", role: .cancel) {}
                } message: {
                    Text("Eksik dosyalar, klasörler, çalma listeleri ve yer işaretleri eklenir; hiçbir şey silinmez. Ayarların ve dosyalara özel ayarların yedektekiyle değişir.")
                }
                .fileImporter(isPresented: $isPicking, allowedContentTypes: [pickedType]) { result in
                    restore(result)
                }
            if let status = manager.status {
                ProgressView(status).frame(maxWidth: .infinity, alignment: .leading)
            }
        } header: {
            Text("Yedekleme").foregroundStyle(Color.primary)
        } footer: {
            Text("Kaydedilenler, klasörler, çalma listeleri, yer işaretleri, kaldığın yerler, ayarlar ve dosyalara özel ayarlar yedeklenir. Gelenler ve Son Açılanlar yedeğe girmez. Kayıtların yedeği küçüktür, ama içinde ses ve video dosyaları yoktur. Yedeğin kendisi kilitli değildir; kilitli klasörlerindeki dosyalar da ona açık olarak girer.")
                .foregroundStyle(Color.primary)
        }
    }

    private var isShowingMessage: Binding<Bool> {
        Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    }

    private func pick(_ type: UTType) {
        pickedType = type
        isPicking = true
    }

    private func create(includingFiles: Bool) {
        Task {
            guard await authorize() else { return }
            do {
                prepared = try await manager.create(includingFiles: includingFiles)
                isExporting = true
            } catch {
                message = Message(title: "Yedek alınamadı", detail: error.localizedDescription)
            }
        }
    }

    private func finishExport(_ result: Result<URL, Error>) {
        Backup.removeLeftovers()
        switch result {
        case let .success(url):
            show(Message(title: "Yedek alındı", detail: "\(url.lastPathComponent) seçtiğin yere kaydedildi."))
        case let .failure(error):
            show(Message(title: "Yedek alınamadı", detail: error.localizedDescription))
        }
    }

    private func restore(_ result: Result<URL, Error>) {
        Task {
            do {
                let report = try await manager.restore(from: result.get())
                show(Message(title: "Geri yüklendi", detail: Self.detail(report)))
            } catch {
                show(Message(title: "Geri yüklenemedi", detail: error.localizedDescription))
            }
        }
    }

    /// Dosya seçici kapanırken açılan uyarıyı iOS göstermeyebiliyor.
    private func show(_ message: Message) {
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            self.message = message
        }
    }

    static func detail(_ report: BackupManager.Report) -> String {
        var parts = [report.added == 0 ? "Eklenecek yeni dosya yoktu." : "\(report.added) dosya eklendi."]
        if report.missing > 0 { parts.append("\(report.missing) dosya yedekte bulunamadı ya da kopyalanamadı.") }
        parts.append("Yer işaretleri ve ayarlar güncellendi.")
        return parts.joined(separator: " ")
    }
}
