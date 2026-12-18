import SwiftUI

/// Native iPhone navigation shell for the standalone target.
/// Only screens backed by real local functionality are presented as working tools.
public struct CageWorkbenchShell: View {
    @AppStorage("cageStandalone.appearance") private var appearance = "system"

    public init() {}

    private var preferredScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    public var body: some View {
        TabView {
            WorkspaceBrowserView(rootURL: Self.workspaceRoot)
                .tabItem {
                    Label("Рабочее место", systemImage: "square.grid.2x2")
                }

            CapabilityCenterView()
                .tabItem {
                    Label("Возможности", systemImage: "square.stack.3d.up")
                }

            StandaloneSettingsView()
                .tabItem {
                    Label("Настройки", systemImage: "slider.horizontal.3")
                }
        }
        .preferredColorScheme(preferredScheme)
    }

    private static var workspaceRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let root = base.appendingPathComponent("CageStandaloneWorkspace", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }
}

private struct CapabilityCenterView: View {
    @Environment(\.colorScheme) private var colorScheme
    private var theme: CageDesignTokens { CageDesignTokens(colorScheme: colorScheme) }

    var body: some View {
        NavigationStack {
            List(InitialCapabilityPolicy.all) { capability in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(title(for: capability.id))
                            .font(.headline)
                            .foregroundStyle(theme.strong)
                        Spacer(minLength: 8)
                        Text(statusTitle(capability.status))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(statusColor(capability.status))
                    }
                    Text(capability.explanation)
                        .font(.subheadline)
                        .foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 5)
                .listRowBackground(theme.paper)
            }
            .scrollContentBackground(.hidden)
            .background(theme.paper.ignoresSafeArea())
            .navigationTitle("Возможности Cage")
        }
        .tint(theme.accent)
    }

    private func title(for id: CapabilityID) -> String {
        switch id {
        case .workbench: return "Рабочее пространство"
        case .workspaceFiles: return "Проекты и файлы"
        case .terminal: return "Терминал"
        case .cliSessions: return "Сессии CLI"
        case .browser: return "Браузер"
        case .browserExtensions: return "Расширения браузера"
        case .claudeDesktop: return "Claude Desktop"
        case .guestVirtualMachine: return "Виртуальные машины"
        case .containers: return "Контейнеры"
        case .proxyRouting: return "Маршрутизация и прокси"
        case .toolApprovals: return "Подтверждения инструментов"
        case .plugins: return "Плагины"
        case .audio: return "Аудио"
        case .notifications: return "Уведомления"
        case .credentialVault: return "Хранилище учётных данных"
        case .fileTransfer: return "Передача файлов"
        }
    }

    private func statusTitle(_ status: CapabilityStatus) -> String {
        switch status {
        case .implemented: return "Готово"
        case .adapterRequired: return "Нужна адаптация"
        case .platformLimited: return "Ограничено iOS"
        case .blockedOnStockIOS: return "Недоступно на iOS"
        case .notAudited: return "Не проверено"
        }
    }

    private func statusColor(_ status: CapabilityStatus) -> Color {
        switch status {
        case .implemented: return .green
        case .adapterRequired: return theme.accent
        case .platformLimited: return .orange
        case .blockedOnStockIOS: return .red
        case .notAudited: return theme.muted
        }
    }
}

private struct StandaloneSettingsView: View {
    @AppStorage("cageStandalone.appearance") private var appearance = "system"
    @Environment(\.colorScheme) private var colorScheme
    private var theme: CageDesignTokens { CageDesignTokens(colorScheme: colorScheme) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Внешний вид") {
                    Picker("Тема", selection: $appearance) {
                        Text("Как в iOS").tag("system")
                        Text("Светлая").tag("light")
                        Text("Тёмная").tag("dark")
                    }
                    .pickerStyle(.segmented)
                }

                Section("Приложение") {
                    LabeledContent("Версия", value: "0.1.0")
                    LabeledContent("Режим", value: "Автономное приложение")
                }

                Section {
                    Text("Возможности, которые ещё не реализованы или ограничены iOS, отмечены отдельно. Интерфейс не запускает фиктивные терминалы и не выдаёт недоступные функции за работающие.")
                        .font(.footnote)
                        .foregroundStyle(theme.muted)
                }
            }
            .navigationTitle("Настройки")
            .scrollContentBackground(.hidden)
            .background(theme.paper.ignoresSafeArea())
        }
        .tint(theme.accent)
    }
}
