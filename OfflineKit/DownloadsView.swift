// «Загрузки»: очередь, один файл за раз; пауза, продолжение, проверка, «Открыть в Kiwix» (SPEC §3).
import AppKit
import SwiftUI
import KitCore

struct DownloadsView: View {
    @Environment(AppModel.self) private var model
    @Binding var selection: AppSection?

    var body: some View {
        let queue = model.downloads
        // Делим по составу набора только когда он рассчитан; в «раньше» — только готовые файлы.
        let kitIDs = Set(model.archivesToDownload.map(\.id))
        let outside = model.planReady ? queue.items.filter { $0.finished != nil && !kitIDs.contains($0.entryID) } : []
        let inKit = queue.items.filter { item in !outside.contains { $0.id == item.id } }
        Page(title: "Downloads", subtitle: "Kiwix knowledge archives from your kit") {
            if let problem = queue.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.textSecondary)
            }
            PageSection("Download queue") {
                // Выбор и запуск — только в «Мій набір»; здесь лишь подсказка, что часть набора не в очереди.
                let entries = model.archivesToDownload
                let notQueued = entries.filter { e in !queue.items.contains { $0.entryID == e.id } }.count
                if queue.isAdding {
                    HStack { ProgressView().controlSize(.small); Note("Adding archives to the queue…") }
                } else if model.planReady && !model.isManual && notQueued > 0 {
                    HStack {
                        Note("Kit archives not queued yet: \(notQueued) of \(entries.count).")
                        Spacer()
                        Button("Open My Kit") { selection = .kit }.buttonStyle(OutlineButtonStyle())
                    }
                }
                if inKit.isEmpty {
                    if !queue.isAdding { Note("Nothing queued yet.") }
                } else {
                    ForEach(inKit) { DownloadRow(item: $0) }
                    Note("One file at a time, each checked by SHA-256. Your Mac won't go to sleep on its own while downloading; with the lid closed, the download pauses and continues after wake.")
                        .padding(.top, 4)
                }
            }
            if !outside.isEmpty {
                PageSection("Downloaded earlier · not in the kit") {
                    ForEach(outside) { DownloadRow(item: $0) }
                }
            }
        }
        .navigationTitle("Downloads")
    }
}

/// Панель внизу «Мій набір»: кнопка с числом и размером архивов, диск назначения.
struct DownloadKitButton: View {
    @Environment(AppModel.self) private var model
    /// Вызывается, когда архивы встали в очередь: «Мій набір» переводит на «Завантаження».
    var onQueued: () -> Void = {}

    /// Диск назначения и смена диска; имя в одну строку, чтобы панель не росла в узком окне.
    @ViewBuilder private var disk: some View {
        if !model.isManual {
            if let v = model.chosenVolume {
                Text("\(v.name) · \(formatBytes(v.availableBytes)) free")
                    .font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
                    .lineLimit(1).truncationMode(.middle)
                    .accessibilityLabel(Text("Disk for the kit: \(v.name), \(formatBytes(v.availableBytes)) free"))
            }
            ChooseDiskButton()
        }
    }

    var body: some View {
        let entries = model.archivesToDownload
        let pending = entries.filter { e in !model.downloads.items.contains { $0.entryID == e.id } }
        if entries.isEmpty {   // нечего качать: без «0 · 0 байтів», причина — ниже
            HStack {
                if model.downloads.isAdding { ProgressView().controlSize(.small) }
                Spacer()
                disk
            }
        } else {
        HStack {
            Button {
                Task {
                    await model.downloads.add(pending, limit: model.downloadLimit(for: pending))
                    // Успех = хоть один архив встал в очередь (add может принять часть).
                    if pending.contains(where: { e in model.downloads.items.contains { $0.entryID == e.id } }) { onQueued() }
                }
            } label: {
                if pending.isEmpty && !entries.isEmpty {
                    Text("All kit archives are queued")
                } else {
                    Text("Download \(pending.count) Archives · \(formatBytes(pending.reduce(0) { $0 + $1.snapshotSizeBytes }))")
                }
            }
            .buttonStyle(OutlineButtonStyle())
            .disabled(pending.isEmpty || model.downloads.isAdding || model.isManual || model.chosenVolume == nil)
            if model.downloads.isAdding { ProgressView().controlSize(.small) }
            Spacer()
            disk
        }
        }
        // Кнопка не должна быть серой без объяснения; причина неудачи — рядом с кнопкой.
        if let problem = model.downloads.problem {
            Label(problem, systemImage: "exclamationmark.triangle").font(Theme.Font.body).foregroundStyle(Theme.textSecondary)
        }
        if let problem = model.diskProblem, !model.isManual {
            Label(problem, systemImage: "exclamationmark.triangle").font(Theme.Font.body).foregroundStyle(Theme.textSecondary)
        }
        if model.isManual {
            Note("Downloads are for this Mac. Turn off “Kit for another computer” on This Mac.")
        } else if model.chosenVolume == nil {
            Note("Choose a disk or folder for the kit first.")
        } else if case .failure? = model.plan {
            Note("Not enough space is set aside for the kit. Increase it on This Mac.")
        } else if model.plan == nil {
            Note("Loading the catalog…")
        } else if entries.isEmpty {
            Note("No archives selected")
        }
    }
}

private struct DownloadRow: View {
    @Environment(AppModel.self) private var model
    let item: QueueItem
    @State private var askingCancel = false

