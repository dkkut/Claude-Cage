import SwiftUI
import UniformTypeIdentifiers

@MainActor
public final class WorkspaceBrowserModel: ObservableObject {
    @Published public private(set) var projects: [WorkspaceProject] = []
    @Published public private(set) var items: [WorkspaceItem] = []
    @Published public private(set) var selectedProject: WorkspaceProject?
    @Published public private(set) var currentDirectory = ""
    @Published public var document: WorkspaceDocumentBuffer?
    @Published public var isEditorPresented = false
    @Published public var errorMessage: String?
    @Published public var isCreatingProject = false
    @Published public var projectName = ""
    @Published public var isRenamingProject = false
    @Published public var renameProjectName = ""
    @Published public var isImportingFile = false
    @Published public var isExportingFile = false
    @Published public var exportDocument: WorkspaceExportDocument?
    @Published public var exportFileName = ""
    @Published public var exportContentType: UTType = .data
    @Published public var isCreatingFolder = false
    @Published public var folderName = ""
    @Published public var isCreatingFile = false
    @Published public var fileName = ""
    @Published public var isConsolePresented = false
    @Published public var searchText = ""
    @Published public private(set) var searchResults: [WorkspaceSearchMatch] = []
    @Published public private(set) var isSearching = false
    @Published public private(set) var searchNotice: String?

    private let catalog: WorkspaceProjectCatalog?
    private var activeStore: WorkspaceStore?
    private var activeEditor: WorkspaceDocumentEditor?
    public private(set) var commandRunner: LocalCommandRunner?
    private var renamingProjectID: UUID?

    public init(rootURL: URL) {
        do {
            catalog = try WorkspaceProjectCatalog(rootURL: rootURL)
            Task { await reloadProjects() }
        } catch {
            catalog = nil
            errorMessage = error.localizedDescription
        }
    }

    public func reloadProjects() async {
        guard let catalog else { return }
        projects = await catalog.allProjects()
    }

