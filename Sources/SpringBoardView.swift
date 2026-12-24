// SPDX-License-Identifier: GPL-3.0-only
// System Tweaks / preference catalog UI, adapted from Mikasa-san/Samae
// (GPL-3.0) for SharkTweaksRework.

import SwiftUI
import UIKit

struct SpringBoardCatalogView: View {
    let domains: Set<PlistDomain>
    let title: String
    var hiddenGroups: Set<String> = []
    var onlyGroups: Set<String>? = nil

    @StateObject private var model = SpringBoardModel()
    @State private var expanded: Set<String> = []
    @State private var showRespring = false

    var body: some View {
        Form {
            Section {
                Text("Не все ключи гарантированно работают — многие добавлены на случай, если они сработают на твоём устройстве или версии iOS.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        .oceanSection()

            ForEach(groups, id: \.self) { group in
                Section {
                    DisclosureGroup(isExpanded: expandedBinding(for: group)) {
                        ForEach(SBCatalog.tweaks(in: group, domains: domains)) { tweak in
                            tweakRow(tweak)
                        }
                        if group == "Liquid Glass" {
                            Text("Большинство ключей Liquid Glass могут не действовать и оставлены на случай, если сработают на некоторых сборках.")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                        if group == "Experimental" {
                            Text("Эти ключи из iOS 27.3. Они доступны для проверки, но могут не действовать на более ранних версиях.")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                        if group == "Control Center" {
                            Text("Экспериментально — значения раскладки иконок Пункта управления могут не действовать. Включи, настрой, нажми «Применить» и полностью перезагрузи устройство.")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                        if group == "Demo Mode" {
                            Text("Опасно — флаги демо-режима Apple Store. Могут заблокировать экран «Домой», Пункт управления и удалить веб-клипы после перезагрузки. Включай только если понимаешь, что делаешь. Чтобы отменить: выключи все ключи Demo Mode, нажми «Применить» и полностью перезагрузи устройство.")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    } label: {
                        Label(groupTitle(group), systemImage: icon(for: group))
                            .font(.headline)
                    }
                }
        .oceanSection()
            }

            Section {
                Button {
                    openReduceMotionSettings()
                } label: {
                    Label("Открыть настройки «Уменьшение движения»", systemImage: "arrow.up.forward.app")
                }
            } footer: {
                Text("Если твик не сработал после Apply: примени его, открой «Уменьшение движения», включи и выключи его, затем перезагрузи устройство.")
            }
        .oceanSection()

            if model.hasBackup(for: domains) {
                Section {
                    Button(role: .destructive) {
                        Task { await model.restoreOriginal(domains: domains) }
                    } label: {
                        Label("Восстановить оригинальные настройки", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(model.busy)
                }
        .oceanSection()
            }
        }
        .oceanScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Применить") {
                    Task { await model.apply(domains: domains) }
                }
                .fontWeight(.semibold)
                .disabled(model.busy || !model.isDirty(for: domains))
            }
        }
        .task { await model.load() }
        .overlay {
            if model.busy {
                ProgressView(model.busyTitle.isEmpty ? "Выполняется…" : model.busyTitle)
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(12)
            }
        }
        .alert("Системные настройки", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil; model.suggestRespring = false } }
        )) {
            if model.suggestRespring {
                Button("Respring") {
                    model.alertMessage = nil
                    model.suggestRespring = false
                    showRespring = true
                }
                Button("OK", role: .cancel) {
                    model.alertMessage = nil
                    model.suggestRespring = false
                }
            } else {
                Button("OK", role: .cancel) {
                    model.alertMessage = nil
                    model.suggestRespring = false
                }
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
        .fullScreenCover(isPresented: $showRespring) {
            NeoSpringView()
        }
    }

    private var groups: [String] {
        SBCatalog.availableGroups(for: domains).filter { group in
            !hiddenGroups.contains(group) && (onlyGroups?.contains(group) ?? true)
        }
    }

    @ViewBuilder
    private func tweakRow(_ tweak: SBTweak) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if tweak.textField {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L(tweak.titleKey))
                    Text(L(tweak.detailKey))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if let options = tweak.stringOptions {
                        Picker(L(tweak.titleKey), selection: textBinding(for: tweak.key)) {
                            ForEach(options, id: \.self) { opt in
                                Text(L(opt.capitalized)).tag(opt)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    } else {
                        TextField(L(tweak.placeholderKey ?? "Value"), text: textBinding(for: tweak.key))
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled(true)
                            .textInputAutocapitalization(.words)
                    }
                }
            } else if tweak.explicitTriState {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L(tweak.titleKey))
                        Text(L(tweak.detailKey))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                    let state = model.explicitState[tweak.key] ?? "unset"
                    Button {
                        model.explicitState[tweak.key] =
                            state == "unset" ? "true" : (state == "true" ? "false" : "unset")
                    } label: {
                        Text(verbatim: state == "unset" ? "—" : state)
                            .font(.caption.monospaced().weight(.semibold))
                            .frame(minWidth: 52)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(state == "true" ? .green : (state == "false" ? .red : .secondary))
                    .fixedSize()
                }
            } else {
                Toggle(isOn: binding(for: tweak.key)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L(tweak.titleKey))
                        Text(L(tweak.detailKey))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        if tweak.internalOnly {
                            Text("iOS 27 ограничивает этот ключ внутренними сборками; обычные сборки могут его игнорировать.")
                                .font(.caption2)
                                .foregroundColor(.orange)
                        }
                        if tweak.domain == .springboard && !SBCatalog.springboardDomainWritable {
                            Text("iOS 27 может игнорировать запись в SpringBoard из песочницы — проверь, сохранилось ли значение.")
                                .font(.caption2)
                                .foregroundColor(.orange)
                        }
                    }
                }
            }
            if let spec = tweak.slider, model.state[tweak.key] == true {
                HStack {
                    Slider(value: sliderBinding(for: tweak.key, spec: spec),
                           in: spec.minValue...spec.maxValue, step: spec.step)
                    Text(spec.isFloat
                         ? String(format: "%.2f", model.sliderValues[tweak.key] ?? spec.defaultValue)
                             + (spec.unitKey.isEmpty ? "" : " " + L(spec.unitKey))
                         : "\(Int((model.sliderValues[tweak.key] ?? spec.defaultValue).rounded())) \(L(spec.unitKey))")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                        .frame(width: 64, alignment: .trailing)
                }
            }
        }
    }

    private func textBinding(for key: String) -> Binding<String> {
        Binding(
            get: { model.textValues[key] ?? "" },
            set: { model.textValues[key] = $0 }
        )
    }

    private func expandedBinding(for group: String) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(group) },
            set: { if $0 { expanded.insert(group) } else { expanded.remove(group) } }
        )
    }

    private func binding(for key: String) -> Binding<Bool> {
        Binding(
            get: { model.state[key] ?? false },
            set: { model.state[key] = $0 }
        )
    }

    private func sliderBinding(for key: String, spec: SBSliderSpec) -> Binding<Double> {
        Binding(
            get: { model.sliderValues[key] ?? spec.defaultValue },
            set: { model.sliderValues[key] = $0 }
        )
    }

    private func groupTitle(_ group: String) -> String {
        switch group {
        case "Dynamic Island": return "Dynamic Island"
        case "Lock Screen": return "Экран блокировки"
        case "Power": return "Питание"
        case "Date & Time": return "Дата и время"
        case "Status Bar": return "Статус-бар"
        case "Control Center": return "Пункт управления"
        case "AirDrop": return "AirDrop"
        case "Writing Direction": return "Направление текста"
        case "Liquid Glass": return "Liquid Glass"
        case "Animations": return "Анимации"
        case "Experimental": return "Экспериментально"
        case "Gestures": return "Жесты"
        case "Diagnostics": return "Диагностика"
        case "Camera": return "Камера"
        case "Demo Mode": return "Demo Mode"
        case "Display": return "Дисплей"
        case "Safari": return "Safari"
        case "Clipboard": return "Буфер обмена"
        case "Accessibility": return "Универсальный доступ"
        case "Wi-Fi": return "Wi-Fi"
        case "Spotlight": return "Spotlight"
        case "Alerts": return "Оповещения"
        case "Hardware Buttons": return "Кнопки устройства"
        case "Notifications": return "Уведомления"
        case "Home Screen": return "Экран «Домой»"
        case "Developer": return "Для разработчиков"
        case "Hidden Apps": return "Скрытые приложения"
        default: return group
        }
    }

    private func icon(for group: String) -> String {
        switch group {
        case "Dynamic Island": return "capsule.portrait"
        case "Lock Screen": return "lock"
        case "Power": return "bolt"
        case "Date & Time": return "clock"
        case "Status Bar": return "rectangle.topthird.inset.filled"
        case "AirDrop": return "dot.radiowaves.left.and.right"
        case "Writing Direction": return "text.alignright"
        case "Liquid Glass": return "drop"
        case "Animations": return "wand.and.stars"
        case "Experimental": return "flask"
        case "Gestures": return "hand.tap"
        case "Diagnostics": return "waveform.path.ecg"
        case "Camera": return "camera"
        case "Control Center": return "slider.horizontal.3"
        case "Demo Mode": return "storefront"
        case "Display": return "display"
        case "Safari": return "safari"
        case "Clipboard": return "doc.on.clipboard"
        case "Accessibility": return "accessibility"
        case "Developer": return "hammer"
        case "Wi-Fi": return "wifi"
        case "Data Access": return "externaldrive"
        case "Hang Tracer": return "hourglass"
        case "Wallet & Identity": return "wallet.pass"
        case "Bluetooth Logging": return "antenna.radiowaves.left.and.right"
        case "Push & Connections": return "bell.badge"
        case "Siri & Voice Logging": return "mic"
        case "Telephony Logging": return "phone"
        case "Performance & Power": return "gauge.with.dots.needle.67percent"
        case "Location Logging": return "location"
        case "Thread Network": return "point.3.connected.trianglepath.dotted"
        case "Spotlight": return "magnifyingglass"
        case "Hardware Buttons": return "button.programmable"
        case "Notifications": return "bell.badge"
        case "Home Screen": return "apps.iphone"
        case "Alerts": return "bell.slash"
        case "Hidden Apps": return "eye.slash"
        default: return "gearshape"
        }
    }

    private func openReduceMotionSettings() {
        guard let motion = URL(string: "prefs:root=ACCESSIBILITY&path=MOTION_TITLE") else { return }
        UIApplication.shared.open(motion, options: [:]) { ok in
            if !ok, let fallback = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(fallback)
            }
        }
    }
}