    var body: some View {
        let phase = model.downloads.phases[item.id]
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(item.title.current).font(Theme.Font.headline)
                DottedLeader().frame(minWidth: 16)
                Text(formatBytes(item.release.sizeBytes)).font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
            }
            status(phase)
            HStack(spacing: 8) { controls(phase) }   // кнопки со словами, не голые значки (юзабилити S08)
        }
        .accessibilityElement(children: .contain)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func status(_ phase: DownloadPhase?) -> some View {
        switch phase {
        case .downloading(let written, let total, let speed, let host):
            ProgressView(value: Double(written), total: Double(max(total, 1))).tint(Theme.accent)
            Text("\(formatBytes(written)) of \(formatBytes(total)) · \(formatBytes(Int64(speed)))/s · \(eta(total - written, speed))")
                .font(Theme.Font.numeric).foregroundStyle(Theme.textSecondary)
            if let host {
                Text("From the server \(host)").font(Theme.Font.numeric).foregroundStyle(Theme.textSecondary).textSelection(.enabled)
                if !item.isListedMirror(host) {
                    Label("This server isn't on the Kiwix mirror list. The file is still kept only if its checksum matches.", systemImage: "exclamationmark.triangle")
                        .font(Theme.Font.body).foregroundStyle(Theme.textSecondary)
                }
            }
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
            if model.downloads.rechecking.contains(item.id) {
                Text("Checking the file…").font(Theme.Font.body).foregroundStyle(Theme.textSecondary)
            } else if item.failedCheck {
                Label("The file didn't pass the check: it is damaged or was replaced. Don't open it.", systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Font.body.weight(.semibold))
                DamagedFileActions(item: item)
            } else if case .unavailable(let reason)? = item.checked?.outcome {
                // тот же текст, что на «Перевір сам»: один статус на всех экранах
                Label { Text("Couldn't check (\(item.checked!.date, format: .dateTime.day().month(.wide).year())): \(reason.text)") }
                    icon: { Image(systemName: "questionmark.square") }
                    .font(Theme.Font.body).foregroundStyle(Theme.textPrimary)
            } else if item.finished != nil {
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
            // не совпавший файл не открываем и не «продолжаем»: задача завершена, нужен новый файл
            // и не открываем файл с другого диска под тем же путём
            if !item.failedCheck, item.isOn(volume: model.chosenVolume?.uuid) { Button("Open in Kiwix") { NSWorkspace.shared.open(url) }.buttonStyle(.link) }
        } else {
            switch phase {
            case .downloading, .queued, .verifying:
                Button("Pause", systemImage: "pause.circle") { queue.pause(item) }.buttonStyle(OutlineButtonStyle())
            case .paused, .failed(.folderAccessLost), .failed(.allMirrorsFailed), .failed(.foreignFileExists),
                 .failed(.cannotPublishSafely), nil:
                Button("Resume", systemImage: "play.circle") { queue.resume(item) }.buttonStyle(OutlineButtonStyle())
            default:
                EmptyView()
            }
        }
        // Готовый файл остаётся на диске — убираем только строку; недокачанный удаляется вместе с частью файла.
        let removeHelp: LocalizedStringKey = item.finished == nil ? "Cancel the download. The partly downloaded file may be deleted." : "Remove from the list. The file stays on the disk."
        Button(item.finished == nil ? "Cancel" : "Remove", systemImage: "xmark.circle") {
            if item.finished == nil { askingCancel = true } else { queue.remove(item) }
        }
        .buttonStyle(OutlineButtonStyle()).help(removeHelp).accessibilityHint(removeHelp)
        .confirmationDialog(Text("Cancel the download of “\(item.title.current)”? The part already downloaded will be lost."),
                            isPresented: $askingCancel) {
            Button("Cancel Download", role: .destructive) {
                // пока диалог был открыт, загрузка могла закончиться: готовое не убираем
                if queue.items.first(where: { $0.id == item.id })?.finished == nil { queue.remove(item) }
            }
            Button("Don't Cancel", role: .cancel) {}
        }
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

/// Файл не прошёл проверку: загрузить заново одной кнопкой (после вопроса) и показать, где он лежит.
struct DamagedFileActions: View {
    @Environment(AppModel.self) private var model
    let item: QueueItem
    @State private var asking = false

    var body: some View {
        // только архив из текущего набора и при посчитанном бюджете; набор для другого компьютера отсюда не качается
        let entry = model.archivesToDownload.first { $0.id == item.entryID }
        let limit = entry.flatMap { model.downloadLimit(for: [$0], replacing: item.id) }
        let q = model.downloads
        let busy = !q.redownloading.isEmpty || q.isAdding || q.rechecking.contains(item.id)   // по одной: бюджет не делится дважды
        HStack(spacing: 8) {
            if entry != nil, limit != nil, !model.isManual {
                Button("Download Again…") { asking = true }.buttonStyle(OutlineButtonStyle()).disabled(busy)
            }
            // только на известном диске записи: не чужой файл под тем же путём
            if let url = item.finished, let v = item.volumeUUID, v == model.chosenVolume?.uuid {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.buttonStyle(OutlineButtonStyle())
            }
        }
        .confirmationDialog(Text("Move the damaged file “\(item.release.fileName)” to the Trash and download it again?"), isPresented: $asking) {
            Button("Move to Trash and Download Again", role: .destructive) {
                if let entry, let limit = model.downloadLimit(for: [entry], replacing: item.id) {
                    Task { await model.downloads.redownload(item, entry: entry, limit: limit) }
                }
            }
        }
    }
}
