// SPDX-License-Identifier: GPL-3.0-only
// UI for Custom Device Name (MobileGestalt) and Lock Screen Footnote
// (SharedDeviceConfiguration.plist).

import SwiftUI

struct DeviceTweaksView: View {
    @StateObject private var model = DeviceTweaksModel()
    @State private var confirmRestoreModel = false
    @State private var confirmRestoreFootnote = false
    @State private var showRespring = false

    var body: some View {
        Form {
            modelNameSection
            footnoteSection
        }
        .navigationTitle("Твики")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.busy {
                ProgressView(model.busyTitle.isEmpty ? "Выполняется…" : model.busyTitle)
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(12)
            }
        }
        .task { await model.load() }
        .confirmationDialog("Восстановить оригинальное название модели?", isPresented: $confirmRestoreModel, titleVisibility: .visible) {
            Button("Восстановить", role: .destructive) {
                Task { await model.restoreModelName() }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Вернёт исходное значение ArtworkDeviceProductDescription из бэкапа. После этого понадобится Respring или перезагрузка.")
        }
        .confirmationDialog("Восстановить оригинальную подпись?", isPresented: $confirmRestoreFootnote, titleVisibility: .visible) {
            Button("Восстановить", role: .destructive) {
                Task { await model.restoreFootnote() }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Вернёт SharedDeviceConfiguration.plist из бэкапа (или удалит файл, если его не было до первого изменения).")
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
            if model.loading && model.modelError == nil {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Подготовка доступа к MobileGestalt…")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } else if let error = model.modelError {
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
                VStack(alignment: .leading, spacing: 4) {
                    Text("Сейчас: \(model.modelCurrent.isEmpty ? "—" : model.modelCurrent)")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    if model.modelHasBackup {
                        Text("Оригинал: \(model.modelOriginal ?? "—")")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
                TextField("Название модели", text: $model.modelName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .disabled(model.busy)
                Button {
                    Task { await model.applyModelName() }
                } label: {
                    Label("Применить", systemImage: "checkmark.circle")
                }
                .disabled(model.busy || model.modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.modelName == model.modelCurrent)
                if model.modelHasBackup {
                    Button(role: .destructive) {
                        confirmRestoreModel = true
                    } label: {
                        Label("Восстановить оригинал", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(model.busy)
                }
            }
        } header: {
            Label("Custom Device Name", systemImage: "iphone.gen3")
        } footer: {
            Text("Меняет ArtworkDeviceProductDescription в MobileGestalt (CacheExtra) — название модели в «Об устройстве». После Apply нажми Respring; если не изменилось — полностью перезагрузи устройство. Подмена модели может влиять на Face ID и стабильность; оригинал сохраняется в бэкап.")
        }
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
                TextField("Текст подписи", text: $model.footnote)
                    .textInputAutocapitalization(.sentences)
                    .autocorrectionDisabled()
                    .disabled(model.busy)
                Text("Пустое поле удалит подпись с экрана блокировки.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Button {
                    Task { await model.applyFootnote() }
                } label: {
                    Label("Применить", systemImage: "checkmark.circle")
                }
                .disabled(model.busy || model.footnote == model.footnoteCurrent)
                if model.footnoteHasBackup {
                    Button(role: .destructive) {
                        confirmRestoreFootnote = true
                    } label: {
                        Label("Восстановить оригинал", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(model.busy)
                }
            }
        } header: {
            Label("Нижняя подпись (Footnote)", systemImage: "lock.rectangle")
        } footer: {
            Text("Пишет LockScreenFootnote в SharedDeviceConfiguration.plist (SystemGroup configurationprofiles). После Apply нажми Respring; если подпись не появилась — полностью перезагрузи устройство. На MDM/supervised-устройствах используй с осторожностью.")
        }
    }
}

// MARK: - Model

private struct DeviceTweaksSnapshot {
    var model: DeviceModelNameStore.State?
    var modelError: String?
    var footnote: DeviceFootnoteStore.State?
    var footnoteError: String?
}

@MainActor
final class DeviceTweaksModel: ObservableObject {
    @Published var loading = true
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var alertMessage: String?
    @Published var alertOffersRespring = false

    @Published var modelName = ""
    @Published var modelCurrent = ""
    @Published var modelOriginal: String?
    @Published var modelHasBackup = false
    @Published var modelError: String?

    @Published var footnote = ""
    @Published var footnoteCurrent = ""
    @Published var footnoteHasBackup = false
    @Published var footnoteError: String?

    func load() async {
        guard !busy else { return }
        loading = true
        let snapshot: DeviceTweaksSnapshot = await Task.detached(priority: .userInitiated) {
            var result = DeviceTweaksSnapshot()
            do {
                result.model = try DeviceModelNameStore.load()
            } catch {
                result.modelError = error.localizedDescription
            }
            do {
                result.footnote = try DeviceFootnoteStore.load()
            } catch {
                result.footnoteError = error.localizedDescription
            }
            return result
        }.value
        loading = false
        if let state = snapshot.model {
            modelCurrent = state.current
            modelName = state.current
            modelOriginal = state.original
            modelHasBackup = state.hasBackup
            modelError = nil
        } else {
            modelError = snapshot.modelError ?? "Не удалось прочитать MobileGestalt."
        }
        if let state = snapshot.footnote {
            footnoteCurrent = state.current
            footnote = state.current
            footnoteHasBackup = state.hasBackup
            footnoteError = nil
        } else {
            footnoteError = snapshot.footnoteError ?? "Не удалось прочитать SharedDeviceConfiguration.plist."
        }
    }

    func applyModelName() async {
        guard !busy, !loading else { return }
        let value = modelName
        busy = true
        busyTitle = "Запись MobileGestalt…"
        let box: (state: DeviceModelNameStore.State?, error: Error?) = await Task.detached(priority: .userInitiated) {
            do {
                return (try DeviceModelNameStore.apply(value), nil)
            } catch {
                return (nil, error)
            }
        }.value
        busy = false
        busyTitle = ""
        if let state = box.state {
            modelCurrent = state.current
            modelName = state.current
            modelOriginal = state.original
            modelHasBackup = state.hasBackup
            modelError = nil
            alertMessage = "Название модели сохранено: \(state.current).\n\nНажми Respring; если в «Настройки → Основное → Об устройстве» ничего не изменилось — полностью перезагрузи устройство."
            alertOffersRespring = true
        } else {
            alertMessage = "Ошибка применения: \(box.error?.localizedDescription ?? "неизвестная ошибка")"
            alertOffersRespring = false
        }
    }

    func restoreModelName() async {
        guard !busy, !loading else { return }
        busy = true
        busyTitle = "Восстановление названия модели…"
        let box: (state: DeviceModelNameStore.State?, error: Error?) = await Task.detached(priority: .userInitiated) {
            do {
                return (try DeviceModelNameStore.restore(), nil)
            } catch {
                return (nil, error)
            }
        }.value
        busy = false
        busyTitle = ""
        if let state = box.state {
            modelCurrent = state.current
            modelName = state.current
            modelOriginal = state.original
            modelHasBackup = state.hasBackup
            modelError = nil
            alertMessage = "Оригинальное название модели восстановлено.\n\nНажми Respring или полностью перезагрузи устройство."
            alertOffersRespring = true
        } else {
            alertMessage = "Ошибка восстановления: \(box.error?.localizedDescription ?? "неизвестная ошибка")"
            alertOffersRespring = false
        }
    }

    func applyFootnote() async {
        guard !busy, !loading else { return }
        let value = footnote
        busy = true
        busyTitle = "Запись SharedDeviceConfiguration…"
        let box: (state: DeviceFootnoteStore.State?, error: Error?) = await Task.detached(priority: .userInitiated) {
            do {
                return (try DeviceFootnoteStore.apply(value), nil)
            } catch {
                return (nil, error)
            }
        }.value
        busy = false
        busyTitle = ""
        if let state = box.state {
            footnoteCurrent = state.current
            footnote = state.current
            footnoteHasBackup = state.hasBackup
            footnoteError = nil
            alertMessage = (state.current.isEmpty ? "Подпись удалена." : "Подпись сохранена.")
                + "\n\nНажми Respring; если подпись не появилась — полностью перезагрузи устройство."
            alertOffersRespring = true
        } else {
            alertMessage = "Ошибка применения: \(box.error?.localizedDescription ?? "неизвестная ошибка")"
            alertOffersRespring = false
        }
    }

    func restoreFootnote() async {
        guard !busy, !loading else { return }
        busy = true
        busyTitle = "Восстановление SharedDeviceConfiguration…"
        let box: (state: DeviceFootnoteStore.State?, error: Error?) = await Task.detached(priority: .userInitiated) {
            do {
                return (try DeviceFootnoteStore.restore(), nil)
            } catch {
                return (nil, error)
            }
        }.value
        busy = false
        busyTitle = ""
        if let state = box.state {
            footnoteCurrent = state.current
            footnote = state.current
            footnoteHasBackup = state.hasBackup
            footnoteError = nil
            alertMessage = "Оригинальная подпись восстановлена.\n\nНажми Respring или полностью перезагрузи устройство."
            alertOffersRespring = true
        } else {
            alertMessage = "Ошибка восстановления: \(box.error?.localizedDescription ?? "неизвестная ошибка")"
            alertOffersRespring = false
        }
    }
}
