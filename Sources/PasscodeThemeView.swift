import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

private struct PasscodeFeedback {
    let title: String
    let message: String
    let offersRespring: Bool
}

struct PasscodeThemeView: View {
    private let store = KeypadThemeStore.shared

    @State private var digits: [Int: Data] = [:]
    @State private var themeName = ""
    @State private var zoom = 1.0

    @State private var busy = false
    @State private var busyTitle = ""
    @State private var checkInProgress = false
    @State private var checkError: String?
    @State private var snapshot: KeypadThemeStore.Snapshot?
    @State private var hasBackup = false

    @State private var showImporter = false
    @State private var showKeyImporter = false
    @State private var fileKeyDigit: Int?
    @State private var digitMenu: Int?
    @State private var pickingDigit: Int?
    @State private var photoPickerPresented = false
    @State private var photoItem: PhotosPickerItem?

    @State private var confirmApply = false
    @State private var confirmRestore = false
    @State private var feedback: PasscodeFeedback?
    @State private var showRespring = false
    @State private var showDiagnostics = false
    @State private var lastResult = ""
    @State private var exportURL: URL?

    @State private var showFontImporter = false
    @State private var loadedFontPostScript: String?
    @State private var fontDisplayName = ""
    @AppStorage("passcodeFontSize") private var fontSize = 115.0
    @AppStorage("passcodeGlyphWhite") private var glyphWhite = true

    private var canApply: Bool {
        digits.count == 10 && (snapshot?.canApply ?? false)
            && !checkInProgress && checkError == nil && !busy
    }

    private var systemStatusText: String {
        if checkInProgress { return "Проверка системного keypad…" }
        if let checkError = checkError { return checkError }
        guard let snapshot = snapshot else { return "Нет данных" }
        if snapshot.canApply {
            let folders = snapshot.directories.count
            return "Готово: \(snapshot.targetCount) изображений в \(folders) папк\(folders == 1 ? "е" : "ах")."
        }
        return snapshot.issues.isEmpty ? "Подходящий набор системных keypad-изображений не найден." : snapshot.issues.joined(separator: "\n\n")
    }

