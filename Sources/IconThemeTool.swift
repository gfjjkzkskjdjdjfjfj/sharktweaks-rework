// SPDX-License-Identifier: GPL-3.0-only
//
//  IconThemeTool.swift
//  Adapted from Mikasa-san/Samae (GPL-3.0) for SharkTweaksRework.
//  Custom app icons via WebClips + automatic in-place swap in IconState.plist.
//

import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers

struct IconThemeTool: View {
    @StateObject private var model = IconThemeModel()
    @State private var showBatch = false
    @State private var showEditor = false
    @State private var confirmRestoreAll = false
    @State private var restoreLayout = false
    @State private var showSaveSheet = false
    @State private var presetName = ""
    @State private var showThemes = false
    @State private var showFolder = false
    @State private var importError: String?
    @State private var showRespring = false
    @AppStorage("sharktweaks.icon.skipClock") private var skipClock = true
    @AppStorage("sharktweaks.icon.skipCalendar") private var skipCalendar = true
    @AppStorage("sharktweaks.icon.hideLabels") private var hideLabels = false

    var body: some View {
        Form {
            Section {
                Button {
                    showThemes = true
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Обзор тем иконок")
                            Text("Онлайн-темы и сохранённые в одном месте")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "square.grid.2x2.fill")
                    }
                }
                .disabled(model.busy)
                Button {
                    showFolder = true
                } label: {
                    Label("Импорт темы из папки", systemImage: "folder")
                }
                .disabled(model.busy)
                Button {
                    showEditor = true
                } label: {
                    Label("Заменить иконку одного приложения", systemImage: "plus.app")
                }
                .disabled(model.busy)
                Button {
                    showBatch = true
                } label: {
                    Label("Дополнительно: выбрать PNG-файлы", systemImage: "doc.badge.gearshape")
                }
                .disabled(model.busy)
            } header: {
                Label("Темы иконок", systemImage: "paintpalette")
            } footer: {
                Text("Нажми на тему, чтобы применить. Тема применяется только к установленным приложениям, а раскладка сначала сохраняется в бэкап.")
            }
        .oceanSection()

            Section {
                Toggle("Скрывать подписи у тематических иконок", isOn: $hideLabels)
            } footer: {
                Text("Убирает название под каждой тематической иконкой. Действует на иконки, которые ты применяешь с этого момента; для уже применённых примени тему заново.")
            }
        .oceanSection()

            Section {
                Toggle("Пропускать Часы", isOn: $skipClock)
                Toggle("Пропускать Календарь", isOn: $skipCalendar)
            } header: {
                Label("Не трогать эти приложения", systemImage: "hand.raised")
            } footer: {
                Text("Часы и Календарь анимируют свои иконки (секундная стрелка, текущая дата). Тема замораживает эту анимацию, поэтому по умолчанию они пропускаются.")
            }
        .oceanSection()

