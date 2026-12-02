import AppKit
import AudioConverterCore
import Observation

/// Um arquivo da lista.
@MainActor @Observable
final class ConversionItem: Identifiable {
    enum Status: Equatable {
        case queued
        case converting(Double)
        case done(ConversionReport)
        case failed(String)
    }

    let id = UUID()
    let source: URL
    let sourceSize: Int64
    var status: Status = .queued
    /// Onde o MP3 foi salvo (depois de pronto).
    var output: URL?
    /// Salvo em Downloads porque a pasta do original não aceitava escrita.
    var savedToFallback = false

    init(source: URL) {
        self.source = source
        let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        self.sourceSize = Int64(size)
    }

    /// Nome do MP3: o real depois de salvo ("musica 2.mp3"), o previsto antes.
    var outputName: String { output?.lastPathComponent ?? source.deletingPathExtension().lastPathComponent + ".mp3" }
    /// Extensão do original em maiúsculas ("OPUS", "M4A"), só para exibir.
    var sourceKind: String { source.pathExtension.uppercased() }

    var isConverting: Bool { if case .converting = status { return true } else { return false } }
    var isDone: Bool { if case .done = status { return true } else { return false } }
}

enum Destination: String, CaseIterable {
    case sameFolder, downloads, custom
}

@MainActor @Observable
final class ConverterModel {
    private(set) var items: [ConversionItem] = []
    private(set) var isRunning = false
    var showImporter = false

    var bitrate: Int {
        didSet { UserDefaults.standard.set(bitrate, forKey: "bitrate") }
    }
    var destination: Destination {
        didSet { UserDefaults.standard.set(destination.rawValue, forKey: "destination") }
    }
    var customFolder: URL? {
        didSet { UserDefaults.standard.set(customFolder?.path, forKey: "customFolder") }
    }