    var body: some View {
        Form {
            previewSection
            systemSection
            importSection
            fontSection
            if !digits.isEmpty { keysSection; zoomSection }
            applySection
            if !lastResult.isEmpty { resultSection }
        }
        .oceanScreen()
        .navigationTitle("Passcode Changer")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(busy)
        .overlay {
            if busy {
                ProgressView(busyTitle.isEmpty ? "Выполняется…" : busyTitle)
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(12)
            }
        }
        .task { inspectKeypad() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            handleImport(result)
        }
        .fileImporter(isPresented: $showKeyImporter, allowedContentTypes: [.png], allowsMultipleSelection: false) { result in
            handleKeyImport(result)
        }
        .fileImporter(isPresented: $showFontImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            handleFontImport(result)
        }
        .photosPicker(isPresented: $photoPickerPresented, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item = item, let digit = pickingDigit else { return }
            Task {
                let loaded = try? await item.loadTransferable(type: Data.self)
                await MainActor.run {
                    photoItem = nil
                    guard let data = loaded else {
                        pickingDigit = nil
                        feedback = PasscodeFeedback(title: "Ошибка", message: "Не удалось прочитать изображение.", offersRespring: false)
                        return
                    }
                    do {
                        digits[digit] = try ThemeImages.thumbnail(data)
                        themeName = ""
                        exportURL = nil
                        pickingDigit = nil
                        lastResult = "Клавиша \(digit): выбрано изображение из Фото."
                    } catch {
                        pickingDigit = nil
                        feedback = PasscodeFeedback(title: "Ошибка", message: "Не удалось использовать изображение.\n\(PasscodeThemeErrorText.message(error))", offersRespring: false)
                    }
                }
            }
        }
        .confirmationDialog(
            digitMenu.map { "Клавиша \($0)" } ?? "",
            isPresented: Binding(get: { digitMenu != nil }, set: { if !$0 { digitMenu = nil } }),
            titleVisibility: .visible
        ) {
            if let digit = digitMenu {
                Button("Выбрать PNG из Файлов") {
                    digitMenu = nil
                    fileKeyDigit = digit
                    DispatchQueue.main.async { showKeyImporter = true }
                }
                Button("Выбрать из Фото") {
                    digitMenu = nil
                    pickingDigit = digit
                    DispatchQueue.main.async { photoPickerPresented = true }
                }
                if digits[digit] != nil {
                    Button("Убрать картинку", role: .destructive) {
                        digits.removeValue(forKey: digit)
                        themeName = ""
                        exportURL = nil
                        digitMenu = nil
                    }
                }
            }
            Button("Отмена", role: .cancel) { digitMenu = nil }
        }
        .confirmationDialog("Применить тему клавиатуры пароля?", isPresented: $confirmApply, titleVisibility: .visible) {
            Button("Применить") { applyTheme() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Будут сохранены оригинальные изображения, заменены файлы TelephonyUI и выполнена проверка записи.")
        }
        .confirmationDialog("Восстановить оригинальную клавиатуру пароля?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Восстановить", role: .destructive) { restoreTheme() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Будут восстановлены изображения, сохранённые до первого применения темы.")
        }
        .alert(
            feedback?.title ?? "",
            isPresented: Binding(get: { feedback != nil }, set: { if !$0 { feedback = nil } })
        ) {
            if feedback?.offersRespring == true {
                Button("Respring") {
                    feedback = nil
                    showRespring = true
                }
            }
            Button("OK", role: .cancel) { feedback = nil }
        } message: {
            Text(feedback?.message ?? "")
        }
        .fullScreenCover(isPresented: $showRespring) {
            NeoSpringView()
        }
    }

    // MARK: - Sections

    private var previewSection: some View {
        Section {
            SwissKnifeKeypadPreview(images: digits, zoom: CGFloat(zoom))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        } header: {
            Text("Предпросмотр")
        } footer: {
            Text("Компактная сетка клавиатуры 3×4 в стиле Swiss Knife: выбранные PNG-цифры показываются в кружках с учётом масштаба. Ноль — по центру нижнего ряда.")
        }
        .oceanSection()
    }

    private var systemSection: some View {
        Section {
            if checkInProgress {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Подготовка доступа к TelephonyUI…")
                        .font(.footnote)
                }
            } else if checkError != nil {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Ошибка проверки keypad", systemImage: "exclamationmark.triangle")
                        .foregroundColor(.red)
                        .font(.footnote)
                    Text(systemStatusText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                    Button("Повторить") { inspectKeypad() }
                        .disabled(busy)
                }
            } else if let snapshot = snapshot, snapshot.canApply {
                Label(systemStatusText, systemImage: "checkmark.circle.fill")
                    .foregroundColor(.green)
                    .font(.footnote)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(systemStatusText)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                    Button("Повторить") { inspectKeypad() }
                        .disabled(busy)
                }
            }
        } header: {
            Text("Системный keypad")
        } footer: {
            Text("Ищет PNG-файлы клавиш 0–9 в /private/var/mobile/Library/Caches/TelephonyUI-10 (и 9/8). Если файлов нет — открой экран ввода пароля один раз и нажми «Повторить».")
        }
        .oceanSection()
    }

    private var importSection: some View {
        Section {
            Button {
                showImporter = true
            } label: {
                Label("Импортировать тему (.zip / .passthm)", systemImage: "square.and.arrow.down")
            }
            if !themeName.isEmpty {
                Text("Тема: \(themeName)")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        } header: {
            Text("Тема")
        } footer: {
            Text("Архив должен содержать по одному изображению для каждой цифры 0–9 (например 0.png … 9.png или en-0-….png). Можно не импортировать архив, а назначить по одной PNG-картинке на каждую цифру ниже.")
        }
        .oceanSection()
    }

    private var fontSection: some View {
        Section {
            Button {
                showFontImporter = true
            } label: {
                Label("Загрузить шрифт (.ttf / .otf)", systemImage: "textformat")
            }
            if !fontDisplayName.isEmpty {
                HStack {
                    Text("Шрифт")
                    Spacer()
                    Text(fontDisplayName)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .font(.footnote)
            }
            HStack {
                Text("Размер цифр")
                Spacer()
                Text("\(Int(fontSize)) px")
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            Slider(value: $fontSize, in: 50...145, step: 1)
            Picker("Цвет цифр", selection: $glyphWhite) {
                Text("Белый").tag(true)
                Text("Чёрный").tag(false)
            }
            .pickerStyle(.segmented)
            Button {
                if let ps = loadedFontPostScript {
                    generateDigitsFromFont(postScript: ps)
                }
            } label: {
                Label("Сгенерировать цифры 0–9", systemImage: "wand.and.stars")
            }
            .disabled(loadedFontPostScript == nil || busy)
        } header: {
            Text("Генератор из шрифта")
        } footer: {
            Text("Из .ttf/.otf создаются прозрачные PNG 150×150 с цифрами 0–9 по центру (размер шрифта по умолчанию 115 px). После генерации их можно поправить по одной цифре, применить сразу или сохранить в .passthm.")
        }
        .oceanSection()
    }

    private var keysSection: some View {
        Section {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 12) {
                ForEach(0..<10, id: \.self) { digit in
                    keyCell(digit)
                }
            }
            .padding(.vertical, 4)

            Button(role: .destructive) {
                digits = [:]
                themeName = ""
                exportURL = nil
            } label: {
                Label("Убрать все клавиши", systemImage: "xmark.circle")
            }
        } header: {
            Text("Клавиши (\(digits.count)/10)")
        } footer: {
            Text("Нажми на цифру и выбери PNG из Файлов или картинку из Фото. Для применения или экспорта в .passthm нужны все 10.")
        }
        .oceanSection()
    }

    private func keyCell(_ digit: Int) -> some View {
        Button {
            digitMenu = digit
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(white: 0.45))
                    if let data = digits[digit], let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(4)
                    } else {
                        Image(systemName: "plus")
                            .font(.title3)
                            .foregroundColor(.white.opacity(0.9))
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(digits[digit] != nil ? Color.accentColor.opacity(0.7) : .clear, lineWidth: 2)
                )
                Text(verbatim: String(digit))
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private var zoomSection: some View {
        Section {
            HStack {
                Text("Масштаб клавиш")
                Spacer()
                Text(String(format: "%.1f×", zoom))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            Slider(value: $zoom, in: 0.1...10, step: 0.1)
            if zoom != 1 {
                Button("Сбросить масштаб") { zoom = 1 }
            }
        } header: {
            Text("Размер")
        } footer: {
            Text("Масштабирует картинку внутри каждой клавиши (0.1×–10×).")
        }
        .oceanSection()
    }

    private var applySection: some View {
        Section {
            Button {
                confirmApply = true
            } label: {
                Label("Применить", systemImage: "checkmark.circle")
            }
            .disabled(!canApply)

            Button {
                exportTheme()
            } label: {
                Label("Конвертировать в .passthm", systemImage: "doc.zipper")
            }
            .disabled(digits.count != 10 || busy)

            if let exportURL = exportURL {
                ShareLink(item: exportURL) {
                    Label("Поделиться \(exportURL.lastPathComponent)", systemImage: "square.and.arrow.up")
                }
                Text("Файл сохранён в Файлы → На iPhone → SharkTweaks → \(exportURL.lastPathComponent)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Button(role: .destructive) {
                confirmRestore = true
            } label: {
                Label("Восстановить оригинал", systemImage: "arrow.uturn.backward")
            }
            .disabled(!hasBackup || checkInProgress)

            Button {
                showRespring = true
            } label: {
                Label("Respring", systemImage: "arrow.clockwise")
            }
        } header: {
            Text("Действия")
        } footer: {
            Text("«Применить» заменит файлы TelephonyUI (оригиналы сохраняются в бэкап). «Конвертировать в .passthm» создаст архив с 0.png…9.png в Documents приложения — его можно установить/импортировать позже или поделиться. После применения нажми Respring или перезагрузи устройство.")
        }
        .oceanSection()
    }

    private var resultSection: some View {
        Section {
            Text(lastResult)
                .font(.footnote)
                .foregroundColor(.secondary)
                .textSelection(.enabled)
            DisclosureGroup("Диагностика", isExpanded: $showDiagnostics) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(systemStatusText)
                    if let snapshot = snapshot, !snapshot.directories.isEmpty {
                        Text(snapshot.directories.joined(separator: "\n"))
                            .font(.caption.monospaced())
                    }
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
        } header: {
            Text("Результат")
        }
        .oceanSection()
    }

    // MARK: - Actions

    private func inspectKeypad() {
        guard !busy, !checkInProgress else { return }
        checkInProgress = true
        checkError = nil
        Task.detached(priority: .userInitiated) {
            do {
                let snap = try store.inspect()
                await MainActor.run {
                    snapshot = snap
                    hasBackup = store.hasBackup
                    checkInProgress = false
                    checkError = snap.canApply ? nil : (snap.issues.isEmpty ? "Нет данных keypad." : snap.issues.joined(separator: "\n\n"))
                }
            } catch {
                await MainActor.run {
                    snapshot = nil
                    hasBackup = store.hasBackup
                    checkInProgress = false
                    checkError = PasscodeThemeErrorText.message(error)
                }
            }
        }
    }

    private func handleFontImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError {
                feedback = PasscodeFeedback(title: "Ошибка шрифта", message: PasscodeThemeErrorText.message(error), offersRespring: false)
            }
        case .success(let urls):
            guard let url = urls.first else { return }
            let ext = url.pathExtension.lowercased()
            guard ext == "ttf" || ext == "otf" else {
                feedback = PasscodeFeedback(title: "Ошибка шрифта", message: "Выберите файл .ttf или .otf.", offersRespring: false)
                return
            }
            busy = true
            busyTitle = "Загрузка шрифта…"
            Task.detached(priority: .userInitiated) {
                do {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let postScript = try PasscodeFontGenerator.registerFont(at: url)
                    await MainActor.run {
                        loadedFontPostScript = postScript
                        fontDisplayName = url.lastPathComponent
                        busy = false
                        generateDigitsFromFont(postScript: postScript)
                    }
                } catch {
                    await MainActor.run {
                        busy = false
                        feedback = PasscodeFeedback(title: "Ошибка шрифта", message: PasscodeThemeErrorText.message(error), offersRespring: false)
                    }
                }
            }
        }
    }

    private func generateDigitsFromFont(postScript: String) {
        guard !busy else { return }
        let size = CGFloat(fontSize)
        let white = glyphWhite
        busy = true
        busyTitle = "Генерация цифр 0–9…"
        Task.detached(priority: .userInitiated) {
            do {
                let images = try PasscodeFontGenerator.generateDigits(postScriptName: postScript, fontSize: size, white: white)
                await MainActor.run {
                    busy = false
                    digits = Dictionary(uniqueKeysWithValues: images.enumerated().map { ($0.offset, $0.element) })
                    themeName = "Шрифт \(fontDisplayName)"
                    exportURL = nil
                    lastResult = "Сгенерировано 10 PNG 150×150 из шрифта \(fontDisplayName) (размер \(Int(size)) px, \(white ? "белый" : "чёрный"))."
                }
            } catch {
                await MainActor.run {
                    busy = false
                    feedback = PasscodeFeedback(title: "Ошибка генерации", message: PasscodeThemeErrorText.message(error), offersRespring: false)
                }
            }
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            feedback = PasscodeFeedback(title: "Ошибка импорта", message: PasscodeThemeErrorText.message(error), offersRespring: false)
        case .success(let urls):
            guard let url = urls.first else { return }
            let ext = url.pathExtension.lowercased()
            guard ext == "zip" || ext == "passthm" else {
                feedback = PasscodeFeedback(title: "Ошибка импорта", message: "Выберите файл .zip или .passthm.", offersRespring: false)
                return
            }
            busy = true
            busyTitle = "Импорт темы…"
            Task.detached(priority: .userInitiated) {
                do {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let bytes = try ThemeImages.readArchive(from: url)
                    let images = try ThemeImages.digits(in: bytes)
                    await MainActor.run {
                        busy = false
                        digits = Dictionary(uniqueKeysWithValues: images.enumerated().map { ($0.offset, $0.element) })
                        themeName = url.deletingPathExtension().lastPathComponent
                        exportURL = nil
                        lastResult = "Импортировано 10 клавиш из \(url.lastPathComponent)."
                    }
                } catch {
                    await MainActor.run {
                        busy = false
                        feedback = PasscodeFeedback(title: "Ошибка импорта", message: PasscodeThemeErrorText.message(error), offersRespring: false)
                    }
                }
            }
        }
    }

    private func handleKeyImport(_ result: Result<[URL], Error>) {
        let digit = fileKeyDigit
        fileKeyDigit = nil
        guard let digit = digit else { return }
        switch result {
        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError {
                feedback = PasscodeFeedback(title: "Ошибка", message: PasscodeThemeErrorText.message(error), offersRespring: false)
            }
        case .success(let urls):
            guard let url = urls.first else { return }
            busy = true
            busyTitle = "Загрузка PNG…"
            Task.detached(priority: .userInitiated) {
                do {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let data = try ThemeImages.read(url, limit: 16 * 1_048_576)
                    let normalized = try ThemeImages.thumbnail(data)
                    await MainActor.run {
                        busy = false
                        digits[digit] = normalized
                        themeName = ""
                        exportURL = nil
                        lastResult = "Клавиша \(digit): загружен PNG \(url.lastPathComponent)."
                    }
                } catch {
                    await MainActor.run {
                        busy = false
                        feedback = PasscodeFeedback(title: "Ошибка", message: PasscodeThemeErrorText.message(error), offersRespring: false)
                    }
                }
            }
        }
    }

    private func exportTheme() {
        guard digits.count == 10, !busy else { return }
        let images = (0...9).compactMap { digits[$0] }
        busy = true
        busyTitle = "Сохранение .passthm…"
        Task.detached(priority: .userInitiated) {
            do {
                let url = try ThemeImages.exportPassthm(digits: images)
                await MainActor.run {
                    busy = false
                    exportURL = url
                    lastResult = "Создан \(url.lastPathComponent). Его можно найти в Файлах → На iPhone → SharkTweaks."
                    feedback = PasscodeFeedback(title: "Сохранено", message: lastResult + "\nФайл также можно отправить кнопкой «Поделиться».", offersRespring: false)
                }
            } catch {
                await MainActor.run {
                    busy = false
                    feedback = PasscodeFeedback(title: "Ошибка экспорта", message: PasscodeThemeErrorText.message(error), offersRespring: false)
                }
            }
        }
    }

    private func applyTheme() {
        guard canApply, !busy else { return }
        let images = (0...9).compactMap { digits[$0] }
        let z = CGFloat(zoom)
        busy = true
        busyTitle = "Применение темы…"
        Task.detached(priority: .userInitiated) {
            do {
                let report = try store.apply(digits: images, zoom: z)
                let snap = try? store.inspect()
                await MainActor.run {
                    busy = false
                    if let snap = snap { snapshot = snap }
                    hasBackup = store.hasBackup
                    lastResult = "Применено и проверено \(report.fileCount) файлов клавиш."
                    feedback = PasscodeFeedback(title: "Применено", message: lastResult + "\nНажмите Respring или перезагрузите устройство, чтобы увидеть новую клавиатуру пароля.", offersRespring: true)
                }
            } catch {
                let detail = PasscodeThemeErrorText.message(error)
                await MainActor.run {
                    busy = false
                    lastResult = detail
                    feedback = PasscodeFeedback(title: "Ошибка применения", message: detail, offersRespring: false)
                }
            }
        }
    }

    private func restoreTheme() {
        guard !busy else { return }
        busy = true
        busyTitle = "Восстановление…"
        Task.detached(priority: .userInitiated) {
            do {
                let report = try store.restore()
                let snap = try? store.inspect()
                await MainActor.run {
                    busy = false
                    if let snap = snap { snapshot = snap }
                    hasBackup = store.hasBackup
                    lastResult = "Восстановлено и проверено \(report.fileCount) оригинальных файлов клавиш."
                    feedback = PasscodeFeedback(title: "Восстановлено", message: lastResult + "\nНажмите Respring или перезагрузите устройство.", offersRespring: true)
                }
            } catch {
                let detail = PasscodeThemeErrorText.message(error)
                await MainActor.run {
                    busy = false
                    lastResult = detail
                    feedback = PasscodeFeedback(title: "Ошибка восстановления", message: detail, offersRespring: false)
                }
            }
        }
    }
}

private struct SwissKnifeKeypadPreview: View {
    let images: [Int: Data]
    var zoom: CGFloat = 1
    @Environment(\.colorScheme) private var colorScheme

    private let rows: [[Int]] = [[1, 2, 3], [4, 5, 6], [7, 8, 9], [-1, 0, -2]]
    private let letters: [Int: String] =
        [2: "ABC", 3: "DEF", 4: "GHI", 5: "JKL", 6: "MNO", 7: "PQRS", 8: "TUV", 9: "WXYZ", 0: "+"]

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let cellW = width / 3.0
            let cellH = height / 4.0
            let diameter = min(cellW, cellH) * 0.80
            ZStack {
                ForEach(rows, id: \.self) { row in
                    ForEach(row, id: \.self) { digit in
                        if digit >= 0, let pos = position(for: digit) {
                            keyView(digit, diameter: diameter)
                                .position(x: (CGFloat(pos.col) + 0.5) * cellW,
                                          y: (CGFloat(pos.row) + 0.5) * cellH)
                        }
                    }
                }
            }
        }
        .aspectRatio(915.0 / 1148.0, contentMode: .fit)
        .frame(maxWidth: 240)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(previewBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color(.separator).opacity(0.7), lineWidth: 1)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.10), radius: 10, x: 0, y: 4)
        .padding(.horizontal, 4)
    }

    private func position(for digit: Int) -> (row: Int, col: Int)? {
        switch digit {
        case 1: return (0, 0)
        case 2: return (0, 1)
        case 3: return (0, 2)
        case 4: return (1, 0)
        case 5: return (1, 1)
        case 6: return (1, 2)
        case 7: return (2, 0)
        case 8: return (2, 1)
        case 9: return (2, 2)
        case 0: return (3, 1)
        default: return nil
        }
    }

    private var previewBackground: Color {
        colorScheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.12) : Color(.secondarySystemGroupedBackground)
    }

    private var circleFill: Color {
        colorScheme == .dark ? Color(red: 58.0/255.0, green: 60.0/255.0, blue: 62.0/255.0) : Color.white.opacity(0.92)
    }

    @ViewBuilder
    private func keyView(_ digit: Int, diameter: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(circleFill)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.25 : 0.12), radius: 2.5, x: 0, y: 2)
                .overlay(
                    Circle().strokeBorder(
                        LinearGradient(colors: [.white.opacity(colorScheme == .dark ? 0.25 : 0.45),
                                                .clear,
                                                .white.opacity(colorScheme == .dark ? 0.25 : 0.45)],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.8)
                )
            if let data = images[digit], let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(zoom)
                    .padding(diameter * 0.08)
                    .clipShape(Circle())
            } else {
                VStack(spacing: 0) {
                    Text(verbatim: String(digit))
                        .font(.system(size: diameter * 0.42, weight: .regular, design: .rounded))
                        .foregroundStyle(colorScheme == .dark ? .white : .black)
                    if digit != 0, let letters = letters[digit] {
                        Text(verbatim: letters)
                            .font(.system(size: diameter * 0.13, weight: .semibold))
                            .tracking(1.0)
                            .foregroundStyle((colorScheme == .dark ? Color.white : Color.black).opacity(0.85))
                    }
                }
            }
        }
        .frame(width: diameter, height: diameter)
    }
}