    public func createProject() {
        guard let catalog else { return }
        let name = projectName
        Task {
            do {
                _ = try await catalog.createProject(name: name)
                projectName = ""
                isCreatingProject = false
                await reloadProjects()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    public func beginRenameProject(_ project: WorkspaceProject) {
        renamingProjectID = project.id
        renameProjectName = project.name
        isRenamingProject = true
    }

    public func renameProject() {
        guard let catalog, let projectID = renamingProjectID else { return }
        let name = renameProjectName
        Task {
            do {
                let renamed = try await catalog.renameProject(id: projectID, to: name)
                if selectedProject?.id == projectID {
                    selectedProject = renamed
                }
                renamingProjectID = nil
                renameProjectName = ""
                isRenamingProject = false
                await reloadProjects()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    public func openProject(_ project: WorkspaceProject) {
        guard let catalog else { return }
        Task {
            do {
                let store = try await catalog.workspace(for: project.id)
                activeStore = store
                activeEditor = WorkspaceDocumentEditor(store: store)
                commandRunner = LocalCommandRunner(store: store)
                _ = try await catalog.markOpened(id: project.id)
                selectedProject = project
                currentDirectory = ""
                searchText = ""
                searchResults = []
                searchNotice = nil
                isSearching = false
                try refreshDirectory()
                await reloadProjects()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    public func createFolder() {
        guard let activeStore else { return }
        let name = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\"), name != ".", name != ".." else {
            errorMessage = "Укажите корректное имя папки без символов / и \\."
            return
        }
        let path = currentDirectory.isEmpty ? name : currentDirectory + "/" + name
        do {
            try activeStore.createDirectory(path)
            folderName = ""
            isCreatingFolder = false
            try refreshDirectory()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func createTextFile() {
        guard let activeStore else { return }
        let name = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\"), name != ".", name != ".." else {
            errorMessage = "Укажите корректное имя файла без символов / и \\."
            return
        }
        do {
            let path = currentDirectory.isEmpty ? name : currentDirectory + "/" + name
            try activeStore.createFileIfAbsent(path)
            fileName = ""
            isCreatingFile = false
            try refreshDirectory()
            if let item = items.first(where: { $0.path == path }) {
                openDocument(item)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func importFile(from url: URL) {
        guard let activeStore else { return }
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        do {
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            guard values.isDirectory != true else {
                throw WorkspaceStoreError.isDirectory
            }
            guard let size = values.fileSize, size <= 16 * 1024 * 1024 else {
                throw WorkspaceStoreError.fileTooLarge
            }
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            let originalName = url.lastPathComponent
            let existing = Set(try activeStore.list(currentDirectory).map(\.name))
            let finalName = Self.uniqueFileName(originalName, existing: existing)
            let path = currentDirectory.isEmpty ? finalName : currentDirectory + "/" + finalName
            try activeStore.write(data, to: path)
            try refreshDirectory()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func exportFile(_ item: WorkspaceItem) {
        guard !item.isDirectory, let activeStore else { return }
        do {
            let data = try activeStore.read(item.path)
            exportDocument = WorkspaceExportDocument(data: data, filename: item.name)
            exportFileName = item.name
            exportContentType = .data
            isExportingFile = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func exportProject(_ project: WorkspaceProject) {
        guard let catalog else { return }
        Task {
            do {
                let store = try await catalog.workspace(for: project.id)
                let snapshot = try WorkspaceProjectExportBuilder(store: store).build(projectName: project.name)
                exportDocument = WorkspaceExportDocument(directory: snapshot)
                exportFileName = project.name
                exportContentType = .folder
                isExportingFile = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
    public func finishExport() {
        exportDocument = nil
        exportFileName = ""
        exportContentType = .data
    }

    private static func uniqueFileName(_ name: String, existing: Set<String>) -> String {
        guard existing.contains(name) else { return name }
        let url = URL(fileURLWithPath: name)
        let stem = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var index = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(ext)"
            if !existing.contains(candidate) { return candidate }
            index += 1
        }
    }

    public func performSearch() {
        let query = searchText
        guard let activeStore else {
            searchResults = []
            searchNotice = nil
            return
        }
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            searchResults = []
            searchNotice = nil
            isSearching = false
            return
        }
        isSearching = true
        let searcher = WorkspaceSearch(store: activeStore)
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try searcher.search(query)
                }.value
                guard searchText == query else { return }
                searchResults = result.matches
                var notices: [String] = []
                if result.skippedLargeFiles > 0 {
                    notices.append("Пропущено крупных файлов: \(result.skippedLargeFiles)")
                }
                if result.wasTruncated {
                    notices.append("Показана часть результатов. Уточните запрос.")
                }
                searchNotice = notices.isEmpty ? nil : notices.joined(separator: " · ")
            } catch {
                guard searchText == query else { return }
                errorMessage = error.localizedDescription
                searchResults = []
            }
            if searchText == query { isSearching = false }
        }
    }

    public func openSearchMatch(_ match: WorkspaceSearchMatch) {
        guard let activeEditor else { return }
        Task {
            do {
                document = try await activeEditor.open(match.path)
                isEditorPresented = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    public func openDirectory(_ item: WorkspaceItem) {
        guard item.isDirectory else { return }
        currentDirectory = item.path
        do { try refreshDirectory() }
        catch { errorMessage = error.localizedDescription }
    }

    public func goBack() {
        guard selectedProject != nil else { return }
        if currentDirectory.isEmpty {
            selectedProject = nil
            activeStore = nil
            activeEditor = nil
            commandRunner = nil
            isConsolePresented = false
            searchText = ""
            searchResults = []
            searchNotice = nil
            items = []
            return
        }
        currentDirectory = (currentDirectory as NSString).deletingLastPathComponent
        if currentDirectory == "." { currentDirectory = "" }
        do { try refreshDirectory() }
        catch { errorMessage = error.localizedDescription }
    }

    public func openDocument(_ item: WorkspaceItem) {
        guard !item.isDirectory, let activeEditor else { return }
        Task {
            do {
                document = try await activeEditor.open(item.path)
                isEditorPresented = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    public func saveDocument() {
        guard let document, let activeEditor else { return }
        Task {
            do {
                self.document = try await activeEditor.save(document)
                isEditorPresented = false
                try refreshDirectory()
            } catch WorkspaceEditorError.concurrentModification {
                errorMessage = "Файл изменился после открытия. Сохранение остановлено, чтобы не затереть внешние изменения."
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    public func updateDocumentText(_ text: String) {
        guard var document else { return }
        document.replaceText(text)
        self.document = document
    }

    private func refreshDirectory() throws {
        guard let activeStore else { return }
        items = try activeStore.list(currentDirectory)
    }
}

/// Initial native file/project browser for the standalone target.
/// Uses shared desktop palette values; full workbench visual parity is not yet claimed.
public struct WorkspaceBrowserView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model: WorkspaceBrowserModel

    private var theme: CageDesignTokens { CageDesignTokens(colorScheme: colorScheme) }
    private var visibleProjects: [WorkspaceProject] {
        let query = model.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return model.projects }
        return model.projects.filter {
            $0.name.localizedCaseInsensitiveContains(query)
        }
    }

    public init(rootURL: URL) {
        _model = StateObject(wrappedValue: WorkspaceBrowserModel(rootURL: rootURL))
    }

    public var body: some View {
        NavigationStack {
            Group {
                if model.selectedProject != nil {
                    fileList
                } else {
                    projectList
                }
            }
            .searchable(text: $model.searchText, prompt: model.selectedProject == nil ? "Поиск проектов" : "Поиск по проекту")
            .onChange(of: model.searchText) { _, _ in
                if model.selectedProject != nil { model.performSearch() }
            }
            .navigationTitle(model.selectedProject?.name ?? "Проекты")
            .tint(theme.accent)
            .background(theme.paper.ignoresSafeArea())
            .toolbarBackground(theme.paper, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if model.selectedProject != nil {
                        Button(action: model.goBack) {
                            Label("Назад", systemImage: "chevron.left")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if model.selectedProject == nil {
                        Button {
                            model.isCreatingProject = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Создать проект")
                    } else {
                        Menu {
                            Button {
                                model.isConsolePresented = true
                            } label: {
                                Label("Открыть терминал", systemImage: "terminal")
                            }
                            Button {
                                model.isCreatingFolder = true
                            } label: {
                                Label("Новая папка", systemImage: "folder.badge.plus")
                            }
                            Button {
                                model.isCreatingFile = true
                            } label: {
                                Label("Новый текстовый файл", systemImage: "doc.badge.plus")
                            }
                            Button {
                                model.isImportingFile = true
                            } label: {
                                Label("Импортировать файл", systemImage: "square.and.arrow.down")
                            }
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Добавить в проект")
                    }
                }
            }
            .alert("Новый проект", isPresented: $model.isCreatingProject) {
                TextField("Название проекта", text: $model.projectName)
                Button("Создать", action: model.createProject)
                Button("Отмена", role: .cancel) { model.projectName = "" }
            }
            .alert("Переименовать проект", isPresented: $model.isRenamingProject) {
                TextField("Название проекта", text: $model.renameProjectName)
                Button("Сохранить", action: model.renameProject)
                Button("Отмена", role: .cancel) { model.renameProjectName = "" }
            }
            .alert("Новая папка", isPresented: $model.isCreatingFolder) {
                TextField("Название папки", text: $model.folderName)
                Button("Создать", action: model.createFolder)
                Button("Отмена", role: .cancel) { model.folderName = "" }
            }
            .alert("Новый текстовый файл", isPresented: $model.isCreatingFile) {
                TextField("Например, README.md", text: $model.fileName)
                Button("Создать", action: model.createTextFile)
                Button("Отмена", role: .cancel) { model.fileName = "" }
            }
            .alert("Не удалось выполнить действие", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("ОК", role: .cancel) { model.errorMessage = nil }
            } message: {
                Text(model.errorMessage ?? "")
            }
            .sheet(isPresented: $model.isEditorPresented) {
                documentEditor
            }
            .sheet(isPresented: $model.isConsolePresented) {
                if let runner = model.commandRunner {
                    LocalCommandConsoleView(runner: runner)
                }
            }
            .fileImporter(isPresented: $model.isImportingFile, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { model.importFile(from: url) }
                case .failure(let error):
                    model.errorMessage = error.localizedDescription
                }
            }
            .fileExporter(
                isPresented: $model.isExportingFile,
                document: model.exportDocument,
                contentType: model.exportContentType,
                defaultFilename: model.exportFileName
            ) { result in
                if case .failure(let error) = result {
                    model.errorMessage = error.localizedDescription
                }
                model.finishExport()
            }
        }
    }

    private var projectList: some View {
        List(visibleProjects) { project in
            Button {
                model.openProject(project)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(theme.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.name)
                            .foregroundStyle(theme.strong)
                        Text(project.lastOpenedAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Ещё не открывался")
                            .font(.caption)
                            .foregroundStyle(theme.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    model.beginRenameProject(project)
                } label: {
                    Label("Переименовать", systemImage: "pencil")
                }
                Button {
                    model.exportProject(project)
                } label: {
                    Label("Экспортировать проект", systemImage: "square.and.arrow.up")
                }
            }
            .listRowBackground(theme.paper)
        }
        .scrollContentBackground(.hidden)
        .background(theme.paper)
        .overlay {
            if visibleProjects.isEmpty {
                ContentUnavailableView(
                    model.searchText.isEmpty ? "Нет проектов" : "Проекты не найдены",
                    systemImage: "folder",
                    description: Text(model.searchText.isEmpty
                        ? "Создайте первый локальный проект."
                        : "Измените поисковый запрос.")
                )
            }
        }
    }

    private var fileList: some View {
        Group {
            if !model.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                List(model.searchResults) { match in
                    Button {
                        model.openSearchMatch(match)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Image(systemName: "doc.text.magnifyingglass")
                                    .foregroundStyle(theme.accent)
                                Text(match.path)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                            }
                            Text(match.preview.isEmpty ? "Совпадение в имени файла" : match.preview)
                                .font(.caption)
                                .foregroundStyle(theme.muted)
                                .lineLimit(2)
                            if let line = match.lineNumber {
                                Text("Строка \(line)")
                                    .font(.caption2)
                                    .foregroundStyle(theme.muted)
                            }
                        }
                    }
                    .listRowBackground(theme.paper)
                }
                .overlay {
                    if model.searchResults.isEmpty && !model.isSearching {
                        ContentUnavailableView("Ничего не найдено", systemImage: "doc.text.magnifyingglass",
                                               description: Text("Попробуйте изменить поисковый запрос."))
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if model.isSearching || model.searchNotice != nil {
                        HStack(spacing: 8) {
                            if model.isSearching { ProgressView() }
                            if let notice = model.searchNotice {
                                Text(notice).font(.caption).foregroundStyle(theme.muted)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 6)
                        .background(theme.paper)
                    }
                }
            } else {
                List(model.items) { item in
            Button {
                if item.isDirectory { model.openDirectory(item) }
                else { model.openDocument(item) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: item.isDirectory ? "folder.fill" : "doc.text")
                        .foregroundStyle(item.isDirectory ? theme.accent : theme.muted)
                    Text(item.name)
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    Spacer()
                    if item.isDirectory {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.muted)
                    } else {
                        Text(ByteCountFormatter.string(fromByteCount: item.byteCount, countStyle: .file))
                            .font(.caption)
                            .foregroundStyle(theme.muted)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                if !item.isDirectory {
                    Button {
                        model.exportFile(item)
                    } label: {
                        Label("Экспортировать", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .listRowBackground(theme.paper)
        }
        .scrollContentBackground(.hidden)
        .background(theme.paper)
                .overlay {
                    if model.items.isEmpty {
                        ContentUnavailableView("Папка пуста", systemImage: "folder",
                                               description: Text("В этой директории пока нет файлов."))
                    }
                }
            }
        }
    }

    private var documentEditor: some View {
        NavigationStack {
            Group {
                if let document = model.document {
                    TextEditor(text: Binding(
                        get: { model.document?.text ?? document.text },
                        set: { model.updateDocumentText($0) }
                    ))
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                }
            }
            .navigationTitle(model.document?.path.components(separatedBy: "/").last ?? "Редактор")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { model.isEditorPresented = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить", action: model.saveDocument)
                        .disabled(!(model.document?.isDirty ?? false))
                }
            }
        }
    }
}
