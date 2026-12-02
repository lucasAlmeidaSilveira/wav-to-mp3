import AudioConverterCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: ConverterModel
    @State private var dropTargeted = false
    @State private var selection: Set<ConversionItem.ID> = []

    var body: some View {
        Group {
            if model.items.isEmpty {
                EmptyDropView(targeted: dropTargeted) { model.showImporter = true }
            } else {
                fileList
            }
        }
        .frame(minWidth: 560, minHeight: 400)
        .overlay {
            if dropTargeted && !model.items.isEmpty {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 5]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted, perform: handleDrop)
        .safeAreaInset(edge: .bottom, spacing: 0) { BottomBar(model: model) }
        .toolbar { toolbar }
        .navigationTitle("Áudio para MP3")
        .navigationSubtitle("100% local · nada sai do seu Mac")
        .fileImporter(isPresented: $model.showImporter, allowedContentTypes: Self.importTypes,
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.add(urls) }
        }
    }

    private var fileList: some View {
        List(selection: $selection) {
            ForEach(model.items) { item in
                ItemRow(item: item, model: model)
                    .tag(item.id)
            }
        }
        .listStyle(.inset)
        .contextMenu(forSelectionType: ConversionItem.ID.self) { ids in
            let chosen = model.items.filter { ids.contains($0.id) }
            Button("Mostrar no Finder") { model.reveal(chosen) }
                .disabled(!chosen.contains(where: \.isDone))
            Button("Abrir") { chosen.compactMap(\.output).forEach { NSWorkspace.shared.open($0) } }
                .disabled(!chosen.contains(where: \.isDone))
            Divider()
            Button("Remover da lista") { chosen.forEach(model.remove) }
                .disabled(chosen.allSatisfy(\.isConverting))
        } primaryAction: { ids in
            model.reveal(model.items.filter { ids.contains($0.id) })
        }
        .onDeleteCommand {
            model.items.filter { selection.contains($0.id) }.forEach(model.remove)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Picker("Qualidade", selection: $model.bitrate) {
                ForEach(MP3Converter.bitrates, id: \.self) { kbps in
                    Text(Format.bitrateLabel(kbps)).tag(kbps)
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .help("Qualidade (bitrate) do MP3")
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.showImporter = true } label: {
                Label("Adicionar arquivos", systemImage: "plus")
            }
            .help("Adicionar arquivos ou pastas (⌘O)")
        }
        ToolbarItem(placement: .primaryAction) {
            if model.isRunning {
                Button { model.stop() } label: {
                    Label("Parar", systemImage: "stop.fill").labelStyle(.titleAndIcon)
                }
                .help("Interromper as conversões (⌘.)")
            } else {
                Button { model.convertAll() } label: {
                    Label("Converter tudo", systemImage: "play.fill").labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canConvert)
                .help("Converter todos os arquivos da lista (⌘↩)")
            }
        }
    }

    // MARK: Arquivos soltos na janela

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let collector = DropCollector(count: providers.count) { [model] urls in model.add(urls) }
        for (index, provider) in providers.enumerated() {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                Task { @MainActor in collector.receive(url, at: index) }
            }
        }
        return !providers.isEmpty
    }

    static let importTypes: [UTType] = {
        var types: [UTType] = [.audio, .folder]
        for ext in MP3Converter.inputExtensions {
            if let type = UTType(filenameExtension: ext), !types.contains(type) { types.append(type) }
        }
        return types
    }()
}

/// Junta as URLs de vários arquivos soltos de uma vez, mantendo a ordem em que vieram.
@MainActor
private final class DropCollector {
    private var urls: [URL?]
    private var pending: Int
    private let completion: ([URL]) -> Void

    init(count: Int, completion: @escaping ([URL]) -> Void) {
        urls = Array(repeating: nil, count: count)
        pending = count
        self.completion = completion
    }

    func receive(_ url: URL?, at index: Int) {
        urls[index] = url
        pending -= 1
        if pending == 0 { completion(urls.compactMap { $0 }) }
    }
}

// MARK: - Estado vazio

private struct EmptyDropView: View {
    let targeted: Bool
    let choose: () -> Void

