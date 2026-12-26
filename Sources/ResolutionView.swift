// SPDX-License-Identifier: GPL-3.0-only
// Resolution changer for iOS 27, ported from Jond-ie/ResSet27 (based on
// sourcelocation/ResSet16; display catalog from DeviceKit / ios-resolution.com).
// Writes com.apple.iokit.IOMobileGraphicsFamily.plist via hotd0g.

import SwiftUI
import UIKit
import Darwin

struct ResolutionDisplay: Codable, Identifiable {
    struct Model: Codable { let name: String; let ids: [String] }
    let width: Int
    let height: Int
    var models: [Model] = []
    var id: String { "\(width) × \(height)" }
    var ratio: Double { Double(height) / Double(width) }
    var names: String { models.map(\.name).joined(separator: ", ") }

    static let catalog: [ResolutionDisplay] = {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "Displays", withExtension: "json"),
            Bundle.main.url(forResource: "Displays", withExtension: "json", subdirectory: "Sources"),
            Bundle.main.resourceURL?.appendingPathComponent("Displays.json")
        ]
        guard let url = candidates.compactMap({ $0 }).first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([ResolutionDisplay].self, from: data) else { return [] }
        return rows.sorted { $0.width < $1.width }
    }()
}

enum ResolutionError: LocalizedError {
    case access(String)
    case outOfBounds
    case write(String)
    case parse

    var errorDescription: String? {
        switch self {
        case .access(let detail):
            return "Нет доступа hotd0g к настройкам дисплея.\n\(detail)\nВыбери carrier-папку в Sandbox Escape (hotd0g) и повтори."
        case .outOfBounds:
            return "Разрешение вне допустимых границ (320×480 – 4096×4096)."
        case .write(let detail):
            return "Не удалось записать настройки дисплея: \(detail)"
        case .parse:
            return "Не удалось разобрать com.apple.iokit.IOMobileGraphicsFamily.plist."
        }
    }
}

final class ResolutionManager {
    static let shared = ResolutionManager()
    static let plistPath = "/private/var/mobile/Library/Preferences/com.apple.iokit.IOMobileGraphicsFamily.plist"
    private static let prefsDir = "/private/var/mobile/Library/Preferences"

    private let fm = FileManager.default

    private func ensureAccess() throws {
        // PhotosFileProvider grants the Library root reliably (same path icon
        // theming already uses); granting the Preferences subfolder directly
        // fails afterOpen even though the parent token covers it.
        let libraryRoot = "/private/var/mobile/Library"
        guard IconAccess.grant(libraryRoot) || IconAccess.grant(Self.prefsDir) || IconAccess.grant(Self.plistPath) else {
            throw ResolutionError.access("hotd0g не выдал доступ к \(Self.prefsDir)")
        }
    }

    func currentOverride() throws -> (width: Int, height: Int)? {
        try ensureAccess()
        guard fm.fileExists(atPath: Self.plistPath) else { return nil }
        let data = try Data(contentsOf: URL(fileURLWithPath: Self.plistPath))
        guard let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = obj as? [String: Any] else { throw ResolutionError.parse }
        guard let w = (dict["canvas_width"] as? NSNumber)?.intValue,
              let h = (dict["canvas_height"] as? NSNumber)?.intValue else { return nil }
        return (w, h)
    }

    func setResolution(width: Int, height: Int) throws {
        guard (320...4096).contains(width), (480...4096).contains(height) else {
            throw ResolutionError.outOfBounds
        }
        try ensureAccess()

        var dict: [String: Any] = [:]
        if fm.fileExists(atPath: Self.plistPath) {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: Self.plistPath)),
               let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
               let existing = obj as? [String: Any] {
                dict = existing
            }
        }
        dict["canvas_width"] = width
        dict["canvas_height"] = height
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)

        let fd = open(Self.plistPath, O_CREAT | O_WRONLY | O_TRUNC, 0o644)
        guard fd >= 0 else {
            throw ResolutionError.write(String(cString: strerror(errno)))
        }
        defer { close(fd) }
        var ok = true
        data.withUnsafeBytes { raw in
            var remaining = raw.count
            var base = raw.baseAddress
            while remaining > 0 {
                let n = Darwin.write(fd, base, remaining)
                if n <= 0 { ok = false; break }
                remaining -= n
                base = base?.advanced(by: n)
            }
        }
        if !ok || fsync(fd) != 0 {
            throw ResolutionError.write(String(cString: strerror(errno)))
        }
        if let saved = try? currentOverride() {
            guard saved.width == width, saved.height == height else {
                throw ResolutionError.write("значение не сохранилось после записи")
            }
        } else {
            throw ResolutionError.write("не удалось проверить записанное значение")
        }
    }

    func resetResolution() throws {
        try ensureAccess()
        if fm.fileExists(atPath: Self.plistPath) {
            if unlink(Self.plistPath) != 0 {
                throw ResolutionError.write(String(cString: strerror(errno)))
            }
        }
    }
}

