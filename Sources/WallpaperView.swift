import SwiftUI
import UniformTypeIdentifiers

// MARK: - Staged .tendies imports

@MainActor
final class PosterImportsModel: ObservableObject {
    @Published private(set) var files: [URL] = []

    let directory: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        directory = docs.appendingPathComponent("SharkTweaks", isDirectory: true)
            .appendingPathComponent("PosterImports", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        files = urls.sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    func add(_ urls: [URL]) {
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let name = url.lastPathComponent
            guard !name.isEmpty else { continue }
            let dest = directory.appendingPathComponent(name)
            if url.standardizedFileURL != dest.standardizedFileURL {
                try? FileManager.default.removeItem(at: dest)
                try? FileManager.default.copyItem(at: url, to: dest)
            }
        }
        reload()
    }

    func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        reload()
    }

    func clear() {
        for file in files { try? FileManager.default.removeItem(at: file) }
        reload()
    }
}

// MARK: - Wallpaper catalog (Nugget-Wallpapers feed)

struct TendiesItem: Identifiable, Decodable, Hashable {
    let jsonID: Int
    let name: String
    let description: String?
    let url: String
    let preview: String
    let authors: String?
    let contest: String?
    var base: String = ""
    var source: String = "Custom"

    enum CodingKeys: String, CodingKey {
        case jsonID = "id", name, description, url, preview, authors, contest
    }

    var id: String { "\(source)#\(jsonID)" }

    private func resolve(_ value: String) -> URL? {
        if let direct = URL(string: value), direct.scheme != nil { return direct }
        let encoded = value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
        return URL(string: base + encoded)
    }

    var previewURL: URL? { resolve(preview) }
    var downloadURL: URL? { resolve(url) }

    var localFileName: String {
        let last = (url as NSString).lastPathComponent
        let safe = last.isEmpty ? "wallpaper.tendies" : last
        return source == "Apple" ? "Apple-\(safe)" : safe
    }
}

@MainActor
final class WallpaperCatalogModel: ObservableObject {
    @Published var items: [TendiesItem] = []
    @Published var loading = false
    @Published var errorMessage: String?
    @Published var downloading: Set<String> = []

    private let feeds = [
        "https://raw.githubusercontent.com/SerStars/Nugget-Wallpapers/main/wallpapers-custom.json",
        "https://raw.githubusercontent.com/SerStars/Nugget-Wallpapers/main/wallpapers-apple.json"
    ]

    func load() async {
        guard !loading else { return }
        loading = true
        errorMessage = nil
        var loaded: [TendiesItem] = []
        var lastError: Error?
        for feed in feeds {
            guard let url = URL(string: feed) else { continue }
            do {
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
                request.setValue("application/json", forHTTPHeaderField: "Accept")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
                    throw URLError(.badServerResponse)
                }
                let base = url.deletingLastPathComponent().absoluteString
                let source = url.lastPathComponent.lowercased().contains("apple") ? "Apple" : "Custom"
                let decoded = try JSONDecoder().decode([TendiesItem].self, from: data)
                loaded += decoded.map { item in
                    var copy = item
                    copy.base = base
                    copy.source = source
                    return copy
                }
            } catch {
                lastError = error
            }
        }
        loading = false
        var seen = Set<String>()
        items = loaded.filter { seen.insert($0.id).inserted }
        if items.isEmpty {
            errorMessage = lastError?.localizedDescription ?? "Не удалось загрузить каталог обоев."
        }
    }

    func download(_ item: TendiesItem, into imports: PosterImportsModel) async {
        guard !downloading.contains(item.id), let url = item.downloadURL else { return }
        downloading.insert(item.id)
        defer { downloading.remove(item.id) }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
                throw URLError(.badServerResponse)
            }
            try FileManager.default.createDirectory(at: imports.directory, withIntermediateDirectories: true)
            let dest = imports.directory.appendingPathComponent(item.localFileName)
            try data.write(to: dest, options: .atomic)
            imports.reload()
        } catch {
            errorMessage = "Ошибка загрузки \(item.name): \(error.localizedDescription)"
        }
    }
}

