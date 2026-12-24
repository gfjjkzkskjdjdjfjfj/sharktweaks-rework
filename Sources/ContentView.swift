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

    private var isBusy: Bool { isRunning }

    private let systemTweaksDomains: Set<PlistDomain> = [
        .springboard, .globalPreferences, .sharingd, .coreAnimation, .safari,
        .pasteboard, .accessibility, .coreMotion, .appStore, .backboardd,
        .wifiUI, .tapToRadar, .wifiApp, .chronod
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    heroCard
                    sandboxCard
                    if selectedExploit == .hotd0g {
                        carrierCard
                    }
                    toolsSection
                    Text("Passcode Changer меняет клавиши 0–9 (TelephonyUI). Иконки — свои иконки и темы приложений через WebClips. Иконки iOS 18 — возврат стандартных иконок одним нажатием. Обои — .tendies для PosterBoard. Liquid Glass — стекло системы и X. Твики — имя устройства, версия iOS и пресеты MobileGestalt. Статус-бар, OTA и системные настройки — скрытые параметры SpringBoard.")
                        .font(.caption)
                        .foregroundStyle(OceanTheme.muted)
                        .padding(.horizontal, 4)
                        .padding(.bottom, 12)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(OceanBackdrop())
            .preferredColorScheme(.dark)
            .tint(OceanTheme.aqua)
            .navigationTitle("SharkTweaks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .onAppear {
                carrierReady = hd_has_carrier()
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
            .alert(alertTitle, isPresented: $showAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage)
            }
        }
    }

    // MARK: - Hero

    private var heroCard: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(OceanTheme.heroGradient)
            OceanWaveShape(phase: 0.6, amplitude: 16, baseline: 0.86)
                .fill(
                    LinearGradient(
                        colors: [OceanTheme.aqua.opacity(0.16), OceanTheme.azure.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("SharkTweaks")
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .foregroundStyle(OceanTheme.foam)
                    Text("Настройка интерфейса и системы iOS")
                        .font(.subheadline)
                        .foregroundStyle(OceanTheme.mist)
                    Text("iOS 26–27 · LiveContainer / SideStore")
                        .font(.caption2.monospaced())
                        .foregroundStyle(OceanTheme.aqua.opacity(0.85))
                }
                Spacer(minLength: 8)
                OceanSonarMark(size: 78)
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.28), radius: 18, x: 0, y: 10)
    }

    // MARK: - Sandbox Escape

    private var sandboxCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                OceanIconTile(systemName: "shield.lefthalf.filled", size: 32)
                Text("Sandbox escape")
                    .font(.system(.headline, design: .rounded).weight(.semibold))
                    .foregroundStyle(OceanTheme.foam)
                Spacer()
            }

            HStack(spacing: 12) {
                Text("Уязвимость")
                    .font(.subheadline)
                    .foregroundStyle(OceanTheme.mist)
                Spacer()
                Picker("Уязвимость", selection: $selectedExploit) {
                    ForEach(Exploit.allCases) { exploit in
                        Text(exploit.title).tag(exploit)
                    }
                }
                .pickerStyle(.menu)
                .tint(OceanTheme.foam)
                .disabled(isBusy)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(OceanTheme.hairline, lineWidth: 0.7)
            )

            Button {
                tryExploit()
            } label: {
                HStack(spacing: 8) {
                    if isRunning {
                        ProgressView().tint(OceanTheme.foam)
                    }
                    Text(isRunning ? "Выполняется…" : "Try")
                }
            }
            .buttonStyle(OceanPrimaryButtonStyle())
            .disabled(isBusy)

            Text(footerText)
                .font(.caption)
                .foregroundStyle(OceanTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(OceanTheme.surfaceGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(OceanTheme.hairline, lineWidth: 0.8)
        )
    }

    private var carrierCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Circle()
                    .fill(carrierReady ? OceanTheme.aqua : OceanTheme.destructive)
                    .frame(width: 8, height: 8)
                Text("hotd0g carrier")
                    .font(.system(.headline, design: .rounded).weight(.semibold))
                    .foregroundStyle(OceanTheme.foam)
                Spacer()
                Text(carrierReady ? "Найден" : "Не найден")
                    .font(.caption.monospaced())
                    .foregroundStyle(carrierReady ? OceanTheme.aqua : OceanTheme.mist)
            }

            Text(carrierReady
                 ? "FileProvider-папка подключена. Можно нажимать Try."
                 : "Выберите любую папку в «На iPhone» (например, SharkTweaks). На iOS 27 приложение также попробует найти carrier само.")
                .font(.caption)
                .foregroundStyle(OceanTheme.muted)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                showCarrierPicker = true
            } label: {
                Label("Выбрать carrier-папку", systemImage: "folder")
            }
            .buttonStyle(OceanSecondaryButtonStyle())
            .disabled(isBusy)
        }
        .padding(18)
        .background(OceanTheme.surfaceGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(OceanTheme.hairline, lineWidth: 0.8)
        )
    }

    // MARK: - Tools

    private var toolsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Инструменты")
                .font(.system(.footnote, design: .rounded).weight(.medium))
                .foregroundStyle(OceanTheme.mist)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                OceanToolRow(title: "Passcode Changer", subtitle: "Клавиатура ввода пароля", icon: "lock.rotation") {
                    PasscodeThemeView()
                }
                toolDivider
                OceanToolRow(title: "Иконки", subtitle: "Свои иконки и темы приложений", icon: "app.badge") {
                    IconThemeTool()
                }
                toolDivider
                OceanToolRow(title: "Иконки iOS 18", subtitle: "Вернуть стандартные иконки iOS 18", icon: "photo.on.rectangle") {
                    IconiOS18View()
                }
                toolDivider
                OceanToolRow(title: "Анимированные обои", subtitle: "Пакеты .tendies для PosterBoard", icon: "photo.on.rectangle.angled") {
                    WallpaperView()
                }
                toolDivider
                OceanToolRow(title: "Liquid Glass", subtitle: "Стекло системы и X (Twitter)", icon: "drop.fill") {
                    LiquidGlassView()
                }
                toolDivider
                OceanToolRow(title: "Твики", subtitle: "Имя устройства, версия iOS, MobileGestalt", icon: "wrench.and.screwdriver") {
                    DeviceTweaksView()
                }
                toolDivider
                OceanToolRow(title: "Статус-бар", subtitle: "Оператор, часы, батарея, иконки", icon: "cellularbars") {
                    StatusBarView()
                }
                toolDivider
                OceanToolRow(title: "OTA обновления", subtitle: "Блокировка обновлений iOS", icon: "arrow.down.circle.dotted") {
                    OTAView()
                }
                toolDivider
                OceanToolRow(title: "Системные настройки", subtitle: "Скрытые переключатели SpringBoard", icon: "switch.2") {
                    SpringBoardCatalogView(
                        domains: systemTweaksDomains,
                        title: "Системные настройки",
                        hiddenGroups: SBProfileCatalog.experimentalGroups.union(["Liquid Glass"])
                    )
                }
            }
            .background(OceanTheme.surfaceGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(OceanTheme.hairline, lineWidth: 0.8)
            )
        }
    }

    private var toolDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(height: 0.7)
            .padding(.leading, 64)
    }

    // MARK: - Actions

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

private struct OceanToolRow<Destination: View>: View {
    let title: String
    let subtitle: String
    let icon: String
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 12) {
                OceanIconTile(systemName: icon, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(.body, design: .rounded).weight(.medium))
                        .foregroundStyle(OceanTheme.foam)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(OceanTheme.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(OceanTheme.mist.opacity(0.5))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
