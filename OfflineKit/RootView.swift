// Одно окно, слева разделы, справа содержимое (SPEC §3). «Списки» — в 1.1 (D-005).
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case myMac, plan, downloads, check
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .myMac: "My Mac"
        case .plan: "Plan"
        case .downloads: "Downloads"
        case .check: "Check"
        }
    }

    var symbol: String {
        switch self {
        case .myMac: "desktopcomputer"
        case .plan: "list.bullet.rectangle"
        case .downloads: "arrow.down.circle"
        case .check: "checkmark.seal"
        }
    }
}

struct RootView: View {
    @State private var selection: AppSection? = .myMac

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $selection) { s in
                Label(s.title, systemImage: s.symbol)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            switch selection ?? .myMac {
            case .myMac: MyMacView()
            case .plan: PlanView()
            case .downloads: DownloadsView()
            case let s: ContentUnavailableView(s.title, systemImage: s.symbol)
            }
        }
    }
}