struct ResolutionView: View {
    @State private var widthText = "\(Int(UIScreen.main.nativeBounds.width))"
    @State private var heightText = "\(Int(UIScreen.main.nativeBounds.height))"
    @State private var currentOverride: (width: Int, height: Int)?
    @State private var message: String?
    @State private var showingPresets = false
    @State private var lockedRatio: Double?
    @State private var showResetConfirmation = false
    @State private var showRespring = false
    @State private var loading = true

    private var native: ResolutionDisplay {
        let size = UIScreen.main.nativeBounds
        return ResolutionDisplay(width: Int(size.width), height: Int(size.height))
    }

    private var nativeSize: String { "\(Int(UIScreen.main.nativeBounds.width)) × \(Int(UIScreen.main.nativeBounds.height))" }

    private var model: String {
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let matches = ResolutionDisplay.catalog.filter { $0.models.contains { $0.ids.contains(machine) } }
        let row = matches.first { $0.id == nativeSize } ?? matches.first
        return row?.models.first { $0.ids.contains(machine) }?.name.components(separatedBy: " (").first ?? UIDevice.current.model
    }

    private var dimensions: ResolutionDisplay? {
        guard !isSavingInvalid, let w = Int(widthText), let h = Int(heightText) else { return nil }
        return ResolutionDisplay(width: w, height: h)
    }

    private var presetLabel: String {
        guard let row = dimensions else { return "Свои размеры" }
        if row.id == native.id { return "Родное" }
        return ResolutionDisplay.catalog.contains { $0.id == row.id } ? row.id : "Свои размеры"
    }

    private var changed: Bool {
        dimensions?.width != (currentOverride?.width ?? native.width) ||
        dimensions?.height != (currentOverride?.height ?? native.height)
    }

    private var isSavingInvalid: Bool {
        guard let width = Int(widthText), let height = Int(heightText) else { return true }
        return width < 320 || height < 480 || width > 4096 || height > 4096
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Устройство", value: model)
                LabeledContent("Родное", value: nativeSize)
                    .monospacedDigit()
                LabeledContent("Сохранено", value: currentOverride.map { "\($0.width) × \($0.height)" } ?? "—")
                    .monospacedDigit()
            } header: {
                Text("Дисплей")
            }

