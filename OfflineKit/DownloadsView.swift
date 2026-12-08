// «Загрузки»: очередь, один файл за раз; пауза, продолжение, проверка, «Открыть в Kiwix» (SPEC §3).
import AppKit
import SwiftUI
import KitCore

struct DownloadsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let queue = model.downloads
        Page(title: "Downloads", subtitle: "Archives being downloaded and checked") {
            if let problem = queue.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.textSecondary)
            }
            PageSection("Queue") {
                if queue.items.isEmpty {
                    Note("Nothing is downloading yet.")
                } else {
                    ForEach(queue.items) { DownloadRow(item: $0) }
                    Note("One file at a time. Your Mac won't go to sleep on its own while downloading; with the lid closed, the download pauses and continues after wake.")
                        .padding(.top, 4)
                }
            }
            PageSection("Kit and disk") { DownloadKitButton() }
        }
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
            .buttonStyle(OutlineButtonStyle())
            .disabled(pending.isEmpty || model.downloads.isAdding || model.isManual || model.chosenVolume == nil)
            if model.downloads.isAdding { ProgressView().controlSize(.small) }
            Spacer()
            if !pending.isEmpty {
                Text(formatBytes(pending.reduce(0) { $0 + $1.snapshotSizeBytes }))
                    .font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
            }
        }
        // Кнопка не должна быть серой без объяснения.
        if model.isManual {
            Text("Downloads are for this Mac. Turn off “Planning for another computer” on This Mac.")
                .foregroundStyle(Theme.textSecondary)
        } else if let v = model.chosenVolume {
            HStack {
                Text("Disk: \(v.name) · \(formatBytes(v.availableBytes)) free · \(formatBytes(model.budget)) set aside")
                    .font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
                Spacer()
                ChooseDiskButton()
            }
        } else {
            HStack {
                Text("Choose a disk or folder for the kit first.").foregroundStyle(Theme.textSecondary)
                Spacer()
                ChooseDiskButton()
            }
        }
        if model.isManual || model.chosenVolume == nil {
            EmptyView()   // причина уже написана выше
        } else if case .failure? = model.plan {
            Text("Not enough space is set aside for the kit. Increase it on This Mac.").foregroundStyle(Theme.textSecondary)
        } else if !entries.isEmpty && pending.isEmpty {
            Text("Everything in the plan is already in the queue.").foregroundStyle(Theme.textSecondary)
        }
    }
}

private struct DownloadRow: View {
    @Environment(AppModel.self) private var model
    let item: QueueItem

    var body: some View {
        let phase = model.downloads.phases[item.id]
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(item.title.current).font(Theme.Font.headline)
                DottedLeader().frame(minWidth: 16)
                Text(formatBytes(item.release.sizeBytes)).font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
                controls(phase)
            }
            status(phase)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func status(_ phase: DownloadPhase?) -> some View {
        switch phase {
        case .downloading(let written, let total, let speed):
            ProgressView(value: Double(written), total: Double(max(total, 1))).tint(Theme.accent)
            Text("\(formatBytes(written)) of \(formatBytes(total)) · \(formatBytes(Int64(speed)))/s · \(eta(total - written, speed))")
                .font(Theme.Font.numeric).foregroundStyle(Theme.textSecondary)
        case .verifying(let read, let total):
            ProgressView(value: Double(read), total: Double(max(total, 1))).tint(Theme.accent)
            Text("Checking the file…").font(Theme.Font.body).foregroundStyle(Theme.textSecondary)
        case .paused(let reason):
            Text(pauseText(reason)).font(Theme.Font.body).foregroundStyle(Theme.textSecondary)
        case .failed(let error):
            Label(failureText(error), systemImage: "exclamationmark.triangle").font(Theme.Font.body)
        case .queued:
            Text("Waiting").font(Theme.Font.body).foregroundStyle(Theme.textSecondary)
        case .done, nil:
            if item.finished != nil {
                Label("Downloaded and checked", systemImage: "checkmark.circle").font(Theme.Font.body).foregroundStyle(Theme.textSecondary)
            } else {
                Text("Waiting").font(Theme.Font.body).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    @ViewBuilder
    private func controls(_ phase: DownloadPhase?) -> some View {
        let queue = model.downloads
        if let url = item.finished {
            Button("Open in Kiwix") { NSWorkspace.shared.open(url) }.buttonStyle(.link)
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