struct WallpaperCatalogView: View {
    @ObservedObject var imports: PosterImportsModel
    let installed: [PosterStore.InstalledWallpaper]
    @StateObject private var model = WallpaperCatalogModel()
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [TendiesItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return model.items }
        return model.items.filter {
            $0.name.lowercased().contains(q) ||
            ($0.authors ?? "").lowercased().contains(q) ||
            ($0.description ?? "").lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.loading && model.items.isEmpty {
                    ProgressView("Загрузка каталога…")
                } else if let error = model.errorMessage, model.items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundColor(.secondary)
                        Text(error).font(.footnote).foregroundColor(.secondary).multilineTextAlignment(.center)
                        Button("Повторить") { Task { await model.load() } }
                    }
                    .padding()
                } else {
                    List {
                        if let error = model.errorMessage {
                            Section { Text(error).font(.footnote).foregroundColor(.red) }
                        }
                        Section {
                            ForEach(filtered) { item in
                                HStack(spacing: 12) {
                                    AsyncImage(url: item.previewURL) { phase in
                                        if let image = phase.image {
                                            image.resizable().scaledToFill()
                                        } else {
                                            Rectangle().fill(Color(.tertiarySystemFill))
                                                .overlay(Image(systemName: "photo").foregroundColor(.secondary))
                                        }
                                    }
                                    .frame(width: 54, height: 96)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.name).font(.headline).lineLimit(2)
                                        if let authors = item.authors, !authors.isEmpty {
                                            Text(authors).font(.caption).foregroundColor(.secondary).lineLimit(1)
                                        }
                                        if let contest = item.contest, !contest.isEmpty {
                                            Text(contest).font(.caption2).foregroundColor(.orange).lineLimit(1)
                                        }
                                        Text(item.source == "Apple" ? "Apple" : "Community")
                                            .font(.caption2).foregroundColor(.secondary)
                                    }
                                    Spacer(minLength: 4)
                                    if isInstalled(item) {
                                        VStack(spacing: 3) {
                                            Image(systemName: "checkmark.seal.fill")
                                                .font(.title2)
                                                .foregroundColor(.green)
                                            Text("Установлено")
                                                .font(.caption2)
                                                .foregroundColor(.green)
                                        }
                                    } else if isDownloaded(item) {
                                        VStack(spacing: 3) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.title2)
                                                .foregroundColor(.green)
                                            Text("Скачано")
                                                .font(.caption2)
                                                .foregroundColor(.green)
                                        }
                                    } else {
                                        Button {
                                            Task { await model.download(item, into: imports) }
                                        } label: {
                                            if model.downloading.contains(item.id) {
                                                ProgressView()
                                            } else {
                                                Image(systemName: "arrow.down.circle.fill").font(.title2)
                                            }
                                        }
                                        .buttonStyle(.borderless)
                                        .disabled(model.downloading.contains(item.id))
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        } footer: {
                            Text("Нажми на стрелку, чтобы скачать .tendies в список «Готово к применению». Потом вернись и нажми «Применить обои».")
                        }
                    }
                    .searchable(text: $query, prompt: "Поиск обоев")
                    .refreshable { await model.load() }
                }
            }
            .navigationTitle("Каталог обоев")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .task { if model.items.isEmpty { await model.load() } }
        }
    }

    private func isDownloaded(_ item: TendiesItem) -> Bool {
        imports.files.contains { $0.lastPathComponent == item.localFileName }
    }

    private func isInstalled(_ item: TendiesItem) -> Bool {
        let pack = (item.localFileName as NSString).deletingPathExtension
        return installed.contains { $0.name == pack || $0.name.hasPrefix(pack + " (") }
    }
}

// MARK: - Wallpaper screen

private struct WallpaperFeedback {
    let title: String
    let message: String
    var offersOpen: Bool = false
}

struct WallpaperView: View {
    @StateObject private var imports = PosterImportsModel()
    @State private var installed: [PosterStore.InstalledWallpaper] = []
    @State private var busy = false
    @State private var busyTitle = ""
    @State private var showImporter = false
    @State private var showCatalog = false
    @State private var confirmRemoveAll = false
    @State private var feedback: WallpaperFeedback?

