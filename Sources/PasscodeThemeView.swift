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
            if !digits.isEmpty { keysSection; zoomSection }
            applySection
            if !lastResult.isEmpty { resultSection }
        }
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
            PasscodeLockPreview(images: digits, zoom: CGFloat(zoom))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        } header: {
            Text("Предпросмотр")
        } footer: {
            Text("Приблизительный вид экрана ввода пароля: выбранные картинки подставляются на место цифр с учётом масштаба. На реальном экране блокировки будут твои обои и размытие.")
        }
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
    }

    private var applySection: some View {
        Section {
            Button {
                confirmApply = true
            } label: {
                Label("Применить сразу", systemImage: "checkmark.circle")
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
            Text("«Применить сразу» заменит файлы TelephonyUI (оригиналы сохраняются в бэкап). «Конвертировать в .passthm» создаст архив с 0.png…9.png в Documents приложения — его можно установить/импортировать позже или поделиться. После применения нажми Respring или перезагрузи устройство.")
        }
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

private struct PasscodeLockPreview: View {
    let images: [Int: Data]
    var zoom: CGFloat = 1

    private let keySize: CGFloat = 70
    private let letters: [Int: String] =
        [2: "ABC", 3: "DEF", 4: "GHI", 5: "JKL", 6: "MNO", 7: "PQRS", 8: "TUV", 9: "WXYZ", 0: "+"]
    private var rows: [[Int]] { [[1, 2, 3], [4, 5, 6], [7, 8, 9], [-1, 0, -2]] }

    var body: some View {
        VStack(spacing: 0) {
            dynamicIsland
                .padding(.top, 12)

            Spacer(minLength: 20)

            Text("Введите код-пароль")
                .font(.title3)
                .foregroundStyle(.white)
            HStack(spacing: 20) {
                ForEach(0..<6, id: \.self) { _ in
                    Circle().strokeBorder(.white.opacity(0.95), lineWidth: 1.5)
                        .frame(width: 13, height: 13)
                }
            }
            .padding(.top, 16)

            Spacer(minLength: 26)

            VStack(spacing: 17) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 22) {
                        ForEach(row, id: \.self) { d in
                            if d < 0 {
                                Color.clear.frame(width: keySize, height: keySize)
                            } else {
                                keyView(d)
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 22)

            HStack {
                Text("Экстренный вызов")
                Spacer()
                Text("Отмена")
            }
            .font(.callout)
            .foregroundStyle(.white)
            .padding(.horizontal, 26)
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity)
        .background(previewWallpaper)
        .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 40, style: .continuous)
            .strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .frame(maxWidth: 300)
    }

    private var previewWallpaper: some View {
        LinearGradient(
            colors: [Color(red: 0.13, green: 0.16, blue: 0.24),
                     Color(red: 0.07, green: 0.09, blue: 0.15),
                     Color(red: 0.03, green: 0.04, blue: 0.08)],
            startPoint: .top, endPoint: .bottom)
    }

    private var dynamicIsland: some View {
        Capsule(style: .continuous)
            .fill(.black)
            .frame(width: 128, height: 34)
            .overlay(
                HStack {
                    Image(systemName: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(.white)
                    Spacer()
                    Image(systemName: "faceid")
                        .font(.body)
                        .foregroundStyle(.green)
                }
                .padding(.horizontal, 12)
            )
    }

    private var glassBubble: some View {
        Circle()
            .fill(.ultraThinMaterial)
            .overlay(Circle().fill(.white.opacity(0.05)))
            .overlay(
                Circle().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.9),
                                            .white.opacity(0.18),
                                            .white.opacity(0.4)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1.2)
            )
            .overlay(
                Ellipse()
                    .fill(.white.opacity(0.22))
                    .frame(width: keySize * 0.5, height: keySize * 0.28)
                    .blur(radius: 6)
                    .offset(y: -keySize * 0.22)
                    .blendMode(.plusLighter)
            )
            .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
    }

    @ViewBuilder private func keyView(_ d: Int) -> some View {
        glassBubble
            .overlay(
                Group {
                    if let data = images[d], let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .scaleEffect(zoom)
                            .padding(keySize * 0.06)
                    } else {
                        VStack(spacing: 1) {
                            Text(verbatim: String(d))
                                .font(.system(size: 32, weight: .regular, design: .rounded))
                                .foregroundStyle(.white)
                            if d != 0, let l = letters[d] {
                                Text(verbatim: l)
                                    .font(.system(size: 10, weight: .semibold))
                                    .tracking(1.5)
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                        }
                    }
                }
                .frame(width: keySize, height: keySize)
                .clipShape(Circle())
            )
            .frame(width: keySize, height: keySize)
    }
}
