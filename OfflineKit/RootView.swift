// Одно окно, слева разделы, справа содержимое (SPEC §3). Меню — D-016: «Огляд», группа «Офлайн-набір», группа «Ковчег» («Цифровий ковчег», «Ключі»), группа «Про застосунок».
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case overview, myMac, kit, downloads, check, ark, keys, manifesto, checkYourself
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .overview: "Overview"
        case .myMac: "This Mac"
        case .kit: "My Kit"
        case .downloads: "Downloads"
        case .check: "Offline Check"
        case .ark: "Your Collection"
        case .keys: "Keys"
        case .manifesto: "Manifesto"
        case .checkYourself: "Check It Yourself"
        }
    }

    /// Пояснение: подзаголовок экрана и подсказка у пункта меню — в самом меню только 1–2 слова (Apple HIG).
    var subtitle: LocalizedStringKey {
        switch self {
        case .overview: "Your Digital Ark, step by step"
        case .myMac: "Chip, memory and the space for the kit"
        case .kit: "AI model and knowledge archives for your disk"
        case .downloads: "Kiwix knowledge archives from your kit"
        case .check: "Make sure everything works without the internet"
        case .ark: "Culture worth keeping, and your own chapters"
        case .keys: "Where the things you can't lose are kept"
        case .manifesto: "Why the kit stays on your disk"
        case .checkYourself: "How to check our promises without trusting us"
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
        case .keys: "key"
        case .manifesto: "text.quote"
        case .checkYourself: "checkmark.shield"
        }
    }
}

struct RootView: View {
    /// Стартовый экран: `-section ark` в аргументах запуска (скриншоты стора, проверки), иначе «Огляд».
    @State private var selection: AppSection? = AppSection(rawValue: UserDefaults.standard.string(forKey: "section") ?? "") ?? .overview

    var body: some View {
        NavigationSplitView {
            // Сайдбар Rubis: свой столбец вместо List — системное выделение красит акцентом под белый текст (D-016).
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    row(.overview).padding(.bottom, 16)
                    SectionLabel("Knowledge").padding(.horizontal, 12).padding(.vertical, 4)
                    ForEach([AppSection.myMac, .kit, .downloads, .check]) { row($0) }
                    SectionLabel("Ark").padding(.horizontal, 12).padding(.vertical, 4).padding(.top, 16)
                    row(.ark)
                    row(.keys)
                    SectionLabel("About the App").padding(.horizontal, 12).padding(.vertical, 4).padding(.top, 16)
                    row(.manifesto)
                    row(.checkYourself)
                }
                .padding(.top, 8)
            }
            .background(Theme.bgRaised)
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } detail: {
            let s = selection ?? .overview
            Group {
                switch s {
                case .overview: OverviewView(selection: $selection)
                case .myMac: MyMacView()
                case .kit: PlanView(selection: $selection)
                case .downloads: DownloadsView(selection: $selection)
                case .check: CheckView()
                case .ark: ListsView()
                case .keys: KeysView()
                case .manifesto: ManifestView()
                case .checkYourself: CheckYourselfView()
                }
            }
            // ASSUMPTION: подзаголовок не дублируем в тулбаре; заголовок оставлен — .toolbar(removing: .title) только с macOS 15
            .scrollContentBackground(.hidden)   // формы на фоне экосистемы, а не на сером
            .background(Theme.bgBase)
        }
        .tint(Theme.accent)
    }

    /// Пункт как в Rubis: золотая нить 2 pt слева, дымка, 28 pt. Клавиатура: ⌘1…⌘8.
    private func row(_ s: AppSection) -> some View {
        let on = (selection ?? .overview) == s
        let n = AppSection.allCases.firstIndex(of: s)! + 1
        return Button { selection = s } label: {
            HStack(spacing: 8) {
                Rectangle().fill(on ? Theme.accent : .clear).frame(width: 2)
                Image(systemName: s.symbol).font(.system(size: 12))
                    .foregroundStyle(on ? Theme.accent : Theme.textTertiary).frame(width: 16)
                    .accessibilityHidden(true)
                Text(s.title).font(Theme.Font.body).foregroundStyle(on ? Theme.textPrimary : Theme.textSecondary)
                Spacer()
            }
            .padding(.trailing, 12)
            .frame(height: 28)
            .background(on ? Theme.bgSelected : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(n)")), modifiers: .command)
        .help(s.subtitle)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}
