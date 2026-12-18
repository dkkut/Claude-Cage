import SwiftUI

public struct LocalCommandConsoleView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @State private var command = ""
    @State private var transcript = "Локальная консоль Cage\nНапишите help, чтобы увидеть доступные команды.\n"
    @State private var currentDirectory = "/"
    @State private var isRunning = false
    @FocusState private var inputFocused: Bool

    private let runner: LocalCommandRunner
    private var theme: CageDesignTokens { CageDesignTokens(colorScheme: colorScheme) }

    public init(runner: LocalCommandRunner) {
        self.runner = runner
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Circle().fill(theme.success).frame(width: 8, height: 8)
                    Text("Локальная среда проекта")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text(currentDirectory)
                        .font(.caption.monospaced())
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(theme.chrome)

                ScrollView {
                    Text(transcript)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(theme.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                .defaultScrollAnchor(.bottom)
                .background(theme.paper)

                Divider().overlay(theme.line)
                HStack(alignment: .bottom, spacing: 10) {
                    TextField("Команда…", text: $command, axis: .vertical)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($inputFocused)
                        .lineLimit(1...4)
                        .submitLabel(.send)
                        .onSubmit(execute)
                        .padding(12)
                        .background(theme.chrome, in: RoundedRectangle(cornerRadius: theme.radiusMD))
                        .disabled(isRunning)

                    Button(action: execute) {
                        Image(systemName: isRunning ? "hourglass" : "arrow.up")
                            .font(.headline)
                            .foregroundStyle(theme.buttonInk)
                            .frame(width: 44, height: 44)
                            .background(theme.button, in: RoundedRectangle(cornerRadius: theme.radiusMD))
                    }
                    .disabled(isRunning || command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Выполнить команду")
                }
                .padding(12)
                .background(theme.paper)
            }
            .background(theme.paper.ignoresSafeArea())
            .navigationTitle("Терминал")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
                ToolbarItem(placement: .keyboard) {
                    Button("Скрыть клавиатуру") { inputFocused = false }
                }
            }
        }
        .tint(theme.accent)
    }

    private func execute() {
        let line = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, !isRunning else { return }
        command = ""
        isRunning = true
        transcript += "\n\(currentDirectory) $ \(line)\n"
        Task {
            let result = await runner.run(line)
            await MainActor.run {
                currentDirectory = result.currentDirectory
                transcript += (result.isError ? "Ошибка: " : "") + result.output + "\n"
                if transcript.count > 32_000 {
                    transcript = String(transcript.suffix(24_000))
                }
                isRunning = false
            }
        }
    }
}
