// «Перевір сам»: контракт честности v1 экосистемы (ark-hub D-008) — четыре пункта, тексты утверждены Di-kairos 2026-12-15.
import AppKit
import SwiftUI
import KitCore

/// Соединение, которое приложение открывает само (контракт честности, пункт 2).
struct AppConnection {
    let title: LocalizedStringKey
    let hosts: [String]
    /// Добавка к списку хостов (динамические адреса).
    var more: LocalizedStringKey?
    let when: LocalizedStringKey
}

struct CheckYourselfView: View {
    @Environment(AppModel.self) private var model

    /// Экран строится из этого списка; тест сверяет его с `NetworkPolicy`: новое соединение без строки — дефект.
    static let connections: [AppConnection] = [
        AppConnection(title: "Catalog of models and archives", hosts: [NetworkPolicy.catalogURL.host!],
                      when: "On its own, at launch."),
        AppConnection(title: "Kiwix catalog", hosts: [NetworkPolicy.opdsEntriesURL.host!],
                      when: "When you add an archive; the archive's name is sent."),
        AppConnection(title: "Downloads", hosts: NetworkPolicy.meta4Hosts.sorted(), more: "and mirrors from the Kiwix list (HTTPS only)",
                      when: "Only after you click Download Archives or Download Again…. Unfinished downloads continue on their own at launch, when the network returns and when the disk is connected again. The server actually sending the file is shown in Downloads."),
    ]
    /// Ссылки, которые открываются в браузере по нажатию. github.com — инструкции Paranoid Tools в «Ключах».
    static let linkHosts = NetworkPolicy.userLinkHosts.union(["github.com"]).union(MusicSearch.hosts).sorted()

    // ASSUMPTION: в MAS-копии имя бандла = PRODUCT_NAME (Digital Ark). OID 1.2.840.113635.100.6.1.9 — сертификат
    // Mac App Store Application (Apple TN3127, сверено Antigravity 2026-12-15). Сверить путь на первой магазинной сборке.
    static let verifyCommand = """
        A="/Applications/Digital Ark.app"; codesign --verify --strict -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9] exists and identifier "com.dikairos.digitalark"' "$A" && echo "signature: Mac App Store, com.dikairos.digitalark" && plutil -extract CFBundleShortVersionString raw "$A/Contents/Info.plist" && plutil -extract CFBundleVersion raw "$A/Contents/Info.plist"
        """

    var body: some View {
        let archives = model.downloads.items.filter { $0.finished != nil }
        Page(title: "Check It Yourself", subtitle: "Don't take our word for it. Here's how to check every promise we make.") {
            PageSection("1 · Are the archives genuine") {
                Note("We compare every archive with the SHA-256 checksum published by Kiwix. If they match, your file is the same as the one on the Kiwix server, down to the last byte.")
                if let problem = model.downloads.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").font(Theme.Font.body).foregroundStyle(Theme.textPrimary)
                }
                if archives.isEmpty {
                    Note("No archives yet. After a download, the check will appear here.")
                } else {
                    ForEach(archives) { ArchiveCheckRow(item: $0) }
                }
                Note("What this doesn't prove: if the Kiwix server itself were replaced, the checksum would be replaced along with the archive.")
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        Note("How to check without the app: in Terminal, run")
                        command("shasum -a 256 <file>")
                        Note("and compare the result with the .sha256 file next to the archive on download.kiwix.org.")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: { Text("How to check an archive yourself (for experts)").font(Theme.Font.body) }
            }
            PageSection("2 · Where the app goes online") {
                Note("Only in three cases. In none of them is anything about your Mac, your collection or your keys sent. Each server sees your IP address, as any website does.")
                ForEach(Array(Self.connections.enumerated()), id: \.offset) { connection($0.element) }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Links open in your browser only when you click them:").font(Theme.Font.body).foregroundStyle(Theme.textPrimary)
                    Text(verbatim: Self.linkHosts.joined(separator: ", ")).font(Theme.Font.numeric).foregroundStyle(Theme.textSecondary)
                        .textSelection(.enabled)
                }
                .padding(.top, 6)
                Note("“Find in Apple Music” and “Find in Spotify” in the music lists open a search page in your browser, only when you click. The title and artist of the item you clicked go in the link to music.apple.com or open.spotify.com — for an item you added yourself, that is its name, which can be a file name. This is the only time anything from your collection leaves the Mac. The app sends nothing itself and doesn't mark the item as yours.")
                Note("The app keeps no log of connections. These connections have no switch in the app: to stay offline, disconnect the Mac from the network (Wi‑Fi and cable). Everything already on your disk opens as usual.")
            }
            PageSection("3 · What we don't promise") {
                VStack(alignment: .leading, spacing: 8) {
                    bullet("We don't check what the archives say. Their authors are responsible for the content.")
                    bullet("The AI model makes mistakes and makes things up. Check anything important.")
                    bullet("We don't make backups. If the disk breaks, download the archives again and restore the collection from your export file, if you saved one.")
                    bullet("The Keys map lives only on this Mac and doesn't sync. Anyone who knows this Mac's login password can see it.")
                    bullet("We don't promise that an archive you need will still be on the Kiwix servers tomorrow.")
                    bullet("The collection is a list of what's worth having. The app doesn't download music, films or books.")
                }
            }
            PageSection("4 · Who signed the app") {
                Note("The app is distributed through the Mac App Store. Apple re-signs it before publishing, so the checksum of our build won't match your copy. You can check Apple's signature, the app's identifier and the version. The code is open (MIT) and you can build it yourself, but we don't promise an exact match with the App Store version.")
                Note("The App Store version isn't out yet.")
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        command(Self.verifyCommand)
                        Note("If the app isn't in Applications, change the path after A=. If the copy is genuine, Terminal prints the signature line, the version and the build number. “No such file” means the app wasn't found, so nothing was checked; that is not a good result, but it doesn't mean the app is fake; any other error means the check failed.")
                        CopyButton(title: "Copy Check Command", value: Self.verifyCommand)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: { Text("How to check the app's signature (for experts)").font(Theme.Font.body) }
            }
        }
        .navigationTitle("Check It Yourself")
    }

    /// Понятное пояснение — основным цветом, хосты — приглушённо (для того, кто их сверяет).
    private func connection(_ c: AppConnection) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(c.title).font(Theme.Font.headline).foregroundStyle(Theme.textPrimary)
            Text(c.when).font(Theme.Font.body).foregroundStyle(Theme.textPrimary).fixedSize(horizontal: false, vertical: true)
            (Text(verbatim: c.hosts.joined(separator: ", ")) + (c.more.map { Text(verbatim: " ") + Text($0) } ?? Text(verbatim: "")))
                .font(Theme.Font.numeric).foregroundStyle(Theme.textSecondary).textSelection(.enabled)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func bullet(_ key: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "—").foregroundStyle(Theme.textMuted).accessibilityHidden(true)
            Text(key).font(Theme.Font.body).foregroundStyle(Theme.textPrimary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func command(_ s: String) -> some View {
        Text(verbatim: s).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.textPrimary)
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
}