    /// Conversões simultâneas: cada uma usa um núcleo inteiro.
    private let maxParallel = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount / 2))
    private var runTask: Task<Void, Never>?
    private var onStopped: [() -> Void] = []
    /// Nomes de saída já prometidos a conversões em andamento (dois "musica.*" → "musica.mp3" e "musica 2.mp3").
    private var reservedOutputs: Set<String> = []

    init() {
        let defaults = UserDefaults.standard
        let saved = defaults.integer(forKey: "bitrate")
        bitrate = MP3Converter.bitrates.contains(saved) ? saved : 192
        destination = Destination(rawValue: defaults.string(forKey: "destination") ?? "") ?? .sameFolder
        customFolder = defaults.string(forKey: "customFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }
        if destination == .custom && customFolder == nil { destination = .sameFolder }
    }

    // MARK: Resumo

    var doneCount: Int { items.filter(\.isDone).count }
    var pendingCount: Int { items.filter { !$0.isDone }.count }
    var canConvert: Bool { !isRunning && pendingCount > 0 }

    // MARK: Lista

    /// Adiciona arquivos e pastas (o conteúdo de áudio delas, recursivamente).
    func add(_ urls: [URL]) {
        for url in urls.flatMap(expand) {
            // Ignora o que já está na fila; um arquivo já convertido pode entrar de novo (outro bitrate).
            let path = url.standardizedFileURL.path
            if items.contains(where: { $0.source.standardizedFileURL.path == path && !$0.isDone }) { continue }
            items.append(ConversionItem(source: url))
        }
    }

    private func expand(_ url: URL) -> [URL] {
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return [url] }
        let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                                   options: [.skipsHiddenFiles, .skipsPackageDescendants])
        return (files?.allObjects as? [URL] ?? [])
            .filter { MP3Converter.inputExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    func remove(_ item: ConversionItem) {
        guard !item.isConverting else { return }
        items.removeAll { $0.id == item.id }
    }

    /// Tira da lista tudo o que não está sendo convertido agora.
    func clear() {
        items.removeAll { !$0.isConverting }
    }

    // MARK: Conversão

    func convertAll() {
        guard !isRunning else { return }
        for item in items { if case .failed = item.status { item.status = .queued } }
        guard items.contains(where: { $0.status == .queued }) else { return }

        isRunning = true
        updateDockBadge()
        runTask = Task {
            await withTaskGroup(of: Void.self) { group in
                var running = 0
                while true {
                    // Pega o próximo da fila na hora: arquivos adicionados durante a conversão também entram.
                    while running < maxParallel, !Task.isCancelled,
                          let next = items.first(where: { $0.status == .queued }) {
                        next.status = .converting(0)
                        group.addTask { await self.convert(next) }
                        running += 1
                    }
                    guard running > 0 else { break }
                    await group.next()
                    running -= 1
                }
            }
            finishRun()
        }
    }

    /// Interrompe as conversões em andamento (os arquivos voltam para a fila).
    func stop(then completion: (() -> Void)? = nil) {
        if let completion { onStopped.append(completion) }
        guard let runTask else { finishRun(); return }
        runTask.cancel()
    }

    private func finishRun() {
        isRunning = false
        runTask = nil
        updateDockBadge()
        if !NSApp.isActive && doneCount > 0 { NSApp.requestUserAttention(.informationalRequest) }
        let callbacks = onStopped
        onStopped = []
        callbacks.forEach { $0() }
    }

    private func convert(_ item: ConversionItem) async {
        let (folder, fallback) = outputFolder(for: item.source)
        let output = reserveOutputURL(for: item.source, in: folder)
        defer {
            reservedOutputs.remove(output.path)
            updateDockBadge()
        }
        do {
            let report = try await Self.run(input: item.source, output: output, bitrate: bitrate) { percent in
                Task { @MainActor in
                    if case .converting = item.status { item.status = .converting(Double(percent) / 100) }
                }
            }
            item.output = output
            item.savedToFallback = fallback
            item.status = .done(report)
        } catch is CancellationError {
            item.status = .queued
        } catch {
            item.status = .failed(error.localizedDescription)
        }
    }

    /// A conversão em si, fora da main thread. O progresso só é repassado quando o
    /// percentual inteiro muda: no máximo 100 atualizações da interface por arquivo.
    @concurrent
    private nonisolated static func run(
        input: URL, output: URL, bitrate: Int, progress: @escaping @Sendable (Int) -> Void
    ) async throws -> ConversionReport {
        var lastPercent = 0
        return try MP3Converter.convert(input: input, output: output, bitrate: bitrate) { fraction in
            let percent = Int(fraction * 100)
            if percent > lastPercent {
                lastPercent = percent
                progress(percent)
            }
        }
    }

    // MARK: Destino

    var downloadsFolder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
    }

    /// Pasta de saída e se foi preciso cair para Downloads (pasta do original sem permissão de escrita).
    private func outputFolder(for source: URL) -> (URL, Bool) {
        let preferred: URL
        switch destination {
        case .sameFolder: preferred = source.deletingLastPathComponent()
        case .downloads: preferred = downloadsFolder
        case .custom: preferred = customFolder ?? source.deletingLastPathComponent()
        }
        if FileManager.default.isWritableFile(atPath: preferred.path) { return (preferred, false) }
        return (downloadsFolder, preferred != downloadsFolder)
    }

    /// "musica.mp3", ou "musica 2.mp3", "musica 3.mp3"… — nunca sobrescreve nada.
    private func reserveOutputURL(for source: URL, in folder: URL) -> URL {
        let base = source.deletingPathExtension().lastPathComponent
        var candidate = folder.appendingPathComponent(base + ".mp3")
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) || reservedOutputs.contains(candidate.path) {
            candidate = folder.appendingPathComponent("\(base) \(n).mp3")
            n += 1
        }
        reservedOutputs.insert(candidate.path)
        return candidate
    }

    func chooseCustomFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Escolher"
        panel.message = "Onde salvar os MP3"
        panel.directoryURL = customFolder ?? downloadsFolder
        if panel.runModal() == .OK, let url = panel.url {
            customFolder = url
            destination = .custom
        }
    }

    // MARK: Dock

    private func updateDockBadge() {
        let remaining = items.filter { $0.status == .queued || $0.isConverting }.count
        NSApp.dockTile.badgeLabel = isRunning && remaining > 0 ? "\(remaining)" : nil
    }

    func reveal(_ items: [ConversionItem]) {
        let urls = items.compactMap(\.output)
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }
}
