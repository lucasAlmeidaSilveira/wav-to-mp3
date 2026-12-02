import AppKit
import SwiftUI

@main
struct AudioParaMP3App: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Áudio para MP3", id: "main") {
            ContentView(model: appDelegate.model)
        }
        .defaultSize(width: 720, height: 540)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("Sobre o Áudio para MP3") { AppDelegate.showAbout() }
            }
            CommandGroup(replacing: .newItem) {
                Button("Adicionar arquivos…") { appDelegate.model.showImporter = true }
                    .keyboardShortcut("o")
            }
            CommandGroup(after: .newItem) {
                Divider()
                Button("Converter tudo") { appDelegate.model.convertAll() }
                    .keyboardShortcut(.return)
                    .disabled(!appDelegate.model.canConvert)
                Button("Parar") { appDelegate.model.stop() }
                    .keyboardShortcut(".")
                    .disabled(!appDelegate.model.isRunning)
                Divider()
                Button("Limpar lista") { appDelegate.model.clear() }
                    .keyboardShortcut(.delete, modifiers: [.command, .shift])
                    .disabled(appDelegate.model.items.isEmpty)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = ConverterModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // Só no build de debug: AUDIOPARAMP3_AUTOCONVERT=1 aperta "Converter tudo" sozinho,
        // para testar a interface sem precisar clicar (open -a … --env AUDIOPARAMP3_AUTOCONVERT=1).
        if ProcessInfo.processInfo.environment["AUDIOPARAMP3_AUTOCONVERT"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.model.convertAll() }
        }
        #endif
    }

    /// Arquivos abertos pelo Finder ("Abrir com"), ou soltos no ícone do Dock.
    func application(_ application: NSApplication, open urls: [URL]) {
        model.add(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Com conversões em andamento, pergunta antes de sair e cancela direito (sem deixar arquivo temporário).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.isRunning else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Há conversões em andamento"
        alert.informativeText = "Se sair agora, os arquivos que estão sendo convertidos não serão salvos."
        alert.addButton(withTitle: "Sair")
        alert.addButton(withTitle: "Cancelar")
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        model.stop { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    static func showAbout() {
        let credits = NSMutableAttributedString(
            string: "Converte áudio para MP3 inteiramente no seu Mac: sem servidor, sem upload, sem internet.\n\n",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        credits.append(NSAttributedString(string: "Codificação MP3 com o LAME 4.0 (LGPL)", attributes: [
            .font: NSFont.systemFont(ofSize: 11),
            .link: URL(string: "https://lame.sourceforge.io")!,
        ]))
        credits.append(NSAttributedString(
            string: " · leitura dos formatos pelo Core Audio do macOS.",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]))
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        credits.addAttribute(.paragraphStyle, value: centered, range: NSRange(location: 0, length: credits.length))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate()
    }
}
