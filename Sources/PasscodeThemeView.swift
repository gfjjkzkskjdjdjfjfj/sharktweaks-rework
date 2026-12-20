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
    @State private var pickingDigit: Int?
    @State private var photoItem: PhotosPickerItem?

    @State private var confirmApply = false
    @State private var confirmRestore = false
    @State private var feedback: PasscodeFeedback?
    @State private var showRespring = false
    @State private var showDiagnostics = false
    @State private var lastResult = ""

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
        .photosPicker(
            isPresented: Binding(get: { pickingDigit != nil }, set: { if !$0 { pickingDigit = nil } }),
            selection: $photoItem,
            matching: .images
        )
        .onChange(of: photoItem) { _, item in
            guard let item = item, let digit = pickingDigit else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    await MainActor.run {
                        photoItem = nil
                        pickingDigit = nil
                        do {
                            digits[digit] = try ThemeImages.thumbnail(data)
                            themeName = ""
                        } catch {
                            feedback = PasscodeFeedback(title: "Ошибка", message: "Не удалось использовать изображение.\n\(PasscodeThemeErrorText.message(error))", offersRespring: false)
                        }
                    }
                } else {
                    await MainActor.run {
                        photoItem = nil
                        pickingDigit = nil
                        feedback = PasscodeFeedback(title: "Ошибка", message: "Не удалось прочитать изображение.", offersRespring: false)
                    }
                }
            }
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
            Text("Архив должен содержать по одному изображению для каждой цифры 0–9 (например 0.png … 9.png или en-0-….png). Также можно нажать на цифру и выбрать картинку из Фото.")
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
            } label: {
                Label("Убрать все клавиши", systemImage: "xmark.circle")
            }
        } header: {
            Text("Клавиши (\(digits.count)/10)")
        } footer: {
            Text("Нажми на цифру, чтобы выбрать или заменить её изображение из Фото. Для применения нужны все 10.")
        }
    }

    private func keyCell(_ digit: Int) -> some View {
        Button {
            pickingDigit = digit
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
                Label("Применить тему", systemImage: "checkmark.circle")
            }
            .disabled(!canApply)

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
            Text("Перед применением оригинальные изображения сохраняются в бэкап. Восстановление вернёт их. После применения нажми Respring или перезагрузи устройство.")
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