            if !model.records.isEmpty {
                Section("Тематические иконки") {
                    ForEach(model.records) { rec in
                        HStack(spacing: 12) {
                            IconThumb(data: IconThemeStore.shared.thumbnailData(for: rec))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rec.title)
                                    .font(.body.weight(.medium))
                                    .lineLimit(1)
                                Text(rec.bundleID)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Button("Вернуть", role: .destructive) {
                                Task { await model.restore(rec) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(model.busy)
                        }
                        .padding(.vertical, 3)
                    }
                }
        .oceanSection()
            }

            if model.hasLayoutBackup || !model.records.isEmpty {
                Section {
                    if !model.records.isEmpty {
                        Button("Удалить иконки, сохранив текущую раскладку") {
                            restoreLayout = false
                            confirmRestoreAll = true
                        }
                        .disabled(model.busy)
                    }
                    if model.hasLayoutBackup {
                        Button(role: .destructive) {
                            restoreLayout = true
                            confirmRestoreAll = true
                        } label: {
                            Label("Восстановить всё и оригинальную раскладку", systemImage: "arrow.uturn.backward")
                        }
                        .disabled(model.busy)
                        Button {
                            Task { await model.forceRestoreIconState() }
                        } label: {
                            Label("Восстановить раскладку иконок из бэкапа", systemImage: "clock.arrow.circlepath")
                        }
                        .disabled(model.busy)
                    }
                }
        .oceanSection()
            }

            Section {
                Button {
                    presetName = Self.defaultPresetName()
                    showSaveSheet = true
                } label: {
                    Label("Сохранить текущий домашний экран", systemImage: "square.and.arrow.down.on.square")
                }
                .disabled(model.busy)
                ForEach(model.presets) { preset in
                    HStack(spacing: 12) {
                        Image(systemName: "rectangle.on.rectangle.angled")
                            .foregroundStyle(.secondary)
                            .frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.name).font(.body.weight(.medium)).lineLimit(1)
                            Text(preset.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button("Применить") { Task { await model.restorePreset(preset) } }
                            .buttonStyle(.bordered).controlSize(.small).disabled(model.busy)
                    }
                    .padding(.vertical, 3)
                }
                .onDelete { idx in for i in idx { model.deletePreset(model.presets[i]) } }
            } header: {
                Text("Пресеты домашнего экрана")
            } footer: {
                Text("Сохрани весь домашний экран — включая текущую тему — и переключайся обратно в любой момент.")
            }
        .oceanSection()
        }
        .oceanScreen()
        .navigationTitle("Иконки")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.refreshApps() }
        .sheet(isPresented: $showBatch) {
            IconBatchView(model: model)
        }
        .sheet(isPresented: $showThemes) {
            ThemeRepoBrowser { imported in
                Task { await model.applyBatch(imported, hideOriginal: true) }
            }
        }
        .fileImporter(isPresented: $showFolder, allowedContentTypes: [.folder], allowsMultipleSelection: false) { result in
            switch result {
            case .failure(let error):
                importError = error.localizedDescription
            case .success(let urls):
                if let url = urls.first { readFolder(url) }
            }
        }
        .alert("Ошибка импорта", isPresented: Binding(
            get: { importError != nil }, set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(importError ?? "") }
        .sheet(isPresented: $showEditor) {
            IconThemeEditorSheet(homeApps: model.homeApps) { bundleID, title, png, hideOriginal in
                Task { await model.apply(bundleID: bundleID, title: title, iconPNG: png, hideOriginal: hideOriginal) }
            }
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
        .animation(.easeInOut(duration: 0.18), value: model.busy)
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
        .confirmationDialog("Восстановить все пользовательские иконки?", isPresented: $confirmRestoreAll, titleVisibility: .visible) {
            Button("Восстановить", role: .destructive) {
                Task { await model.restoreAll(originalLayout: restoreLayout) }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            if restoreLayout {
                Text("Восстановить первый бэкап раскладки? Более поздние изменения домашнего экрана будут потеряны.")
            } else {
                Text("Удалить только пользовательские иконки, сохранив текущую раскладку домашнего экрана?")
            }
        }
        .alert("Сохранить домашний экран", isPresented: $showSaveSheet) {
            TextField("Название", text: $presetName)
            Button("Сохранить") {
                let name = presetName
                Task { await model.savePreset(name: name) }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Сохранить текущую раскладку домашнего экрана и применённую тему под именем.")
        }
        .fullScreenCover(isPresented: $showRespring) {
            NeoSpringView()
        }
    }

    private func readFolder(_ url: URL) {
        importError = nil
        Task {
            do {
                let icons = try await Task.detached(priority: .userInitiated) {
                    try IconThemeRepo.icons(fromFolder: url)
                }.value
                await model.applyBatch(icons, hideOriginal: true)
            } catch {
                importError = error.localizedDescription
            }
        }
    }

    static func defaultPresetName() -> String {
        let df = DateFormatter(); df.dateFormat = "MMM d, HH:mm"
        return "Домашний экран " + df.string(from: Date())
    }
}

struct IconThumb: View {
    let data: Data?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color(uiColor: .secondarySystemFill))
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "app").foregroundStyle(.secondary)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

// MARK: - Editor & Interactive Square Crop

private struct IconThemeEditorSheet: View {
    let homeApps: [HomeScreenApp]
    let onApply: (String, String, Data, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var bundleID = ""
    @State private var title = ""
    @State private var hideOriginal = true
    @State private var showAppPicker = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var normalized: UIImage?
    @State private var zoom: CGFloat = 1.0
    @State private var lastZoom: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var viewportSize: CGSize = .zero
    @State private var isInteracting = false
    @State private var rendering = false

    private let minZoom: CGFloat = 1.0
    private let maxZoom: CGFloat = 5.0

    private var canApply: Bool {
        !bundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        normalized != nil && !rendering
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Приложение") {
                    if !homeApps.isEmpty {
                        Button {
                            showAppPicker = true
                        } label: {
                            Label("Выбрать с домашнего экрана", systemImage: "square.grid.2x2")
                        }
                    }
                    TextField("Bundle ID (например com.apple.Maps)", text: $bundleID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.subheadline.monospaced())
                    TextField("Отображаемое имя", text: $title)
                }
        .oceanSection()

                Section {
                    if let img = normalized {
                        HStack {
                            Spacer()
                            GeometryReader { geo in
                                let vp = geo.size
                                ZStack {
                                    Color(uiColor: .secondarySystemBackground)
                                    let base = max(vp.width / img.size.width, vp.height / img.size.height)
                                    let w = img.size.width * base * zoom
                                    let h = img.size.height * base * zoom
                                    Image(uiImage: img)
                                        .resizable()
                                        .frame(width: w, height: h)
                                        .offset(offset)
                                }
                                .frame(width: vp.width, height: vp.height)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: vp.width * 0.225, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: vp.width * 0.225, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(isInteracting ? 0.35 : 0.12), lineWidth: 1)
                                )
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { value in
                                            isInteracting = true
                                            let candidate = CGSize(
                                                width: lastOffset.width + value.translation.width,
                                                height: lastOffset.height + value.translation.height
                                            )
                                            offset = clampedOffset(candidate, zoom: zoom, viewport: vp)
                                        }
                                        .onEnded { _ in
                                            lastOffset = offset
                                            isInteracting = false
                                        }
                                )
                                .simultaneousGesture(
                                    MagnificationGesture()
                                        .onChanged { value in
                                            isInteracting = true
                                            let nextZoom = min(maxZoom, max(minZoom, lastZoom * value))
                                            zoom = nextZoom
                                            offset = clampedOffset(offset, zoom: nextZoom, viewport: vp)
                                        }
                                        .onEnded { _ in
                                            lastZoom = zoom
                                            lastOffset = offset
                                            isInteracting = false
                                        }
                                )
                                .onAppear { viewportSize = vp }
                                .onChange(of: vp) { _, newSize in
                                    viewportSize = newSize
                                    offset = clampedOffset(offset, zoom: zoom, viewport: newSize)
                                    lastOffset = offset
                                }
                            }
                            .frame(width: 180, height: 180)
                            Spacer()
                        }
                        .padding(.vertical, 8)

                        HStack {
                            Text("Масштаб")
                            Slider(value: Binding(
                                get: { zoom },
                                set: { next in
                                    zoom = next
                                    lastZoom = next
                                    offset = clampedOffset(offset, zoom: next, viewport: viewportSize)
                                    lastOffset = offset
                                }
                            ), in: minZoom...maxZoom)
                            Text(String(format: "%.1f×", zoom))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 36, alignment: .trailing)
                        }

                        if zoom > 1.001 || offset != .zero {
                            Button("Сбросить кадрирование") {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    zoom = 1.0; lastZoom = 1.0
                                    offset = .zero; lastOffset = .zero
                                }
                            }
                        }
                    }

                    Button {
                        showPhotoPicker = true
                    } label: {
                        Label(normalized == nil ? "Выбрать изображение иконки" : "Изменить изображение иконки",
                              systemImage: "photo.on.rectangle")
                    }
                } header: {
                    Text("Изображение иконки")
                } footer: {
                    if normalized != nil {
                        Text("Перетаскивай для перемещения, щипком меняй масштаб.")
                    }
                }
        .oceanSection()

                Section {
                    Toggle("Скрыть оригинал и заменить на месте", isOn: $hideOriginal)
                } footer: {
                    Text("Переносит оригинальную иконку в Медиатеку и ставит пользовательскую иконку на её точное место на домашнем экране после обновления SpringBoard.")
                }
        .oceanSection()
            }
        .oceanScreen()
            .navigationTitle("Новая иконка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Применить") {
                        guard let img = normalized, !rendering else { return }
                        rendering = true
                        let z = zoom, off = offset, vp = viewportSize
                        let bid = bundleID, name = title, hide = hideOriginal
                        Task {
                            let png = await Task.detached(priority: .userInitiated) {
                                IconImage.cropAndRender(img, zoom: z, offset: off,
                                                        viewportSize: vp,
                                                        outputSize: CGSize(width: 256, height: 256))
                            }.value
                            rendering = false
                            if let png {
                                onApply(bid, name, png, hide)
                                dismiss()
                            }
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canApply)
                }
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $pickerItem, matching: .images)
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        let prep = await Task.detached(priority: .userInitiated) {
                            IconImage.normalize(image, maxDimension: 1024)
                        }.value
                        normalized = prep
                        zoom = 1.0; lastZoom = 1.0
                        offset = .zero; lastOffset = .zero
                    }
                    pickerItem = nil
                }
            }
            .sheet(isPresented: $showAppPicker) {
                HomeScreenAppPickerSheet(apps: homeApps) { selected in
                    bundleID = selected.bundleID
                    if title.isEmpty {
                        let parts = selected.displayName.components(separatedBy: " · ")
                        title = parts.last ?? selected.displayName
                    }
                }
            }
        }
    }

    private func clampedOffset(_ proposed: CGSize, zoom: CGFloat, viewport: CGSize) -> CGSize {
        guard let img = normalized,
              img.size.width > 0, img.size.height > 0,
              viewport.width > 0, viewport.height > 0 else { return .zero }
        let base = max(viewport.width / img.size.width, viewport.height / img.size.height)
        let displayedW = img.size.width * base * zoom
        let displayedH = img.size.height * base * zoom
        let maxX = max(0, (displayedW - viewport.width) / 2)
        let maxY = max(0, (displayedH - viewport.height) / 2)
        return CGSize(
            width: min(maxX, max(-maxX, proposed.width)),
            height: min(maxY, max(-maxY, proposed.height))
        )
    }
}

private struct HomeScreenAppPickerSheet: View {
    let apps: [HomeScreenApp]
    let onSelect: (HomeScreenApp) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [HomeScreenApp] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return apps }
        return apps.filter {
            $0.displayName.localizedCaseInsensitiveContains(q) ||
            $0.bundleID.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { app in
                Button {
                    onSelect(app)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.displayName).foregroundStyle(.primary)
                        Text(app.bundleID).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }
            .oceanScreen()
            .searchable(text: $query, prompt: "Поиск приложений или Bundle ID")
            .navigationTitle("Приложения на экране")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }
                }
            }
        }
    }
}
