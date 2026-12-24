// SPDX-License-Identifier: GPL-3.0-only
//
//  Icon18Pack.swift
//  Stock iOS 18 app icons bundled with SharkTweaksRework.
//  Icons are downsampled from catwithabaloon/iOS-18-icon-pack (Pack beta,
//  "Extracted from iOS 18 device"; extra icons from Pack 2.0), GPL-3.0.
//

import SwiftUI
import UIKit

enum Icon18Pack {
    struct Entry {
        let bundleID: String
        let title: String
    }

    static let entries: [Entry] = [
        .init(bundleID: "com.apple.AppStore", title: "App Store"),
        .init(bundleID: "com.apple.Bridge", title: "Watch"),
        .init(bundleID: "com.apple.calculator", title: "Калькулятор"),
        .init(bundleID: "com.apple.camera", title: "Камера"),
        .init(bundleID: "com.apple.DocumentsApp", title: "Файлы"),
        .init(bundleID: "com.apple.facetime", title: "FaceTime"),
        .init(bundleID: "com.apple.FinalCutApp", title: "Final Cut Pro"),
        .init(bundleID: "com.apple.FinalCutApp.companion", title: "Final Cut Camera"),
        .init(bundleID: "com.apple.findmy", title: "Локатор"),
        .init(bundleID: "com.apple.Fitness", title: "Фитнес"),
        .init(bundleID: "com.apple.freeform", title: "Freeform"),
        .init(bundleID: "com.apple.Health", title: "Здоровье"),
        .init(bundleID: "com.apple.Home", title: "Дом"),
        .init(bundleID: "com.apple.iBooks", title: "Книги"),
        .init(bundleID: "com.apple.ios.configurator", title: "Apple Configurator"),
        .init(bundleID: "com.apple.journal", title: "Журнал"),
        .init(bundleID: "com.apple.Keynote", title: "Keynote"),
        .init(bundleID: "com.apple.Maps", title: "Карты"),
        .init(bundleID: "com.apple.measure", title: "Измерение"),
        .init(bundleID: "com.apple.MobileAddressBook", title: "Контакты"),
        .init(bundleID: "com.apple.mobilecal", title: "Календарь"),
        .init(bundleID: "com.apple.mobilegarageband", title: "GarageBand"),
        .init(bundleID: "com.apple.mobilemail", title: "Почта"),
        .init(bundleID: "com.apple.mobilenotes", title: "Заметки"),
        .init(bundleID: "com.apple.mobilephone", title: "Телефон"),
        .init(bundleID: "com.apple.mobilesafari", title: "Safari"),
        .init(bundleID: "com.apple.mobileslideshow", title: "Фото"),
        .init(bundleID: "com.apple.MobileSMS", title: "Сообщения"),
        .init(bundleID: "com.apple.MobileStore", title: "iTunes Store"),
        .init(bundleID: "com.apple.mobiletimer", title: "Часы"),
        .init(bundleID: "com.apple.music.classical", title: "Классика"),
        .init(bundleID: "com.apple.Music", title: "Музыка"),
        .init(bundleID: "com.apple.news", title: "Новости"),
        .init(bundleID: "com.apple.Numbers", title: "Numbers"),
        .init(bundleID: "com.apple.Pages", title: "Pages"),
        .init(bundleID: "com.apple.Passbook", title: "Кошелёк"),
        .init(bundleID: "com.apple.Passwords", title: "Пароли"),
        .init(bundleID: "com.apple.podcasts", title: "Подкасты"),
        .init(bundleID: "com.apple.Preferences", title: "Настройки"),
        .init(bundleID: "com.apple.reminders", title: "Напоминания"),
        .init(bundleID: "com.apple.rsvp", title: "Приглашения"),
        .init(bundleID: "com.apple.shortcuts", title: "Команды"),
        .init(bundleID: "com.apple.stocks", title: "Акции"),
        .init(bundleID: "com.apple.TestFlight", title: "TestFlight"),
        .init(bundleID: "com.apple.tips", title: "Советы"),
        .init(bundleID: "com.apple.Translate", title: "Перевод"),
        .init(bundleID: "com.apple.tv", title: "TV"),
        .init(bundleID: "com.apple.VoiceMemos", title: "Диктофон"),
        .init(bundleID: "com.apple.weather", title: "Погода")
    ]