    private let formats = ["WAV", "MP3", "M4A", "AAC", "OGG", "OPUS · WhatsApp", "FLAC", "WEBM", "AIFF", "CAF"]

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: targeted ? "arrow.down.circle.fill" : "waveform")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(targeted ? Color.accentColor : .secondary)
                .contentTransition(.symbolEffect(.replace))
            VStack(spacing: 6) {
                Text("Arraste seus arquivos de áudio aqui")
                    .font(.title2.weight(.semibold))
                Text("ou escolha arquivos e pastas · pode ser vários de uma vez")
                    .foregroundStyle(.secondary)
            }
            Button("Escolher arquivos…", action: choose)
                .controlSize(.large)
            FlowLayout(spacing: 6) {
                ForEach(formats, id: \.self) { format in
                    Text(format)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.quaternary.opacity(0.6), in: Capsule())
                }
            }
            .frame(maxWidth: 420)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(targeted ? Color.accentColor : Color.secondary.opacity(0.35),
                              style: StrokeStyle(lineWidth: 2, dash: [9, 6]))
                .background(targeted ? Color.accentColor.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 18))
                .padding(20)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: choose)
        .animation(.easeOut(duration: 0.15), value: targeted)
    }
}

/// Quebra os "chips" de formato em linhas, centralizados.
private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.midX - row.width / 2
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (indices: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width && !current.indices.isEmpty {
                rows.append(current)
                current = ([index], size.width, size.height)
            } else {
                current = (current.indices + [index], needed, max(current.height, size.height))
            }
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

// MARK: - Linha da lista

private struct ItemRow: View {
    let item: ConversionItem
    let model: ConverterModel
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            statusIcon
                .font(.title2)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.outputName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                detail
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 5)
        .onHover { hovering = $0 }
    }

    @ViewBuilder private var statusIcon: some View {
        switch item.status {
        case .queued:
            Image(systemName: "music.note").foregroundStyle(.secondary)
        case .converting:
            Image(systemName: "waveform").foregroundStyle(Color.accentColor)
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
    }

    @ViewBuilder private var detail: some View {
        switch item.status {
        case .queued:
            Text(["Na fila", item.sourceKind, Format.bytes(item.sourceSize)].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.callout).foregroundStyle(.secondary)
        case .converting(let fraction):
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .frame(maxWidth: 320)
        case .done(let report):
            Text(Format.summary(report, item: item))
                .font(.callout).foregroundStyle(.secondary)
                .lineLimit(1)
                .help(item.output?.path ?? "")
        case .failed(let message):
            Text("Falha: \(message)")
                .font(.callout).foregroundStyle(.red)
                .lineLimit(2)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch item.status {
        case .converting(let fraction):
            Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        case .done:
            Button { model.reveal([item]) } label: {
                Label("Mostrar no Finder", systemImage: "magnifyingglass")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Mostrar no Finder")
            removeButton
        default:
            removeButton
        }
    }

    private var removeButton: some View {
        Button { model.remove(item) } label: {
            Label("Remover", systemImage: "xmark.circle.fill")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .foregroundStyle(.tertiary)
        .opacity(hovering ? 1 : 0)
        .help("Remover da lista")
    }
}

// MARK: - Barra inferior

private struct BottomBar: View {
    @Bindable var model: ConverterModel

    var body: some View {
        HStack(spacing: 10) {
            Text("Salvar em").foregroundStyle(.secondary)
            Menu {
                Picker("Salvar em", selection: $model.destination) {
                    Label("Mesma pasta do original", systemImage: "folder").tag(Destination.sameFolder)
                    Label("Downloads", systemImage: "arrow.down.circle").tag(Destination.downloads)
                    if let folder = model.customFolder {
                        Label(folder.lastPathComponent, systemImage: "folder.badge.gearshape").tag(Destination.custom)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Divider()
                Button("Escolher pasta…") { model.chooseCustomFolder() }
            } label: {
                Label(destinationName, systemImage: destinationIcon)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()

            if !model.items.isEmpty {
                Text(summary)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button("Limpar") { model.clear() }
                    .disabled(model.items.allSatisfy(\.isConverting))
            }
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var destinationName: String {
        switch model.destination {
        case .sameFolder: "Mesma pasta do original"
        case .downloads: "Downloads"
        case .custom: model.customFolder?.lastPathComponent ?? "Pasta escolhida"
        }
    }

    private var destinationIcon: String {
        switch model.destination {
        case .sameFolder: "folder"
        case .downloads: "arrow.down.circle"
        case .custom: "folder.badge.gearshape"
        }
    }

    private var summary: String {
        let total = model.items.count
        return "\(total) \(total == 1 ? "arquivo" : "arquivos") · \(model.doneCount) \(model.doneCount == 1 ? "pronto" : "prontos")"
    }
}
