// SPDX-License-Identifier: GPL-3.0-only
// UI for Custom Device Name, Lock Screen Footnote and the GestaltX
// MobileGestalt capability presets, with one shared Apply button.

import SwiftUI

struct DeviceTweaksView: View {
    @StateObject private var model = DeviceTweaksModel()
    @State private var confirmRestore = false
    @State private var showRespring = false

    var body: some View {
        Form {
            if model.loading {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Подготовка доступа к SystemGroup…")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
        .oceanSection()
            }

            modelNameSection
            if model.mgLoaded { spoofVersionSection }
            footnoteSection

            if model.mgLoaded {
                capabilitySections
            }

            if model.hasBackups {
                Section {
                    Button(role: .destructive) {
                        confirmRestore = true
                    } label: {
                        Label("Восстановить оригиналы", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(model.busy || model.loading)
                } header: {
                    Text("Бэкап")
                } footer: {
                    Text("Вернёт оригинальные значения MobileGestalt и SharedDeviceConfiguration.plist, сохранённые перед первым изменением. После восстановления нажми Respring или перезагрузи устройство.")
                }
        .oceanSection()
            }
        }
        .oceanScreen()
        .navigationTitle("Твики")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Применить") {
                    Task { await model.applyAll() }
                }
                .fontWeight(.semibold)
                .disabled(!model.canApply)
            }
        }
        .overlay {
            if model.busy {
                ProgressView(model.busyTitle.isEmpty ? "Выполняется…" : model.busyTitle)
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(12)
            }
        }
        .task { await model.load() }
        .confirmationDialog("Восстановить оригинальные значения?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Восстановить", role: .destructive) {
                Task { await model.restoreAll() }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Будут возвращены оригиналы MobileGestalt и SharedDeviceConfiguration.plist из бэкапа, созданного перед первым изменением.")
        }
        .alert("Твики", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil; model.alertOffersRespring = false } }
        )) {
            if model.alertOffersRespring {
                Button("Respring") {
                    model.alertMessage = nil
                    model.alertOffersRespring = false
                    showRespring = true
                }
            }
            Button("OK", role: .cancel) {
                model.alertMessage = nil
                model.alertOffersRespring = false
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
        .fullScreenCover(isPresented: $showRespring) {
            NeoSpringView()
        }
    }

    // MARK: - Sections

    private var modelNameSection: some View {
        Section {
            if model.loading && model.mgError == nil {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Подготовка доступа к MobileGestalt…")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } else if let error = model.mgError {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Нет доступа к MobileGestalt", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundColor(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                    Button("Повторить") {
                        Task { await model.load() }
                    }
                    .disabled(model.busy || model.loading)
                }
            } else {
                Toggle("Custom Device Name", isOn: $model.modelNameEnabled)
                    .disabled(model.busy)
                if model.modelNameEnabled {
                    TextField("Название модели", text: $model.modelNameText)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .disabled(model.busy)
                    if model.modelNameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Введите название модели.")
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            }
        } header: {
            Label("Название модели", systemImage: "iphone.gen3")
        } footer: {
            Text("Custom Device Name меняет ArtworkDeviceProductDescription в MobileGestalt (CacheExtra). После Apply нажми Respring; если не изменилось — полностью перезагрузи устройство. Подмена модели может влиять на Face ID и стабильность.")
        }
        .oceanSection()
    }

    private var spoofVersionSection: some View {
        Section {
            Toggle("Спуфить версию iOS", isOn: $model.spoofVersionEnabled)
                .disabled(model.busy)
            if model.spoofVersionEnabled {
                TextField("Версия iOS (например 18.6)", text: $model.spoofVersionText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(model.busy)
                TextField("Сборка (например 22G120)", text: $model.spoofBuildText)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .disabled(model.busy)
                if model.spoofVersionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || model.spoofBuildText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Введите версию iOS и сборку.")
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }
        } header: {
            Label("Spoof iOS (в настройках)", systemImage: "gear.badge")
        } footer: {
            Text("Меняет ProductVersion, BuildVersion и humanVersion в MobileGestalt. После Apply полностью выключи и включи устройство (не Respring) — в «Настройки → Основное → Об устройстве» появится подменённая версия. Это визуальный spoof: часть системных проверок и обновления могут видеть реальную версию. Оригинал сохраняется в бэкап и возвращается кнопкой «Восстановить оригиналы».")
        }
        .oceanSection()
    }

    private var footnoteSection: some View {
        Section {
            if model.loading && model.footnoteError == nil {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Подготовка доступа к ConfigurationProfiles…")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } else if let error = model.footnoteError {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Нет доступа к ConfigurationProfiles", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundColor(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                    Button("Повторить") {
                        Task { await model.load() }
                    }
                    .disabled(model.busy || model.loading)
                }
            } else {
                Toggle("Нижняя подпись", isOn: $model.footnoteEnabled)
                    .disabled(model.busy)
                if model.footnoteEnabled {
                    TextField("Текст подписи", text: $model.footnoteText)
                        .textInputAutocapitalization(.sentences)
                        .autocorrectionDisabled()
                        .disabled(model.busy)
                    if model.footnoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Введите текст подписи.")
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            }
        } header: {
            Label("Нижняя подпись (Footnote)", systemImage: "lock.rectangle")
        } footer: {
            Text("Пишет LockScreenFootnote в SharedDeviceConfiguration.plist. Выключенный переключатель удаляет подпись. После Apply нажми Respring; если подпись не появилась — полностью перезагрузи устройство.")
        }
        .oceanSection()
    }

    @ViewBuilder
    private var capabilitySections: some View {
        ForEach(MGCapability.Category.allCases) { category in
            let items = MGCapability.all.filter { $0.category == category }
            if !items.isEmpty {
                Section {
                    ForEach(items) { capability in
                        Toggle(isOn: Binding(
                            get: { model.capabilityStates[capability.id] ?? false },
                            set: { model.capabilityStates[capability.id] = $0 }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(capability.title)
                                    if capability.caution {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.caption2)
                                            .foregroundColor(.orange)
                                    }
                                }
                                Text(capability.detail)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .disabled(model.busy)
                    }
                } header: {
                    Text(category.rawValue)
                } footer: {
                    if category == .advanced || category == .ipad {
                        Text("Экспериментальные настройки. Перед применением сохраняется бэкап оригиналов.")
                    }
                }
        .oceanSection()
            }
        }
    }
}

// MARK: - Model

private struct DeviceTweaksLoadResult {
    var mg: DeviceMGState?
    var mgError: String?
    var footnote: DeviceFootnoteStore.State?
    var footnoteError: String?
}

private enum DeviceTweaksApplyResult {
    case success(DeviceMGState, DeviceFootnoteStore.State)
    case failure(String)
}

@MainActor
final class DeviceTweaksModel: ObservableObject {
    @Published var loading = true
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var alertMessage: String?
    @Published var alertOffersRespring = false
    @Published var hasBackups = false

    @Published var mgLoaded = false
    @Published var mgError: String?
    @Published var capabilityStates: [String: Bool] = [:]
    @Published var modelNameEnabled = false
    @Published var modelNameText = ""

    @Published var spoofVersionEnabled = false
    @Published var spoofVersionText = ""
    @Published var spoofBuildText = ""

    @Published var footnoteLoaded = false
    @Published var footnoteError: String?
    @Published var footnoteEnabled = false
    @Published var footnoteText = ""

    private var mgState: DeviceMGState?
    private var footnoteState: DeviceFootnoteStore.State?
    private var baselineCapabilities: [String: Bool] = [:]
    private var baselineModelNameEnabled = false
    private var baselineModelNameText = ""
    private var baselineSpoofVersionEnabled = false
    private var baselineSpoofVersionText = ""
    private var baselineSpoofBuildText = ""
    private var baselineFootnoteText = ""

    var validationMessage: String? {
        if modelNameEnabled && modelNameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Введите название модели."
        }
        if spoofVersionEnabled {
            let version = spoofVersionText.trimmingCharacters(in: .whitespacesAndNewlines)
            let build = spoofBuildText.trimmingCharacters(in: .whitespacesAndNewlines)
            if version.isEmpty || build.isEmpty {
                return "Введите версию iOS и сборку."
            }
        }
        if footnoteEnabled && footnoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Введите текст подписи."
        }
        return nil
    }

    private func customNameApplied(_ state: DeviceMGState) -> Bool {
        let key = "artwork:\(DeviceMGStore.artworkDescriptionKey)"
        guard let original = state.backup.entries[key] else { return false }
        return !plistSlotsEqual(state.currentSlot(for: key), original)
    }

    private func spoofVersionApplied(_ state: DeviceMGState) -> Bool {
        let versionKey = "extra:\(DeviceMGStore.productVersionKey)"
        let buildKey = "extra:\(DeviceMGStore.buildVersionKey)"
        let humanKey = "extra:\(DeviceMGStore.humanVersionKey)"
        for key in [versionKey, buildKey, humanKey] {
            if let original = state.backup.entries[key],
               !plistSlotsEqual(state.currentSlot(for: key), original) {
                return true
            }
        }
        return false
    }

    private func mgOperations() -> [MGOp] {
        guard let state = mgState else { return [] }
        var map: [String: MGOp] = [:]

        for capability in MGCapability.all {
            let desired = capabilityStates[capability.id] ?? false
            let base = baselineCapabilities[capability.id] ?? false
            guard desired != base else { continue }
            for key in capability.keys {
                let backupKey = "extra:\(key)"
                if desired {
                    map[backupKey] = MGOp(key: backupKey, value: capability.value(for: key))
                } else {
                    map[backupKey] = MGOp(key: backupKey, value: nil)
                }
            }
        }

        let trimmed = modelNameText.trimmingCharacters(in: .whitespacesAndNewlines)
        if modelNameEnabled != baselineModelNameEnabled {
            if modelNameEnabled {
                if !trimmed.isEmpty {
                    for key in DeviceMGStore.modelNameTargetKeys {
                        map[key] = MGOp(key: key, value: trimmed)
                    }
                }
            } else {
                for key in DeviceMGStore.modelNameTargetKeys {
                    if let original = state.backup.entries[key] {
                        map[key] = MGOp(key: key, value: original.first)
                    } else {
                        map[key] = MGOp(key: key, value: state.currentSlot(for: key).first)
                    }
                }
            }
        } else if modelNameEnabled && baselineModelNameEnabled &&
                    trimmed != baselineModelNameText.trimmingCharacters(in: .whitespacesAndNewlines) {
            if !trimmed.isEmpty {
                for key in DeviceMGStore.modelNameTargetKeys {
                    map[key] = MGOp(key: key, value: trimmed)
                }
            }
        }

        let version = spoofVersionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let build = spoofBuildText.trimmingCharacters(in: .whitespacesAndNewlines)
        func setVersionOverride() {
            let productKey = "extra:\(DeviceMGStore.productVersionKey)"
            let humanKey = "extra:\(DeviceMGStore.humanVersionKey)"
            let buildKey = "extra:\(DeviceMGStore.buildVersionKey)"
            map[productKey] = MGOp(key: productKey, value: version)
            map[humanKey] = MGOp(key: humanKey, value: version)
            map[buildKey] = MGOp(key: buildKey, value: build)
        }
        if spoofVersionEnabled != baselineSpoofVersionEnabled {
            if spoofVersionEnabled {
                if !version.isEmpty && !build.isEmpty { setVersionOverride() }
            } else {
                for key in [DeviceMGStore.productVersionKey, DeviceMGStore.humanVersionKey, DeviceMGStore.buildVersionKey] {
                    let targetKey = "extra:\(key)"
                    if let original = state.backup.entries[targetKey] {
                        map[targetKey] = MGOp(key: targetKey, value: original.first)
                    } else {
                        map[targetKey] = MGOp(key: targetKey, value: state.currentSlot(for: targetKey).first)
                    }
                }
            }
        } else if spoofVersionEnabled && baselineSpoofVersionEnabled &&
                    (version != baselineSpoofVersionText.trimmingCharacters(in: .whitespacesAndNewlines)
                     || build != baselineSpoofBuildText.trimmingCharacters(in: .whitespacesAndNewlines)) {
            if !version.isEmpty && !build.isEmpty { setVersionOverride() }
        }

        return map.values.filter { operation in
            let current = state.currentSlot(for: operation.key)
            let target = operation.value.map { [$0] } ?? []
            return !plistSlotsEqual(current, target)
        }
    }

    private var footnoteCurrentSlot: [Any] {
        guard let state = footnoteState else { return [] }
        return state.current.isEmpty ? [] : [state.current]
    }

    private var footnoteDesiredSlot: [Any] {
        let trimmed = footnoteText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !footnoteEnabled || trimmed.isEmpty { return [] }
        return [trimmed]
    }

    private var footnoteChangeNeeded: Bool {
        guard footnoteState != nil else { return false }
        if footnoteEnabled && footnoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        return !plistSlotsEqual(footnoteCurrentSlot, footnoteDesiredSlot)
    }

    var hasChanges: Bool {
        if validationMessage != nil { return false }
        return !mgOperations().isEmpty || footnoteChangeNeeded
    }

    var canApply: Bool {
        !busy && !loading && validationMessage == nil && hasChanges
    }

    func load() async {
        guard !busy else { return }
        loading = true
        let result: DeviceTweaksLoadResult = await Task.detached(priority: .userInitiated) {
            var out = DeviceTweaksLoadResult()
            do {
                out.mg = try DeviceMGStore.load()
            } catch {
                out.mgError = error.localizedDescription
            }
            do {
                out.footnote = try DeviceFootnoteStore.load()
            } catch {
                out.footnoteError = error.localizedDescription
            }
            return out
        }.value
        loading = false

        if let mg = result.mg {
            applyLoaded(mg: mg, footnote: nil)
            mgError = nil
        } else {
            mgLoaded = false
            mgState = nil
            mgError = result.mgError ?? "Не удалось прочитать MobileGestalt."
        }

        if let footnote = result.footnote {
            applyLoaded(mg: nil, footnote: footnote)
            footnoteError = nil
        } else {
            footnoteLoaded = false
            footnoteState = nil
            footnoteError = result.footnoteError ?? "Не удалось прочитать SharedDeviceConfiguration.plist."
        }
        refreshBackupFlag()
    }

    private func applyLoaded(mg: DeviceMGState?, footnote: DeviceFootnoteStore.State?) {
        if let mg {
            mgState = mg
            mgLoaded = true
            capabilityStates = mg.capabilityOn
            baselineCapabilities = mg.capabilityOn
            let appliedName = customNameApplied(mg)
            modelNameEnabled = appliedName
            baselineModelNameEnabled = appliedName
            modelNameText = mg.currentModelName
            baselineModelNameText = mg.currentModelName

            spoofVersionText = mg.extra[DeviceMGStore.productVersionKey] as? String ?? ""
            spoofBuildText = mg.extra[DeviceMGStore.buildVersionKey] as? String ?? ""
            let appliedSpoof = spoofVersionApplied(mg)
            spoofVersionEnabled = appliedSpoof
            baselineSpoofVersionEnabled = appliedSpoof
            baselineSpoofVersionText = spoofVersionText
            baselineSpoofBuildText = spoofBuildText
        }
        if let footnote {
            footnoteState = footnote
            footnoteLoaded = true
            let enabled = !footnote.current.isEmpty
            footnoteEnabled = enabled
            footnoteText = footnote.current
            baselineFootnoteText = footnote.current
        }
    }

    private func refreshBackupFlag() {
        hasBackups = (mgState?.hasBackup ?? false) || (footnoteState?.hasBackup ?? false)
    }

    func applyAll() async {
        guard !busy, !loading else { return }
        if let validation = validationMessage {
            alertMessage = validation
            alertOffersRespring = false
            return
        }
        guard canApply else { return }
        let operations = mgOperations()
        let shouldChangeFootnote = footnoteChangeNeeded
        let footnoteValue = footnoteEnabled
            ? footnoteText.trimmingCharacters(in: .whitespacesAndNewlines)
            : ""

        busy = true
        busyTitle = "Применение твиков…"
        let result: DeviceTweaksApplyResult = await Task.detached(priority: .userInitiated) {
            do {
                if !operations.isEmpty {
                    guard MCMAccess.acquireToken(for: DeviceMGStore.targetDir) else {
                        throw DeviceTweaksError.access(
                            "Не удалось получить MCM-токен для MobileGestalt.\n\(MCMAccess.statusDetail)"
                        )
                    }
                }
                if shouldChangeFootnote {
                    guard MCMAccess.acquireToken(for: DeviceFootnoteStore.targetDir) else {
                        throw DeviceTweaksError.access(
                            "Не удалось получить MCM-токен для ConfigurationProfiles.\n\(MCMAccess.statusDetail)"
                        )
                    }
                }

                let mgBefore = operations.isEmpty ? nil : try? DeviceMGStore.readRawData()
                let mgHadBackup = DeviceMGStore.hasBackup

                if !operations.isEmpty {
                    _ = try DeviceMGStore.apply(operations)
                }
                if shouldChangeFootnote {
                    do {
                        _ = try DeviceFootnoteStore.apply(footnoteValue)
                    } catch {
                        if let before = mgBefore {
                            try? DeviceMGStore.writeRawData(before)
                            if !mgHadBackup {
                                DeviceMGStore.discardBackup()
                            }
                        }
                        throw error
                    }
                }
                let mg = try DeviceMGStore.load()
                let footnote = try DeviceFootnoteStore.load()
                return .success(mg, footnote)
            } catch {
                return .failure(error.localizedDescription)
            }
        }.value

        busy = false
        busyTitle = ""
        switch result {
        case .success(let mg, let footnote):
            applyLoaded(mg: mg, footnote: footnote)
            mgError = nil
            footnoteError = nil
            refreshBackupFlag()
            alertMessage = "Применено. Нажми Respring; если изменения не появились — полностью перезагрузи устройство."
            alertOffersRespring = true
        case .failure(let message):
            alertMessage = "Ошибка применения: \(message)"
            alertOffersRespring = false
        }
    }

    func restoreAll() async {
        guard !busy, !loading else { return }
        let restoreMG = DeviceMGStore.hasBackup
        let restoreFootnote = DeviceFootnoteStore.hasBackup
        guard restoreMG || restoreFootnote else { return }

        busy = true
        busyTitle = "Восстановление оригиналов…"
        let result: DeviceTweaksApplyResult = await Task.detached(priority: .userInitiated) {
            do {
                if restoreMG {
                    guard MCMAccess.acquireToken(for: DeviceMGStore.targetDir) else {
                        throw DeviceTweaksError.access(
                            "Не удалось получить MCM-токен для MobileGestalt.\n\(MCMAccess.statusDetail)"
                        )
                    }
                }
                if restoreFootnote {
                    guard MCMAccess.acquireToken(for: DeviceFootnoteStore.targetDir) else {
                        throw DeviceTweaksError.access(
                            "Не удалось получить MCM-токен для ConfigurationProfiles.\n\(MCMAccess.statusDetail)"
                        )
                    }
                }
                if restoreMG { _ = try DeviceMGStore.restore() }
                if restoreFootnote { _ = try DeviceFootnoteStore.restore() }
                let mg = try DeviceMGStore.load()
                let footnote = try DeviceFootnoteStore.load()
                return .success(mg, footnote)
            } catch {
                return .failure(error.localizedDescription)
            }
        }.value

        busy = false
        busyTitle = ""
        switch result {
        case .success(let mg, let footnote):
            applyLoaded(mg: mg, footnote: footnote)
            mgError = nil
            footnoteError = nil
            refreshBackupFlag()
            alertMessage = "Оригиналы восстановлены. Нажми Respring или полностью перезагрузи устройство."
            alertOffersRespring = true
        case .failure(let message):
            alertMessage = "Ошибка восстановления: \(message)"
            alertOffersRespring = false
        }
    }
}
