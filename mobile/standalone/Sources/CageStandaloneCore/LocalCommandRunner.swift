import Foundation

public struct LocalCommandResult: Equatable, Sendable {
    public let output: String
    public let currentDirectory: String
    public let isError: Bool

    public init(output: String, currentDirectory: String, isError: Bool = false) {
        self.output = output
        self.currentDirectory = currentDirectory
        self.isError = isError
    }
}

public enum LocalCommandError: Error, Equatable {
    case emptyCommand
    case unsupportedSyntax
    case unknownCommand(String)
    case invalidArguments(String)
    case directoryNotFound
    case fileNotFound
    case fileAlreadyExists
    case notUTF8Text
    case outputTooLarge
    case outsideWorkspace
}

/// A deliberately small command interpreter for the app-owned workspace.
/// It does not invoke /bin/sh, spawn arbitrary processes, evaluate scripts,
/// expand environment variables, or implement shell pipelines/redirections.
public actor LocalCommandRunner {
    private let store: WorkspaceStore
    private var currentDirectory = ""
    private let maximumOutputBytes: Int

    public init(store: WorkspaceStore, maximumOutputBytes: Int = 64 * 1024) {
        self.store = store
        self.maximumOutputBytes = max(1024, maximumOutputBytes)
    }

    public func run(_ line: String) -> LocalCommandResult {
        do {
            let args = try Self.tokenize(line)
            guard let command = args.first else { throw LocalCommandError.emptyCommand }
            let values = Array(args.dropFirst())
            let output: String

            switch command {
            case "help":
                guard values.isEmpty else { throw LocalCommandError.invalidArguments("help") }
                output = """
                Доступные команды:
                  pwd                 показать текущую папку
                  ls [путь]           список файлов и папок
                  cd [путь]           перейти в папку (.. не выйдет за пределы проекта)
                  cat <файл>          вывести UTF-8 текстовый файл
                  mkdir <папка>       создать папку
                  touch <файл>        создать пустой файл, не перезаписывая существующий
                  echo <текст...>     вывести текст
                  help                эта справка

                Это ограниченная локальная консоль Cage, а не POSIX shell.
                Команды ОС, скрипты, пайпы, перенаправления и запуск Claude Code здесь не выполняются.
                """
            case "pwd":
                guard values.isEmpty else { throw LocalCommandError.invalidArguments("pwd") }
                output = "/" + currentDirectory
            case "ls":
                guard values.count <= 1 else { throw LocalCommandError.invalidArguments("ls [путь]") }
                let path = try resolve(values.first ?? ".")
                let entries = try store.list(path)
                output = entries.map { $0.isDirectory ? $0.name + "/" : $0.name }.joined(separator: "\n")
            case "cd":
                guard values.count <= 1 else { throw LocalCommandError.invalidArguments("cd [путь]") }
                let next = try resolve(values.first ?? "")
                _ = try store.list(next)
                currentDirectory = next
                output = "/" + currentDirectory
            case "cat":
                guard values.count == 1 else { throw LocalCommandError.invalidArguments("cat <файл>") }
                let data: Data
                do { data = try store.read(resolve(values[0])) }
                catch WorkspaceStoreError.notFound { throw LocalCommandError.fileNotFound }
                guard let text = String(data: data, encoding: .utf8) else {
                    throw LocalCommandError.notUTF8Text
                }
                output = text
            case "mkdir":
                guard values.count == 1 else { throw LocalCommandError.invalidArguments("mkdir <папка>") }
                do { try store.createDirectory(resolve(values[0])) }
                catch WorkspaceStoreError.notFound { throw LocalCommandError.directoryNotFound }
                output = "Создана папка: \(values[0])"
            case "touch":
                guard values.count == 1 else { throw LocalCommandError.invalidArguments("touch <файл>") }
                let path = try resolve(values[0])
                do { try store.createFileIfAbsent(path) }
                catch WorkspaceStoreError.alreadyExists { throw LocalCommandError.fileAlreadyExists }
                output = "Создан файл: \(values[0])"
            case "echo":
                output = values.joined(separator: " ")
            default:
                throw LocalCommandError.unknownCommand(command)
            }

            guard output.utf8.count <= maximumOutputBytes else {
                throw LocalCommandError.outputTooLarge
            }
            return LocalCommandResult(output: output, currentDirectory: "/" + currentDirectory)
        } catch {
            return LocalCommandResult(
                output: Self.message(for: error),
                currentDirectory: "/" + currentDirectory,
                isError: true
            )
        }
    }

    private func resolve(_ path: String) throws -> String {
        guard !path.hasPrefix("/"), !path.contains("\\"), !path.unicodeScalars.contains(where: { $0.value == 0 }) else {
            throw LocalCommandError.outsideWorkspace
        }
        var parts = currentDirectory.split(separator: "/").map(String.init)
        for part in path.split(separator: "/", omittingEmptySubsequences: true).map(String.init) {
            switch part {
            case ".", "": continue
            case "..":
                guard !parts.isEmpty else { throw LocalCommandError.outsideWorkspace }
                parts.removeLast()
            default:
                parts.append(part)
            }
        }
        return parts.joined(separator: "/")
    }

    private static func tokenize(_ line: String) throws -> [String] {
        guard !line.unicodeScalars.contains(where: { CharacterSet.newlines.contains($0) || $0.value == 0 }) else {
            throw LocalCommandError.unsupportedSyntax
        }
        var result: [String] = []
        var token = ""
        var quote: Character?
        var escaped = false
        var tokenStarted = false

        for character in line {
            if escaped {
                token.append(character)
                escaped = false
                tokenStarted = true
                continue
            }
            if character == "\\", quote == "\"" {
                escaped = true
                tokenStarted = true
                continue
            }
            if let activeQuote = quote {
                if character == activeQuote { quote = nil }
                else { token.append(character) }
                tokenStarted = true
                continue
            }
            if character == "\"" || character == "'" {
                quote = character
                tokenStarted = true
            } else if character.isWhitespace {
                if tokenStarted {
                    result.append(token)
                    token = ""
                    tokenStarted = false
                }
            } else if [";", "|", ">", "<", "`", "$", "&"].contains(character) {
                throw LocalCommandError.unsupportedSyntax
            } else {
                token.append(character)
                tokenStarted = true
            }
        }
        guard !escaped, quote == nil else { throw LocalCommandError.unsupportedSyntax }
        if tokenStarted { result.append(token) }
        return result
    }

    private static func message(for error: Error) -> String {
        switch error {
        case LocalCommandError.emptyCommand: return "Введите команду. Напишите help для справки."
        case LocalCommandError.unsupportedSyntax: return "Синтаксис не поддерживается. Нет shell-операторов, пайпов или перенаправлений."
        case LocalCommandError.unknownCommand(let name): return "Неизвестная команда: \(name). Напишите help."
        case LocalCommandError.invalidArguments(let usage): return "Неверные аргументы. Использование: \(usage)"
        case LocalCommandError.directoryNotFound, WorkspaceStoreError.notFound: return "Папка или файл не найдены."
        case WorkspaceStoreError.notDirectory: return "Путь не является папкой."
        case LocalCommandError.fileNotFound: return "Файл не найден."
        case LocalCommandError.fileAlreadyExists, WorkspaceStoreError.alreadyExists: return "Файл с таким именем уже существует."
        case LocalCommandError.notUTF8Text: return "Файл не является UTF-8 текстом."
        case WorkspaceStoreError.isDirectory: return "Указанный путь является папкой, а не файлом."
        case LocalCommandError.outputTooLarge: return "Вывод превышает установленный лимит."
        case WorkspaceStoreError.fileTooLarge: return "Файл превышает допустимый размер."
        case WorkspaceStoreError.invalidPath: return "Некорректный путь."
        case WorkspaceStoreError.symbolicLink: return "Операции с символическими ссылками запрещены."
        case LocalCommandError.outsideWorkspace, WorkspaceStoreError.outsideWorkspace: return "Путь выходит за пределы рабочей папки."
        default: return error.localizedDescription
        }
    }
}