    static let bundleIDs: Set<String> = Set(entries.map(\.bundleID))

    private static func resourceURL(for bundleID: String) -> URL? {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: bundleID, withExtension: "png"),
            Bundle.main.url(forResource: bundleID, withExtension: "png", subdirectory: "Icons18"),
            Bundle.main.resourceURL?.appendingPathComponent("Icons18/\(bundleID).png"),
            Bundle.main.resourceURL?.appendingPathComponent("\(bundleID).png")
        ]
        return candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func icons() -> [IconImport] {
        entries.compactMap { entry in
            guard let url = resourceURL(for: entry.bundleID),
                  let png = try? Data(contentsOf: url), !png.isEmpty else { return nil }
            return IconImport(id: entry.bundleID, title: entry.title, png: png)
        }
    }
}

struct IconiOS18View: View {
    @StateObject private var model = IconThemeModel()
    @State private var packIcons: [IconImport] = []
    @State private var installedIDs: Set<String> = []
    @State private var checking = false
    @State private var confirmRestore = false
    @State private var showRespring = false

    private var matchedCount: Int {
        packIcons.filter { installedIDs.contains($0.id) }.count
    }

    private var hasAppliedFromPack: Bool {
        model.records.contains { Icon18Pack.bundleIDs.contains($0.bundleID) }
    }

