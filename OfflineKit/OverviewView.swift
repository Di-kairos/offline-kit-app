// «Огляд» (D-016): стартовый экран — четыре шага набора с состоянием и одна кнопка «Продовжити».
import SwiftUI
import KitCore

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Binding var selection: AppSection?
    @AppStorage("check.kiwix") private var kiwixOK = false
    @AppStorage("check.ai") private var aiOK = false
    @AppStorage("check.phone") private var phoneOK = false
    @AppStorage("lists.have") private var haveRaw = ""

    private struct Step: Identifiable {
        let section: AppSection, detail: Text, done: Bool
        var id: AppSection { section }
    }

    var body: some View {
        let steps = self.steps
        let next = steps.first { !$0.done }?.section
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 12) {
                    ArkEmblem(size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your Offline Kit").font(Theme.serif(28)).foregroundStyle(Theme.ink)
                        Text("AI, knowledge and culture that stay with you when the internet is gone.")
                            .font(.callout).foregroundStyle(Theme.inkSecondary)
                    }
                }
                Text("\(steps.filter(\.done).count) of \(steps.count) steps done")
                    .font(.callout.weight(.medium)).monospacedDigit().foregroundStyle(Theme.ink)
                VStack(spacing: 0) {
                    ForEach(Array(steps.enumerated()), id: \.element.id) { n, step in
                        if n > 0 { Divider().overlay(Theme.hairline).padding(.leading, 56) }
                        stepRow(step, number: n + 1)
                    }
                }
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline))
                Button { selection = next ?? .ark } label: {   // свой вид: системный кладёт белое на светлое золото (~2:1)
                    Text(next == nil ? "Open Digital Ark" : "Continue").font(.body.weight(.semibold))
                        .foregroundStyle(Theme.onGold)
                        .padding(.horizontal, 20).padding(.vertical, 9)
                        .background(Theme.goldText, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                Button { selection = .ark } label: {
                    HStack(spacing: 12) {
                        Image(systemName: AppSection.ark.symbol).font(.title3).foregroundStyle(Theme.goldText).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Digital Ark").font(.headline).foregroundStyle(Theme.ink)
                            Text("Music, films and books worth keeping · you have \(haveCount)")
                                .font(.callout).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Theme.inkSecondary)
                    }
                    .padding(14)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline))
                    .contentShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
            .padding(28)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Overview")
    }

    private func stepRow(_ step: Step, number: Int) -> some View {
        Button { selection = step.section } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(step.done ? Theme.goldText : Theme.selection).frame(width: 28, height: 28)
                    if step.done {
                        Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Theme.onGold)
                    } else {
                        Text(verbatim: "\(number)").font(.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.section.title).font(.headline).foregroundStyle(Theme.ink)
                    step.detail.font(.callout).foregroundStyle(Theme.inkSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.inkSecondary)
            }
            .padding(.vertical, 12).padding(.horizontal, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(step.done ? Text("Done") : Text("Not done"))
    }

    private var haveCount: Int { haveRaw.split(separator: "\n").count }

    private var steps: [Step] {
        let hw = model.hardware
        let mac = Step(section: .myMac,
                       detail: Text("\(hw.chipName ?? "Mac") · \(hw.memoryBytes >> 30) GB memory"),
                       done: model.scanned != nil || model.planForOther)
        let kit: Step
        switch model.plan {
        case .success(let plan)?:
            let inc = plan.archives.filter { $0.status == .included }
            kit = Step(section: .kit, detail: Text("\(inc.count) archives · \(formatBytes(inc.reduce(0) { $0 + $1.sizeBytes }))"),
                       done: true)
        case .failure?: kit = Step(section: .kit, detail: Text("Not enough space"), done: false)
        case nil: kit = Step(section: .kit, detail: Text("Loading the catalog…"), done: false)
        }
        let items = model.downloads.items
        let finished = items.filter { $0.finished != nil }.count
        let downloads = Step(section: .downloads,
                             detail: items.isEmpty ? Text("Nothing downloaded yet")
                                                   : Text("\(finished) of \(items.count) archives downloaded"),
                             done: !items.isEmpty && finished == items.count)
        let ready = kiwixOK && phoneOK && (aiOK || !model.planHasModel)
        let check = Step(section: .check, detail: ready ? Text("The kit is ready") : Text("Turn off Wi‑Fi and check the kit"),
                         done: ready)
        return [mac, kit, downloads, check]
    }
}
