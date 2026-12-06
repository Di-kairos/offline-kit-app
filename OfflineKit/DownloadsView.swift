// «Загрузки»: очередь, один файл за раз; пауза, продолжение, проверка, «Открыть в Kiwix» (SPEC §3).
import AppKit
import SwiftUI
import KitCore

struct DownloadsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let queue = model.downloads
        Form {
            if let problem = queue.problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle")
                }
            }
            if queue.items.isEmpty {
                Section {
                    Text("Nothing is downloading yet.").foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(queue.items) { DownloadRow(item: $0) }
                } footer: {
                    Text("One file at a time. Your Mac won't go to sleep on its own while downloading; with the lid closed, the download pauses and continues after wake.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                DownloadKitButton()
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Downloads")
    }
}

/// Кнопка «Скачать»: весь набор из плана.
struct DownloadKitButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let entries = model.archivesToDownload
        let pending = entries.filter { e in !model.downloads.items.contains { $0.entryID == e.id } }
        HStack {
            Button("Download the Kit") {
                Task { await model.downloads.add(pending, limit: model.downloadLimit(for: pending)) }
            }
            .disabled(pending.isEmpty || model.downloads.isAdding || model.isManual || model.chosenVolume == nil)
            if model.downloads.isAdding { ProgressView().controlSize(.small) }
            Spacer()
            if !pending.isEmpty {
                Text(formatBytes(pending.reduce(0) { $0 + $1.snapshotSizeBytes }))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
        }
        // Кнопка не должна быть серой без объяснения.
        if model.isManual {
            Text("Downloads are for this Mac. Turn off “Planning for another computer” on My Mac.")
                .foregroundStyle(.secondary)
        } else if let v = model.chosenVolume {
            HStack {
                Text("Disk: \(v.name) · \(formatBytes(v.availableBytes)) free · \(formatBytes(model.budget)) set aside")
                    .foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                ChooseDiskButton()
            }
        } else {
            HStack {
                Text("Choose a disk or folder for the kit first.").foregroundStyle(.secondary)
                Spacer()
                ChooseDiskButton()
            }
        }
        if model.isManual || model.chosenVolume == nil {
            EmptyView()   // причина уже написана выше
        } else if case .failure? = model.plan {
            Text("Not enough space is set aside for the kit. Increase it on My Mac.").foregroundStyle(.secondary)
        } else if !entries.isEmpty && pending.isEmpty {
            Text("Everything in the plan is already in the queue.").foregroundStyle(.secondary)
        }
    }
}

private struct DownloadRow: View {
    @Environment(AppModel.self) private var model
    let item: QueueItem

    var body: some View {
        let phase = model.downloads.phases[item.id]
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.title.current)
                Spacer()
                Text(formatBytes(item.release.sizeBytes)).monospacedDigit().foregroundStyle(.secondary)
                controls(phase)
            }
            status(phase)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func status(_ phase: DownloadPhase?) -> some View {
        switch phase {
        case .downloading(let written, let total, let speed):
            ProgressView(value: Double(written), total: Double(max(total, 1)))
            Text("\(formatBytes(written)) of \(formatBytes(total)) · \(formatBytes(Int64(speed)))/s · \(eta(total - written, speed))")
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
        case .verifying(let read, let total):
            ProgressView(value: Double(read), total: Double(max(total, 1)))
            Text("Checking the file…").font(.callout).foregroundStyle(.secondary)
        case .paused(let reason):
            Text(pauseText(reason)).font(.callout).foregroundStyle(.secondary)
        case .failed(let error):
            Label(failureText(error), systemImage: "exclamationmark.triangle").font(.callout)
        case .queued:
            Text("Waiting").font(.callout).foregroundStyle(.secondary)
        case .done, nil:
            if item.finished != nil {
                Label("Downloaded and checked", systemImage: "checkmark.circle").font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Waiting").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func controls(_ phase: DownloadPhase?) -> some View {
        let queue = model.downloads
        if let url = item.finished {
            Button("Open in Kiwix") { NSWorkspace.shared.open(url) }
        } else {
            switch phase {
            case .downloading, .queued, .verifying:
                Button { queue.pause(item) } label: { Image(systemName: "pause.circle") }
                    .buttonStyle(.borderless).accessibilityLabel("Pause").help("Pause")
            case .paused, .failed(.folderAccessLost), .failed(.allMirrorsFailed), .failed(.foreignFileExists),
                 .failed(.cannotPublishSafely), nil:
                Button { queue.resume(item) } label: { Image(systemName: "play.circle") }
                    .buttonStyle(.borderless).accessibilityLabel("Resume").help("Resume")
            default:
                EmptyView()
            }
        }
        Button { queue.remove(item) } label: { Image(systemName: "xmark.circle") }
            .buttonStyle(.borderless).accessibilityLabel("Remove from the queue").help("Remove from the queue")
    }

    private func eta(_ left: Bytes, _ speed: Double) -> String {
        guard speed > 0 else { return String(localized: "estimating…") }
        let f = DateComponentsFormatter()
        f.allowedUnits = [.hour, .minute, .second]
        f.unitsStyle = .abbreviated
        f.maximumUnitCount = 2
        return String(localized: "\(f.string(from: Double(left) / speed) ?? "") left")
    }

    private func pauseText(_ r: PauseReason) -> LocalizedStringKey {
        switch r {
        case .user: "Paused"
        case .noNetwork: "Waiting for the network"
        case .diskMissing: "The disk is disconnected. Connect it to continue."
        case .noSpace: "Not enough space on the disk"
        }
    }

    private func failureText(_ e: DownloadError) -> LocalizedStringKey {
        switch e {
        case .releaseChanged: "Kiwix published a new version of this archive. Remove it and download again."
        case .checksumMismatch: "The file didn't pass the check. Remove it and download again."
        case .allMirrorsFailed: "Couldn't download from any server. Try again later."
        case .fileTooLargeForVolume: "The file is too big for this disk's format (FAT32). Choose another disk."
        case .foreignFileExists(let name): "A different file named \(name) is already in the folder. Move it away and try again."
        case .folderAccessLost: "Lost access to the folder. Connect the disk and resume."
        case .invalidRelease, .cannotPublishSafely: "This file can't be saved safely on this disk. Choose another disk."
        }
    }
}