    var body: some View {
        Form {
            Section {
                Button {
                    showImporter = true
                } label: {
                    Label("Импортировать .tendies", systemImage: "square.and.arrow.down")
                }
                .disabled(busy)

                Button {
                    showCatalog = true
                } label: {
                    Label("Каталог обоев (Nugget-Wallpapers)", systemImage: "square.grid.2x2")
                }
                .disabled(busy)
            } header: {
                Text("Анимированные обои")
            } footer: {
                Text("Файлы .tendies — это пакеты анимированных обоев для PosterBoard. Можно импортировать свои файлы из Файлов или скачать из каталога.")
            }

            Section {
                if imports.files.isEmpty {
                    Text("Ничего не добавлено. Импортируй .tendies или скачай из каталога.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(imports.files, id: \.self) { url in
                        HStack {
                            Image(systemName: "doc.zipper").foregroundColor(.secondary)
                            Text(url.lastPathComponent).lineLimit(1)
                            Spacer()
                            Button(role: .destructive) {
                                imports.remove(url)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .disabled(busy)
                        }
                    }
                }

                Button {
                    applyImports()
                } label: {
                    HStack(spacing: 8) {
                        if busy { ProgressView() }
                        Label("Применить обои", systemImage: "wand.and.stars")
                    }
                }
                .disabled(busy || imports.files.isEmpty)

                if imports.files.count > 1 {
                    Button(role: .destructive) {
                        imports.clear()
                    } label: {
                        Label("Очистить список", systemImage: "trash")
                    }
                    .disabled(busy)
                }
            } header: {
                Text("Готово к применению (\(imports.files.count))")
            } footer: {
                Text("Рекомендуется применять не больше 5 пакетов за раз. После применения открой приложение «Постеры»/выбор обоев (PosterBoard), выбери новую оболочку; если её нет — закрой PosterBoard из свитчера приложений и открой заново.")
            }

            Section {
                if installed.isEmpty {
                    Text("Установленных через SharkTweaks обоев пока нет.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(installed) { item in
                        HStack {
                            Image(systemName: "photo.on.rectangle.angled").foregroundColor(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).lineLimit(1)
                                Text(item.date, style: .date).font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                removeInstalled(item)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .disabled(busy)
                        }
                    }
                    Button(role: .destructive) {
                        confirmRemoveAll = true
                    } label: {
                        Label("Удалить все установленные", systemImage: "trash")
                    }
                    .disabled(busy)
                }
            } header: {
                Text("Установленные обои")
            } footer: {
                Text("Удаляются только обои, установленные через SharkTweaks (по списку установленных). Системные и установленные другими приложениями не затрагиваются.")
            }
            Section {
                Button {
                    sendClockDiagnostics()
                } label: {
                    Label("Диагностика часов PosterBoard (временно)", systemImage: "clock")
                }
                .disabled(busy)
            } footer: {
                Text("Отправляет файлы titleStyleConfiguration.plist текущих постеров на локальный сервер для исследования.")
            }
        }
        .navigationTitle("Анимированные обои")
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
        .onAppear {
            imports.reload()
            installed = PosterStore.installedWallpapers()
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                imports.add(urls)
            }
        }
        .sheet(isPresented: $showCatalog) {
            WallpaperCatalogView(imports: imports, installed: installed)
        }
        .confirmationDialog("Удалить все установленные через SharkTweaks обои?", isPresented: $confirmRemoveAll, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { removeAllInstalled() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("После удаления открой PosterBoard и закрой его из свитчера приложений.")
        }
        .alert(feedback?.title ?? "", isPresented: Binding(get: { feedback != nil }, set: { if !$0 { feedback = nil } })) {
            if feedback?.offersOpen == true {
                Button("Открыть PosterBoard") {
                    feedback = nil
                    _ = hd_open_app("com.apple.PosterBoard")
                }
            }
            Button("OK", role: .cancel) { feedback = nil }
        } message: {
            Text(feedback?.message ?? "")
        }
    }


    private func sendClockDiagnostics() {
        busy = true
        busyTitle = "Сбор диагностики PosterBoard…"
        Task.detached(priority: .userInitiated) {
            let outcome = await PosterClockDiagnostics.upload()
            await MainActor.run {
                busy = false
                feedback = WallpaperFeedback(title: "Диагностика", message: outcome)
            }
        }
    }

    private func applyImports() {
        guard !busy, !imports.files.isEmpty else { return }
        let urls = imports.files
        busy = true
        busyTitle = "Применение обоев…"
        Task.detached(priority: .userInitiated) {
            var logs: [String] = []
            let result: Result<(PosterStore.Report, [String]), Error>
            do {
                let report = try PosterStore.apply(at: urls) { line in
                    logs.append(line)
                }
                result = .success((report, logs))
            } catch {
                result = .failure(error)
            }
            await MainActor.run {
                busy = false
                switch result {
                case .success(let (report, logs)):
                    installed = PosterStore.installedWallpapers()
                    imports.clear()
                    feedback = WallpaperFeedback(
                        title: "Готово",
                        message: "Применено дескрипторов: \(report.written)."
                            + (logs.isEmpty ? "" : "\n\n" + logs.suffix(4).joined(separator: "\n"))
                            + "\n\nНажми «Открыть PosterBoard» или открой его вручную. После открытия закрой его из свитчера приложений, чтобы обои появились в списке.",
                        offersOpen: true
                    )
                case .failure(let error):
                    installed = PosterStore.installedWallpapers()
                    feedback = WallpaperFeedback(
                        title: "Ошибка",
                        message: error.localizedDescription + (logs.isEmpty ? "" : "\n\n" + logs.suffix(4).joined(separator: "\n"))
                    )
                }
            }
        }
    }

    private func removeInstalled(_ item: PosterStore.InstalledWallpaper) {
        guard !busy else { return }
        busy = true
        busyTitle = "Удаление обоев…"
        Task.detached(priority: .userInitiated) {
            let result: Result<Void, Error>
            do {
                try PosterStore.remove(item)
                result = .success(())
            } catch {
                result = .failure(error)
            }
            await MainActor.run {
                busy = false
                installed = PosterStore.installedWallpapers()
                switch result {
                case .success:
                    feedback = WallpaperFeedback(title: "Удалено", message: "Обои «\(item.name)» удалены. Открой PosterBoard и закрой его из свитчера приложений.", offersOpen: true)
                case .failure(let error):
                    feedback = WallpaperFeedback(title: "Ошибка", message: error.localizedDescription)
                }
            }
        }
    }

    private func removeAllInstalled() {
        guard !busy else { return }
        busy = true
        busyTitle = "Удаление всех обоев…"
        Task.detached(priority: .userInitiated) {
            let result: Result<Void, Error>
            do {
                try PosterStore.removeAllInstalled()
                result = .success(())
            } catch {
                result = .failure(error)
            }
            await MainActor.run {
                busy = false
                installed = PosterStore.installedWallpapers()
                switch result {
                case .success:
                    feedback = WallpaperFeedback(title: "Удалено", message: "Установленные через SharkTweaks обои удалены. Открой PosterBoard и закрой его из свитчера приложений.", offersOpen: true)
                case .failure(let error):
                    feedback = WallpaperFeedback(title: "Ошибка", message: error.localizedDescription)
                }
            }
        }
    }
}


enum PosterClockDiagnostics {
    static func upload() async -> String {
        do {
            let container = try PosterStore.findContainer()
            let store = container.appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore", isDirectory: true)
            _ = PosterAccess.grant(store.path)
            let fm = FileManager.default
            var entries: [[String: Any]] = []
            if let en = fm.enumerator(at: store, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: []) {
                var count = 0
                for case let url as URL in en {
                    count += 1
                    if count > 6000 { break }
                    _ = PosterAccess.grant(url.path)
                    let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                    guard vals?.isRegularFile == true else { continue }
                    let rel = url.path.replacingOccurrences(of: container.path, with: "")
                    let size = vals?.fileSize ?? 0
                    let low = rel.lowercased()
                    let skipAsset = low.contains(".ca/") || low.contains(".wallpaper/") && !low.hasSuffix(".plist")
                    if skipAsset { continue }
                    let interesting = low.contains("titlestyle") || low.contains("role.identifier") || low.contains("descriptor.identifier") || low.contains("providerinfo") || low.contains("configuration") || low.contains("metadata")
                    var item: [String: Any] = ["path": rel, "size": size]
                    if interesting && size > 0 && size < 300_000,
                       let data = try? Data(contentsOf: url) {
                        item["base64"] = data.base64EncodedString()
                    }
                    entries.append(item)
                }
            }
            let rootListing = (try? fm.contentsOfDirectory(atPath: store.path)) ?? []
            let payload: [String: Any] = [
                "container": container.path,
                "storeListing": rootListing,
                "entries": entries
            ]
            let json = try JSONSerialization.data(withJSONObject: payload, options: [])
            let boundary = "----SharkPosterDiag\(UUID().uuidString)"
            var body = Data()
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"file\"; filename=\"poster_clock_diag.json\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: application/json\r\n\r\n".data(using: .utf8)!)
            body.append(json)
            body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
            var req = URLRequest(url: URL(string: "http://192.168.100.4:8765/upload")!)
            req.httpMethod = "POST"
            req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            let (_, response) = try await URLSession.shared.upload(for: req, from: body)
            if let http = response as? HTTPURLResponse, 200..<400 ~= http.statusCode {
                return "Отправлено файлов: \(entries.count) (интересных с данными: \(entries.filter { $0["base64"] != nil }.count))."
            }
            return "Сервер ответил ошибкой."
        } catch {
            return "Ошибка диагностики: \(error.localizedDescription)"
        }
    }
}