/// Архив: итог последней проверки с датой, «Перевірити ще раз»; сумма и копирование — под раскрытием.
private struct ArchiveCheckRow: View {
    @Environment(AppModel.self) private var model
    let item: QueueItem

    var body: some View {
        let queue = model.downloads
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title.current).font(Theme.Font.headline).foregroundStyle(Theme.textPrimary)
                    Text(verbatim: item.release.fileName).font(Theme.Font.caption).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button("Check Again") { Task { await queue.recheck(item) } }
                    .disabled(queue.rechecking.contains(item.id) || queue.redownloading.contains(item.id))
            }
            status(queue.rechecking.contains(item.id))
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: item.release.sha256).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.textPrimary)
                        .textSelection(.enabled)
                        .accessibilityLabel(Text("Kiwix checksum (SHA-256)")).accessibilityValue(Text(verbatim: item.release.sha256))
                    CopyButton(title: "Copy Checksum", value: item.release.sha256)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: { Text("Kiwix checksum (SHA-256)").font(Theme.Font.caption).foregroundStyle(Theme.textSecondary) }
        }
        .padding(.vertical, 6)
    }

    /// Три состояния различаются формой иконки и весом, не цветом: ✓ в круге, ? в квадрате, залитый треугольник.
    @ViewBuilder private func status(_ checking: Bool) -> some View {
        let day = Date.FormatStyle.dateTime.day().month(.wide).year()
        if checking {
            HStack(spacing: 6) { ProgressView().controlSize(.small); Note("Checking…") }
        } else {
            switch item.checked?.outcome {
            case nil:
                Label("Checked when downloaded", systemImage: "checkmark.circle").font(Theme.Font.body).foregroundStyle(Theme.textPrimary)
            case .matched?:
                Label { Text("Checked \(item.checked!.date, format: day)") } icon: { Image(systemName: "checkmark.circle") }
                    .font(Theme.Font.body).foregroundStyle(Theme.textPrimary)
            case .unavailable(let reason)?:
                Label { Text("Couldn't check (\(item.checked!.date, format: day)): \(reason.text)") } icon: { Image(systemName: "questionmark.square") }
                    .font(Theme.Font.body).foregroundStyle(Theme.textPrimary)
                if item.failedCheck {
                    mismatchWarning(Text("The checksums didn't match in the last completed check: the file may be damaged or may have been replaced. Don't open it."))
                    DamagedFileActions(item: item)
                }
            case .mismatch?:
                mismatchWarning(Text("Didn't match (\(item.checked!.date, format: day)): the file is damaged or was replaced. Don't open it."))
                DamagedFileActions(item: item)
            }
        }
    }

    private func mismatchWarning(_ text: Text) -> some View {
        Label { text } icon: { Image(systemName: "exclamationmark.triangle.fill") }
            .font(Theme.Font.body.weight(.semibold)).foregroundStyle(Theme.textPrimary)
            .padding(8).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.strokeStrong, lineWidth: 1.5))
    }
}

/// Кнопка копирования: на пару секунд подтверждает «Скопійовано».
private struct CopyButton: View {
    let title: LocalizedStringKey
    let value: String
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            copied = true
            Task { try? await Task.sleep(for: .seconds(2)); copied = false }
        } label: { copied ? Text("Copied") : Text(title) }
    }
}
