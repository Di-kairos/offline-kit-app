// «Маніфест»: зачем приложение — локальность и приватность (текст согласован с Codex и Antigravity, обещание — SPEC §7).
import SwiftUI

struct ManifestView: View {
    var body: some View {
        Page(title: "Manifesto", subtitle: "We're not against the digital world. We're against someone else deciding what of it we get to keep.") {
            VStack(alignment: .leading, spacing: 16) {
                paragraph("An online encyclopedia, a reference book, an AI's answer live on someone else's server. Lose the connection, or lose the service, and the answer is gone.")
                paragraph("This app helps you keep the essentials on your own disk: Wikipedia and reference archives, an AI model matched to your Mac, a list of works worth keeping. The files work offline and depend on no service.")
                Text("On your disk, not in someone else's cloud.").font(Theme.Font.title).foregroundStyle(Theme.textPrimary)
                paragraph("Privacy here isn't a setting. It's how the app is made. It never sends your Mac's hardware details. No accounts, no analytics, no telemetry. It goes online only to check the catalogs and download the archives you choose; links open only when you click them.")
                paragraph("Free and open source.")
                Text("The connection drops. The article you saved still opens.")
                    .font(Theme.Font.displayItalic).foregroundStyle(Theme.accent).padding(.top, 8)
            }
        }
        .navigationTitle("Manifesto")
    }

    private func paragraph(_ key: LocalizedStringKey) -> some View {
        Text(key).font(Theme.Font.body).foregroundStyle(Theme.textPrimary).lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
    }
}