            Section {
                Button {
                    showingPresets = true
                } label: {
                    HStack {
                        Text("Пресет").foregroundStyle(.primary)
                        Spacer()
                        Text(presetLabel).monospacedDigit().foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.footnote.bold())
                    }
                }
                dimensionField("Ширина", text: input(width: true))
                dimensionField("Высота", text: input(width: false))
                Toggle("Сохранять пропорции", isOn: Binding(
                    get: { lockedRatio != nil },
                    set: { lockedRatio = $0 ? dimensions?.ratio : nil }
                )).disabled(dimensions == nil && lockedRatio == nil)
                Button {
                    saveResolution()
                } label: {
                    Label("Сохранить разрешение", systemImage: "square.and.arrow.down")
                }
                .disabled(isSavingInvalid)
            } header: {
                HStack {
                    Text("Пиксели")
                    Spacer()
                    if changed { Text("Есть несохранённые изменения").textCase(nil) }
                }
            } footer: {
                if let row = dimensions {
                    if abs(row.ratio / native.ratio - 1) > 0.005 {
                        Text("Пропорции отличаются от пропорций этого дисплея.")
                    }
                } else {
                    Text("Ширина 320–4096 px · Высота 480–4096 px")
                }
            }

            Section {
                Button {
                    showRespring = true
                } label: {
                    Label("Применить (Respring)", systemImage: "arrow.clockwise")
                }
                .disabled(currentOverride == nil)

                Button("Сбросить до родного разрешения", role: .destructive) {
                    showResetConfirmation = true
                }
                .disabled(currentOverride == nil)
            } header: {
                Text("Действия")
            } footer: {
                Text("Если после Respring разрешение не изменилось — полностью перезагрузи устройство. После смены разрешения интерфейс может выглядеть непривычно; сброс возвращает родные размеры.")
            }
        }
        .navigationTitle("Разрешение")
        .navigationBarTitleDisplayMode(.inline)
        .task { refresh() }
        .sheet(isPresented: $showingPresets) {
            ResolutionDisplayPicker(native: native, selectedID: dimensions?.id) { row in
                guard let row else { lockedRatio = nil; return }
                widthText = String(row.width)
                heightText = String(row.height)
                if lockedRatio != nil { lockedRatio = row.ratio }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Готово") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
        .fullScreenCover(isPresented: $showRespring) {
            NeoSpringView()
        }
        .confirmationDialog("Сбросить разрешение до родного?", isPresented: $showResetConfirmation, titleVisibility: .visible) {
            Button("Сбросить", role: .destructive) { resetResolution() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Сохранённые размеры холста будут удалены. После этого нажми Применить / перезагрузи устройство.")
        }
        .alert("Разрешение", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func input(width: Bool) -> Binding<String> {
        Binding(get: { width ? widthText : heightText }, set: { text in
            let digits = String(text.filter { $0.isASCII && $0.isNumber }.prefix(4))
            if width { widthText = digits } else { heightText = digits }
            guard let ratio = lockedRatio, let n = Double(digits), n > 0 else { return }
            if width { heightText = String(Int((n * ratio).rounded())) }
            else { widthText = String(Int((n / ratio).rounded())) }
        })
    }

    private func dimensionField(_ title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title, text: text)
                .keyboardType(.numberPad)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .multilineTextAlignment(.trailing)
                .frame(minWidth: 80, maxWidth: 160)
                .monospacedDigit()
                .accessibilityLabel(title)
                .accessibilityValue(text.wrappedValue)
        }
    }

    private func refresh() {
        loading = false
        currentOverride = try? ResolutionManager.shared.currentOverride()
        if let currentOverride {
            widthText = "\(currentOverride.width)"
            heightText = "\(currentOverride.height)"
        }
        if lockedRatio == nil, let row = dimensions { lockedRatio = row.ratio }
    }

    private func saveResolution() {
        guard let width = Int(widthText), let height = Int(heightText) else { return }
        do {
            try ResolutionManager.shared.setResolution(width: width, height: height)
            refresh()
            message = "Сохранено \(width) × \(height). Нажми «Применить (Respring)»."
        } catch {
            message = error.localizedDescription
        }
    }

    private func resetResolution() {
        do {
            try ResolutionManager.shared.resetResolution()
            currentOverride = nil
            widthText = "\(native.width)"
            heightText = "\(native.height)"
            if lockedRatio != nil { lockedRatio = native.ratio }
            message = "Сброшено до родного разрешения (\(nativeSize)). Нажми «Применить (Respring)» или перезагрузи устройство."
        } catch {
            message = error.localizedDescription
        }
    }
}

private struct ResolutionDisplayPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var padsExpanded = false
    let native: ResolutionDisplay
    let selectedID: String?
    let choose: (ResolutionDisplay?) -> Void

    var body: some View {
        NavigationStack {
            List {
                let current = ResolutionDisplay.catalog.first { $0.id == native.id } ?? native
                let others = ResolutionDisplay.catalog.filter { $0.id != native.id && matches($0) }
                let similar = others.filter { abs($0.ratio / native.ratio - 1) <= 0.005 }
                let rest = others.filter { abs($0.ratio / native.ratio - 1) > 0.005 }
                let pads = rest.filter { $0.names.hasPrefix("iPad") }
                if matches(current) || "This Device Native".localizedCaseInsensitiveContains(search) {
                    group("Это устройство", [current])
                } else if others.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
                group("Похожие пропорции", similar)
                group("Другие iPhone", rest.filter { $0.names.hasPrefix("iPhone") })
                if !pads.isEmpty {
                    if search.isEmpty {
                        DisclosureGroup("iPad", isExpanded: $padsExpanded) { rows(pads) }
                    } else {
                        group("iPad", pads)
                    }
                }
                if search.isEmpty {
                    Button("Свои размеры") { choose(nil); dismiss() }
                }
            }
            .searchable(text: $search, prompt: "Модель или разрешение")
            .navigationTitle("Пресеты")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Готово") { dismiss() } }
        }
    }

    private func matches(_ row: ResolutionDisplay) -> Bool {
        func normalize(_ s: String) -> String {
            s.lowercased().replacingOccurrences(of: "×", with: "x").replacingOccurrences(of: " ", with: "")
        }
        return search.isEmpty || normalize(row.names + " " + row.id).contains(normalize(search))
    }

    @ViewBuilder
    private func group(_ title: String, _ items: [ResolutionDisplay]) -> some View {
        if !items.isEmpty { Section(title) { rows(items) } }
    }

    private func rows(_ items: [ResolutionDisplay]) -> some View {
        ForEach(items) { row in
            let selected = row.id == selectedID
            Button {
                choose(row)
                UISelectionFeedbackGenerator().selectionChanged()
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.id).monospacedDigit()
                        if !row.names.isEmpty {
                            Text(row.names).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}
