// Одно окно, слева разделы, справа содержимое (SPEC §3). «Списки» возвращены в 1.0 (D-006).
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case myMac, plan, downloads, lists, check
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .myMac: "My Mac"
        case .plan: "Plan"
        case .downloads: "Downloads"
        case .lists: "Lists"
        case .check: "Check"
        }
    }

    var symbol: String {
        switch self {
        case .myMac: "desktopcomputer"
        case .plan: "list.bullet.rectangle"
        case .downloads: "arrow.down.circle"
        case .lists: "music.note.list"
        case .check: "checkmark.seal"
        }
    }
}

struct RootView: View {
    /// Стартовый экран: `-section lists` в аргументах запуска (скриншоты стора, проверки), иначе «Мой Mac».
    @State private var selection: AppSection? = AppSection(rawValue: UserDefaults.standard.string(forKey: "section") ?? "") ?? .myMac

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $selection) { s in
                Label { Text(s.title) } icon: { Image(systemName: s.symbol).foregroundStyle(Theme.inkSecondary) }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            Group {
                switch selection ?? .myMac {
            case .myMac: MyMacView()
            case .plan: PlanView()
            case .downloads: DownloadsView()
            case .lists: ListsView()
            case .check: CheckView()
                }
            }
            .scrollContentBackground(.hidden)   // D-014: формы на тёплой бумаге, а не на сером
            .background(Theme.paper)
        }
        .tint(Theme.goldText)
    }
}