    var body: some View {
        Form {
            Section {
                Button {
                    applyPack()
                } label: {
                    Label("Вернуть иконки из iOS 18", systemImage: "arrow.down.app.fill")
                        .fontWeight(.semibold)
                }
                .disabled(model.busy || packIcons.isEmpty)
            } header: {
                Label("iOS 18", systemImage: "photo.on.rectangle")
            } footer: {
                Text("Одной кнопкой применяет иконки стандартных приложений из iOS 18. Будут заменены только установленные приложения, остальные автоматически пропускаются. После применения нажми Respring (или перезагрузи устройство).")
            }

            if model.hasLayoutBackup || !model.records.isEmpty {
                Section {
                    Button(role: .destructive) {
                        confirmRestore = true
                    } label: {
                        Label("Откатить всё и вернуть оригиналы", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(model.busy)
                } header: {
                    Text("Откат")
                } footer: {
                    Text("Удаляет все созданные ярлыки-иконки и возвращает оригинальную раскладку домашнего экрана из бэкапа, сохранённого перед первым изменением.")
                }
            }

            Section {
                Button {
                    sendDiagnostics()
                } label: {
                    Label("Отправить диагностику раскладки", systemImage: "square.and.arrow.up")
                }
                .disabled(model.busy)
            } header: {
                Text("Диагностика")
            } footer: {
                Text("Отправляет текущий и резервный IconState.plist на локальный сервер, чтобы разобраться со сдвигом иконок.")
            }

            Section {
                if checking {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Проверка установленных приложений…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else if !packIcons.isEmpty {
                    Text("В паке \(packIcons.count) иконок; найдено установленных приложений: \(matchedCount).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 10) {
                    ForEach(packIcons) { icon in
                        VStack(spacing: 4) {
                            IconThumb(data: icon.png)
                                .opacity(installedIDs.isEmpty || installedIDs.contains(icon.id) ? 1 : 0.35)
                            Text(icon.title)
                                .font(.caption2)
                                .lineLimit(1)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Иконки в паке")
            } footer: {
                Text("Полупрозрачные иконки соответствуют приложениям, которых нет на этом устройстве — они будут пропущены.")
            }
        }
        .navigationTitle("Иконки iOS 18")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if packIcons.isEmpty {
                packIcons = Icon18Pack.icons()
            }
            await model.refreshApps()
            await refreshInstalled()
        }
        .overlay {
            if model.busy {
                VStack(spacing: 8) {
                    ProgressView()
                    if !model.busyTitle.isEmpty {
                        Text(model.busyTitle).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding()
                .background(.ultraThinMaterial)
                .cornerRadius(12)
            }
        }
        .alert("SharkTweaks", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil; model.offerRespring = false } }
        )) {
            if model.offerRespring {
                Button("Respring") {
                    model.alertMessage = nil
                    model.offerRespring = false
                    showRespring = true
                }
                Button("Позже", role: .cancel) {
                    model.alertMessage = nil
                    model.offerRespring = false
                }
            } else {
                Button("OK") { model.alertMessage = nil }
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
        .confirmationDialog("Откатить все иконки и вернуть оригиналы?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Откатить всё", role: .destructive) {
                Task { await model.restoreAll(originalLayout: true) }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Все пользовательские иконки будут удалены, а домашний экран вернётся к раскладке из первого бэкапа SharkTweaks.")
        }
        .fullScreenCover(isPresented: $showRespring) {
            NeoSpringView()
        }
    }

    private func applyPack() {
        let icons = packIcons.isEmpty ? Icon18Pack.icons() : packIcons
        guard !icons.isEmpty else {
            model.alertMessage = "В сборку не попали PNG-иконки iOS 18."
            return
        }
        Task {
            await model.applyStockPack(icons)
            await refreshInstalled()
        }
    }

    private func refreshInstalled() async {
        checking = true
        let ids = await Task.detached(priority: .userInitiated) {
            IconThemeStore.installedBundleIDs()
        }.value
        installedIDs = ids
        checking = false
    }

    // MARK: - Layout diagnostics

    private func sendDiagnostics() {
        Task {
            let outcome = await LayoutDiagnostics.upload()
            model.alertMessage = outcome
        }
    }
}

enum LayoutDiagnostics {
    static let endpoint = URL(string: "http://192.168.100.4:8765/upload")!

    static func upload() async -> String {
        let library = "/private/var/mobile/Library"
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SharkTweaks/IconTheme", isDirectory: true)
        var files: [(String, Data)] = []

        let backupCandidates: [(String, URL)] = [
            ("backup_IconState.plist", docs.appendingPathComponent("Backups/IconState.plist")),
            ("backup_DesiredIconState.plist", docs.appendingPathComponent("Backups/DesiredIconState.plist")),
            ("records.json", docs.appendingPathComponent("records.json"))
        ]
        for (name, url) in backupCandidates {
            if let data = try? Data(contentsOf: url) { files.append((name, data)) }
        }

        _ = await Task.detached(priority: .userInitiated) { IconAccess.grant(library) }.value
        let currentCandidates: [(String, String)] = [
            ("current_IconState.plist", library + "/SpringBoard/IconState.plist"),
            ("current_DesiredIconState.plist", library + "/SpringBoard/DesiredIconState.plist")
        ]
        for (name, path) in currentCandidates {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
                files.append((name, data))
            }
        }
        if let entries = try? fm.contentsOfDirectory(atPath: library + "/WebClips") {
            let listing = entries.sorted().joined(separator: "\n")
            if let data = listing.data(using: .utf8) {
                files.append(("webclips_list.txt", data))
            }
        }
        guard !files.isEmpty else { return "Не удалось прочитать файлы раскладки." }

        let boundary = "----SharkTweaksDiag\(UUID().uuidString)"
        var body = Data()
        for (name, data) in files {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
            body.append(data)
            body.append("\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        do {
            let (_, response) = try await URLSession.shared.upload(for: request, from: body)
            if let http = response as? HTTPURLResponse, 200..<400 ~= http.statusCode {
                return "Диагностика отправлена (\(files.count) файлов)."
            }
            return "Сервер ответил ошибкой."
        } catch {
            return "Не удалось отправить диагностику: \(error.localizedDescription)"
        }
    }

}
