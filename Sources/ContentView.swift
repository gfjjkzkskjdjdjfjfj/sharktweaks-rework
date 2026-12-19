import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var selectedExploit: Exploit = .worseQuery
    @State private var isRunning = false
    @State private var showAlert = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""

    @State private var showCarrierPicker = false
    @State private var carrierReady = false

    @AppStorage("animationCoefficient") private var animationCoefficient = 1.0
    @State private var isApplyingAnimation = false
    @State private var showRespring = false
    @State private var profileURL: URL?
    @State private var isProbing = false

    private var isBusy: Bool { isRunning || isApplyingAnimation || isProbing }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Exploit", selection: $selectedExploit) {
                        ForEach(Exploit.allCases) { exploit in
                            Text(exploit.title).tag(exploit)
                        }
                    }
                    .pickerStyle(.menu)
                    .disabled(isBusy)

                    Button {
                        tryExploit()
                    } label: {
                        HStack(spacing: 8) {
                            if isRunning {
                                ProgressView()
                            }
                            Text("Try")
                        }
                    }
                    .disabled(isBusy)
                } header: {
                    Text("Sandbox Escape")
                } footer: {
                    Text(footerText)
                }

                if selectedExploit == .hotd0g {
                    Section {
                        Button("Carrier Folder (On My iPhone)") {
                            showCarrierPicker = true
                        }
                        .disabled(isBusy)

                        Text(carrierReady ? "Carrier: найден" : "Carrier: не найден — выберите папку в On My iPhone")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } header: {
                        Text("hotd0g Carrier (iOS 18/27)")
                    } footer: {
                        Text("На iOS 18 и 27 hotd0g нужна FileProvider-папка. Выберите любую папку в «На iPhone» (например, SharkTweaks). На iOS 27 приложение также попробует найти carrier само.")
                    }
                }

                animationSection

                sharkBiteSection
            }
            .navigationTitle("SharkTweaks")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                carrierReady = hd_has_carrier()
                profileURL = AnimationSpeedTool.currentProfileURL()
            }
            .onChange(of: selectedExploit) { _, _ in
                carrierReady = hd_has_carrier()
            }
            .fileImporter(
                isPresented: $showCarrierPicker,
                allowedContentTypes: [.folder],
                allowsMultipleSelection: false
            ) { result in
                handleCarrierPick(result)
            }
            .fullScreenCover(isPresented: $showRespring) {
                NeoSpringView()
            }
            .alert(alertTitle, isPresented: $showAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage)
            }
        }
    }


    private var sharkBiteSection: some View {
        Section {
            Button {
                runSharkBiteProbe(mcm: false)
            } label: {
                HStack(spacing: 8) {
                    if isProbing { ProgressView() }
                    Text("Probe Parent Grants (Library → Preferences)")
                }
            }
            .disabled(isBusy)

            Button {
                runSharkBiteProbe(mcm: true)
            } label: {
                Text("Probe MCM Flag/Part Variants")
            }
            .disabled(isBusy)

            Button {
                runSharkBiteProbe2(kind: 1)
            } label: {
                Text("Probe CFPreferences Direct Access")
            }
            .disabled(isBusy)

            Button {
                runSharkBiteProbe2(kind: 2)
            } label: {
                Text("Probe Symlink Traversal (Preferences)")
            }
            .disabled(isBusy)

            Button {
                runSharkBiteProbe2(kind: 3)
            } label: {
                Text("Probe FID Parent (LocalStorage)")
            }
            .disabled(isBusy)

            Button {
                runSharkBiteProbe2(kind: 4)
            } label: {
                Text("Probe SystemGroup Containers (worse_query)")
            }
            .disabled(isBusy)

            Button {
                runSharkBiteProbe2(kind: 5)
            } label: {
                Text("Probe Library Ancestor (plain/fid/symlink)")
            }
            .disabled(isBusy)
        } header: {
            Text("SharkBite Lab")
        } footer: {
            Text("Исследовательские пробы: можно ли получить доступ к Library/Preferences через токен родительской папки или другие комбинации flags/part у MCM class-7. Результаты также пишутся в syslog с тегом [SharkBite].")
        }
    }

    private func runSharkBiteProbe(mcm: Bool) {
        isProbing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let raw = mcm ? sharkbiteProbeMCMVariants() : sharkbiteProbeParentGrants()
            let dict = (raw as? [AnyHashable: Any]) ?? [:]
            let ok = dict["ok"] as? Bool ?? false
            let lines = (dict["lines"] as? [String]) ?? []
            DispatchQueue.main.async {
                isProbing = false
                alertTitle = ok ? "SharkBite: доступ есть" : "SharkBite: результата нет"
                alertMessage = lines.joined(separator: "\n")
                showAlert = true
            }
        }
    }

    private func runSharkBiteProbe2(kind: Int) {
        isProbing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let raw: Any?
            switch kind {
            case 1: raw = sharkbiteProbeDirectPrefs()
            case 2: raw = sharkbiteProbeSymlink()
            case 3: raw = sharkbiteProbeFIDParent()
            case 4: raw = sharkbiteProbeSystemGroups()
            default: raw = sharkbiteProbeLibraryAncestor()
            }
            let dict = (raw as? [AnyHashable: Any]) ?? [:]
            let ok = dict["ok"] as? Bool ?? false
            let lines = (dict["lines"] as? [String]) ?? []
            DispatchQueue.main.async {
                isProbing = false
                alertTitle = ok ? "SharkBite: доступ есть" : "SharkBite: результата нет"
                alertMessage = lines.joined(separator: "\n")
                showAlert = true
            }
        }
    }

    private var animationSection: some View {
        Section {
            HStack {
                Text("Coefficient")
                Spacer()
                Text(String(format: "%.2fx", animationCoefficient))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }

            Slider(value: $animationCoefficient, in: 0.25...3.0, step: 0.05)
                .disabled(isBusy)

            Button {
                applyAnimation(reset: false)
            } label: {
                HStack(spacing: 8) {
                    if isApplyingAnimation {
                        ProgressView()
                    }
                    Text("Apply Animation Speed")
                }
            }
            .disabled(isBusy)

            Button("Reset to 1.00x") {
                applyAnimation(reset: true)
            }
            .disabled(isBusy)

            Button("Respring") {
                showRespring = true
            }
            .disabled(isBusy)

            if let profileURL = profileURL {
                ShareLink(item: profileURL) {
                    Label("Поделиться профилем (\(profileURL.lastPathComponent))", systemImage: "square.and.arrow.up")
                }
                Text("Профиль также лежит в Файлы → На iPhone → SharkTweaks → \(profileURL.lastPathComponent)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        } header: {
            Text("Animation Speed")
        } footer: {
            Text("UIAnimationDragCoefficient: 1.00x — по умолчанию, больше — медленнее, меньше — быстрее. Влияет на все системные анимации (открытие/закрытие приложений и т.д.). На iOS 27.2 Apple закрыла Library/Preferences для hotd0g, поэтому приложение создаёт профиль конфигурации: установите его через Файлы → SharkTweaksAnimation.mobileconfig → Настройки → Профиль загружен → Установить, затем Respring/перезагрузка.")
        }
    }

    private func applyAnimation(reset: Bool) {
        isApplyingAnimation = true
        let value = reset ? 1.0 : animationCoefficient
        let exploit = selectedExploit
        AnimationSpeedTool.apply(value: value, reset: reset, preferredExploit: exploit) { outcome in
            isApplyingAnimation = false
            if let url = outcome.profileURL {
                profileURL = url
            }
            if outcome.success {
                alertTitle = reset ? "Сброшено" : "Применено"
            } else if outcome.needsProfile {
                alertTitle = reset ? "Сброс через профиль" : "Установите профиль"
            } else {
                alertTitle = "Не удалось"
            }
            alertMessage = outcome.message
            showAlert = true
        }
    }

    private var footerText: String {
        switch selectedExploit {
        case .worseQuery:
            return "worse_query (адаптация livecontainer-worsequery). iOS 26.0–26.7.2, 27.0–27.3 beta 1."
        case .hotd0g:
            return "hotd0g (lostfnm). iOS 15.0–27.3 RC. В LiveContainer включите «Использовать ИД пакета LiveContainer» в настройках приложения."
        }
    }

    private func tryExploit() {
        isRunning = true
        let exploit = selectedExploit
        ExploitRunner.run(exploit) { result in
            isRunning = false
            carrierReady = hd_has_carrier()
            alertTitle = result.success ? "Удалось" : "Не удалось"
            alertMessage = result.message
            showAlert = true
        }
    }

    private func handleCarrierPick(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let dict = (hd_set_carrier_url(url) as? [AnyHashable: Any]) ?? [:]
            let ok = dict["ok"] as? Bool ?? false
            carrierReady = hd_has_carrier()
            alertTitle = ok ? "Carrier сохранён" : "Carrier не сохранён"
            alertMessage = ok
                ? "Папка выбрана. Теперь нажмите Try."
                : (dict["error"] as? String ?? "Не удалось получить FileProvider-идентификатор папки.")
            showAlert = true
        case .failure(let error):
            alertTitle = "Carrier не выбран"
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }
}
