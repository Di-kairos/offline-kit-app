// Одно окно, слева разделы, справа содержимое (SPEC §3). Меню — D-016: «Огляд», группа «Офлайн-набір», группа «Ковчег».
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case overview, myMac, kit, downloads, check, ark
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .overview: "Overview"
        case .myMac: "This Mac"
        case .kit: "My Kit"
        case .downloads: "Downloads"
        case .check: "Offline Check"
        case .ark: "Digital Ark"
        }
    }

    /// Пояснение: подзаголовок экрана и подсказка у пункта меню — в самом меню только 1–2 слова (Apple HIG).
    var subtitle: LocalizedStringKey {
        switch self {
        case .overview: "Your offline kit, step by step"
        case .myMac: "Chip, memory and the space for the kit"
        case .kit: "AI model and knowledge archives for your disk"
        case .downloads: "Archives being downloaded and checked"
        case .check: "Make sure everything works without the internet"
        case .ark: "Culture worth keeping, and your own chapters"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .myMac: "desktopcomputer"
        case .kit: "shippingbox"
        case .downloads: "arrow.down.circle"
        case .check: "wifi.slash"
        case .ark: "books.vertical"
        }
    }
}

struct RootView: View {
    /// Стартовый экран: `-section ark` в аргументах запуска (скриншоты стора, проверки), иначе «Огляд».
    @State private var selection: AppSection? = AppSection(rawValue: UserDefaults.standard.string(forKey: "section") ?? "") ?? .overview

    var body: some View {
        NavigationSplitView {
            List {
                row(.overview)
                Section("Offline Kit") { ForEach([AppSection.myMac, .kit, .downloads, .check]) { row($0) } }
                Section("Ark") { row(.ark) }
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 220)
        } detail: {
            let s = selection ?? .overview
            Group {
                switch s {
                case .overview: OverviewView(selection: $selection)
                case .myMac: MyMacView()
                case .kit: PlanView()
                case .downloads: DownloadsView()
                case .check: CheckView()
                case .ark: ListsView()
                }
            }
            .navigationSubtitle(s.subtitle)
            .scrollContentBackground(.hidden)   // D-014: формы на тёплой бумаге, а не на сером
            .background(Theme.paper)
        }
        .tint(Theme.goldText)
    }

    /// Свой пункт вместо выделения List: системное красит акцентом под белый текст — на золоте контраст ~2:1 (D-016).
    /// Клавиатура: ⌘1…⌘6.
    private func row(_ s: AppSection) -> some View {
        let on = (selection ?? .overview) == s
        let n = AppSection.allCases.firstIndex(of: s)! + 1
        return Button { selection = s } label: {
            Label { Text(s.title).fontWeight(on ? .semibold : .regular).foregroundStyle(Theme.ink) } icon: {
                Image(systemName: s.symbol).foregroundStyle(on ? Theme.goldText : Theme.inkSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 5).padding(.horizontal, 8)
            .background(on ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 7))
            .overlay(alignment: .leading) {
                if on { Capsule().fill(Theme.goldText).frame(width: 3).padding(.vertical, 6) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(n)")), modifiers: .command)
        .help(s.subtitle)
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .listRowInsets(EdgeInsets(top: 1, leading: 4, bottom: 1, trailing: 4))
    }
}
