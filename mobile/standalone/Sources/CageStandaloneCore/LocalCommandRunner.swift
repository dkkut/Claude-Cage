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
                  head [-n N] <файл>  первые N строк (по умолчанию 10)
                  tail [-n N] <файл>  последние N строк (по умолчанию 10)
                  wc <файл>           строки, слова и байты
                  grep <текст> <файл> найти строки по подстроке
                  find <имя>           найти файлы и папки по имени во всём проекте
                  tree [путь]        показать дерево папок и файлов
                  du [путь]          оценить объём файлов в папке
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
            case "head", "tail":
                let (count, path) = try Self.lineCommandArguments(values, usage: "\(command) [-n N] <файл>")
                let data: Data
                do { data = try store.read(resolve(path)) }
                catch WorkspaceStoreError.notFound { throw LocalCommandError.fileNotFound }
                guard let text = String(data: data, encoding: .utf8) else { throw LocalCommandError.notUTF8Text }
                var lines = text.isEmpty ? [] : text.components(separatedBy: .newlines)
                if text.hasSuffix("\n"), !lines.isEmpty { lines.removeLast() }
                let selected = command == "head" ? Array(lines.prefix(count)) : Array(lines.suffix(count))
                output = selected.joined(separator: "\n")
            case "wc":
                guard values.count == 1 else { throw LocalCommandError.invalidArguments("wc <файл>") }
                let data: Data
                do { data = try store.read(resolve(values[0])) }
                catch WorkspaceStoreError.notFound { throw LocalCommandError.fileNotFound }
                guard let text = String(data: data, encoding: .utf8) else { throw LocalCommandError.notUTF8Text }
                let lineCount = text.isEmpty ? 0 : text.components(separatedBy: .newlines).count - (text.hasSuffix("\n") ? 1 : 0)
                let words = text.split(whereSeparator: \.isWhitespace).count
                output = "\(lineCount) строк, \(words) слов, \(data.count) байт"
            case "grep":
                guard values.count == 2, !values[0].isEmpty else {
                    throw LocalCommandError.invalidArguments("grep <текст> <файл>")
                }
                let data: Data
                do { data = try store.read(resolve(values[1])) }
                catch WorkspaceStoreError.notFound { throw LocalCommandError.fileNotFound }
                guard let text = String(data: data, encoding: .utf8) else { throw LocalCommandError.notUTF8Text }
                let needle = values[0].folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                output = text.components(separatedBy: .newlines).enumerated().compactMap { index, line in
                    let candidate = line.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                    return candidate.contains(needle) ? "\(index + 1):\(line)" : nil
                }.joined(separator: "\n")
            case "find":
                guard values.count == 1, !values[0].isEmpty else {
                    throw LocalCommandError.invalidArguments("find <имя>")
                }
                output = try findEntries(matching: values[0])
            case "tree":
                guard values.count <= 1 else { throw LocalCommandError.invalidArguments("tree [путь]") }
                let root = try resolve(values.first ?? ".")
                _ = try store.list(root)
                output = try treeEntries(from: root)
            case "du":
                guard values.count <= 1 else { throw LocalCommandError.invalidArguments("du [путь]") }
                let path = try resolve(values.first ?? ".")
                output = try diskUsage(at: path)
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

    private func diskUsage(at root: String) throws -> String {
        let maximumEntries = 5_000
        var pending: [String] = []
        var totalBytes: Int64 = 0
        var fileCount = 0
        var directoryCount = 0
        var scanned = 0
        var truncated = false

        if root.isEmpty {
            pending.append(root)
            directoryCount = 1
        } else {
            let parent = (root as NSString).deletingLastPathComponent
            let name = (root as NSString).lastPathComponent
            guard let item = try store.list(parent).first(where: { $0.name == name }) else {
                throw LocalCommandError.fileNotFound
            }
            if item.isDirectory {
                pending.append(root)
                directoryCount = 1
            } else {
                totalBytes = item.byteCount
                fileCount = 1
            }
        }

        while let directory = pending.popLast() {
            for item in try store.list(directory) {
                guard scanned < maximumEntries else {
                    truncated = true
                    break
                }
                scanned += 1
                if item.isDirectory {
                    directoryCount += 1
                    pending.append(item.path)
                } else {
                    fileCount += 1
                    totalBytes += item.byteCount
                }
            }
            if truncated { break }
        }

        let suffix = truncated ? "\nОбход ограничен: данные неполные (максимум 5 000 элементов)." : ""
        return "\(totalBytes) байт; файлов: \(fileCount); папок: \(directoryCount)\(suffix)"
    }

    private func treeEntries(from root: String) throws -> String {
        let maximumEntries = 1_000
        let maximumDepth = 8
        var output: [String] = [root.isEmpty ? "." : root + "/"]
        var outputBytes = output[0].utf8.count
        let outputLimit = max(512, min(maximumOutputBytes - 256, 48 * 1024))
        var pending: [(path: String, depth: Int)] = [(root, 0)]
        var scanned = 0
        var truncated = false

        while let current = pending.popLast() {
            if current.depth >= maximumDepth {
                let children = try store.list(current.path)
                if !children.isEmpty {
                    output.append(String(repeating: "  ", count: current.depth + 1) + "… (достигнута максимальная глубина)")
                }
                continue
            }
            let children = try store.list(current.path)
            for entry in children {
                guard scanned < maximumEntries else {
                    truncated = true
                    break
                }
                scanned += 1
                let prefix = String(repeating: "  ", count: current.depth + 1)
                let line = prefix + entry.name + (entry.isDirectory ? "/" : "")
                let lineBytes = line.utf8.count + 1
                guard outputBytes + lineBytes <= outputLimit else {
                    truncated = true
                    break
                }
                output.append(line)
                outputBytes += lineBytes
                if entry.isDirectory {
                    pending.append((entry.path, current.depth + 1))
                }
            }
            if truncated { break }
        }
        if truncated { output.append("… (вывод ограничен: максимум 1 000 элементов)") }
        return output.joined(separator: "\n")
    }

    private func findEntries(matching rawName: String) throws -> String {
        let needle = rawName.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        var pending = [currentDirectory]
        var scanned = 0
        var matches: [String] = []
        var truncated = false

        while let directory = pending.popLast() {
            for entry in try store.list(directory) {
                guard scanned < 5_000 else {
                    truncated = true
                    break
                }
                scanned += 1
                if entry.name.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                      locale: .current).contains(needle) {
                    matches.append(entry.path + (entry.isDirectory ? "/" : ""))
                    if matches.count >= 100 {
                        truncated = true
                        break
                    }
                }
                if entry.isDirectory { pending.append(entry.path) }
            }
            if truncated { break }
        }
        if truncated { matches.append("… Поиск ограничен: уточните имя.") }
        return matches.isEmpty ? "Совпадений нет." : matches.joined(separator: "\n")
    }

    private static func lineCommandArguments(_ values: [String], usage: String) throws -> (Int, String) {
        let count: Int
        let path: String
        if values.count == 1 {
            count = 10
            path = values[0]
        } else if values.count == 3, values[0] == "-n", let parsed = Int(values[1]), (1...1_000).contains(parsed) {
            count = parsed
            path = values[2]
        } else {
            throw LocalCommandError.invalidArguments(usage)
        }
        guard !path.isEmpty else { throw LocalCommandError.invalidArguments(usage) }
        return (count, path)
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
