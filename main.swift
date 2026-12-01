import AppKit
import UniformTypeIdentifiers

let files = FileManager.default
let appName = "RSLogix Micro"
let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent(appName, isDirectory: true)
let logs = files.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/\(appName)", isDirectory: true)
let environment = support.appendingPathComponent("Environment", isDirectory: true)

struct LaunchError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct WineEnvironment {
    let directory: URL
    var prefix: URL { directory.appendingPathComponent("prefix") }
    var engine: URL { directory.appendingPathComponent("Wine Devel.app") }
    var bin: URL { engine.appendingPathComponent("Contents/Resources/wine/bin") }
    var wine: URL { bin.appendingPathComponent("wine") }
    var editor: URL {
        prefix.appendingPathComponent("drive_c/Program Files (x86)/Rockwell Software/RSLogix Micro English/Rs500.exe")
    }

    var variables: [String: String] {
        var values = ProcessInfo.processInfo.environment
        for key in ["WINEARCH", "WINELOADER", "WINESERVER", "WINEDLLPATH", "WINEDLLOVERRIDES"] {
            values.removeValue(forKey: key)
        }
        values["WINEPREFIX"] = prefix.path
        values["WINEDEBUG"] = "fixme-all"
        values["PATH"] = "\(bin.path):/usr/bin:/bin:/usr/sbin:/sbin"
        return values
    }

    func validate() throws {
        guard files.isExecutableFile(atPath: wine.path),
              files.isExecutableFile(atPath: bin.appendingPathComponent("wineserver").path) else {
            throw LaunchError("Moteur Wine 11.21 introuvable. Importe l’environnement testé.")
        }
        let editorDirectory = editor.deletingLastPathComponent()
        let required = ["Rs500.exe", "gkc1.dll", "Gkc2.dll", "RSLGX_CT.dll", "RSLGX_DB.DLL", "RSwl032.dll"]
        let missing = required.filter {
            !files.isReadableFile(atPath: editorDirectory.appendingPathComponent($0).path)
        }
        guard missing.isEmpty else {
            throw LaunchError("Fichiers requis manquants : \(missing.joined(separator: ", ")).")
        }
    }
}

func runAndWait(_ executable: URL, _ arguments: [String], environment: [String: String]? = nil,
                output: FileHandle) throws {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.environment = environment
    process.standardOutput = output
    process.standardError = output
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw LaunchError("\(executable.lastPathComponent) a quitté avec le statut \(process.terminationStatus).")
    }
}

func startLog(_ operation: String) throws -> (URL, FileHandle) {
    try files.createDirectory(at: logs, withIntermediateDirectories: true,
                              attributes: [.posixPermissions: 0o700])
    let url = logs.appendingPathComponent("\(operation)-\(UUID().uuidString.prefix(8)).log")
    guard files.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
        throw LaunchError("Impossible de créer le journal.")
    }
    return (url, try FileHandle(forWritingTo: url))
}

@MainActor final class Launcher: NSObject, NSApplicationDelegate {
    let current = WineEnvironment(directory: environment)
    let status = NSTextField(wrappingLabelWithString: "")
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 296),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    var editors = [Int32: Process]()
    var pending = [URL]()
    var working = false
    var receivedOpen = false
    lazy var launchButton = NSButton(title: "Démarrer RSLogix", target: self, action: #selector(launch))
    lazy var projectButton = NSButton(title: "Ouvrir un projet .RSS…", target: self, action: #selector(chooseProject))
    lazy var importButton = NSButton(title: "Importer l’environnement…", target: self, action: #selector(chooseEnvironment))
    lazy var repairButton = NSButton(title: "Réparer Wine", target: self, action: #selector(repair))
    lazy var associateButton = NSButton(title: "Associer les fichiers .RSS…", target: self, action: #selector(associate))

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = appName
        window.isReleasedWhenClosed = false
        let heading = NSTextField(labelWithString: appName)
        heading.font = .systemFont(ofSize: 22, weight: .semibold)
        let logButton = NSButton(title: "Afficher les journaux", target: self, action: #selector(showLogs))
        let controls = NSStackView(views: [
            heading, status, launchButton, projectButton, associateButton,
            NSStackView(views: [importButton, repairButton, logButton])
        ])
        controls.orientation = .vertical
        controls.alignment = .leading
        controls.spacing = 11
        controls.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(controls)
        window.contentView = container
        NSLayoutConstraint.activate([
            controls.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            controls.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -22),
            controls.topAnchor.constraint(equalTo: container.topAnchor, constant: 19),
            status.widthAnchor.constraint(equalTo: controls.widthAnchor)
        ])
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        updateStatus()
        DispatchQueue.main.async {
            if !self.receivedOpen { self.openOrImport() }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        receivedOpen = true
        pending.append(contentsOf: urls.filter { $0.pathExtension.lowercased() == "rss" })
        openOrImport(autoLaunch: false)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil)
        if editors.isEmpty, !working { openOrImport() }
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        working ? .terminateCancel : .terminateNow
    }

    func updateStatus(_ message: String? = nil) {
        var ready = true
        var state = "Wine 11.21 • Éditeur hors ligne"
        do { try current.validate() } catch {
            ready = false
            state = error.localizedDescription
        }
        status.stringValue = message ?? state
        launchButton.isEnabled = ready && !working
        projectButton.isEnabled = ready && !working
        repairButton.isEnabled = ready && !working && editors.isEmpty
        associateButton.isEnabled = ready && !working
        importButton.isEnabled = !working && !files.fileExists(atPath: environment.path)
    }

    func openOrImport(autoLaunch: Bool = true) {
        guard !working else { return }
        if (try? current.validate()) != nil {
            let projects = pending
            pending.removeAll()
            for project in projects { openEditor(project) }
            if projects.isEmpty, autoLaunch { openEditor(nil) }
            return
        }
        let projectRoot = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let work = projectRoot.appendingPathComponent("work")
        let prefix = work.appendingPathComponent("wine-tests/prefix")
        let engine = work.appendingPathComponent("wine-engine/Wine Devel.app")
        if files.fileExists(atPath: prefix.path), files.fileExists(atPath: engine.path),
           !files.fileExists(atPath: environment.path) {
            importEnvironment(prefix: prefix, engine: engine)
        }
    }

    @objc func launch() { openEditor(nil) }

    @objc func chooseProject() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "rss") ?? .data]
        if panel.runModal() == .OK, let url = panel.url { openEditor(url) }
    }

    func openEditor(_ project: URL?) {
        guard !working else { return }
        do {
            try current.validate()
            var arguments = [current.editor.path]
            if let project {
                guard project.pathExtension.lowercased() == "rss",
                      files.isReadableFile(atPath: project.path) else {
                    throw LaunchError("Le fichier .RSS n’est pas accessible.")
                }
                let rootDrive = current.prefix.appendingPathComponent("dosdevices/z:")
                guard (try? files.destinationOfSymbolicLink(atPath: rootDrive.path)) == "/" else {
                    throw LaunchError("Le lecteur Wine Z: vers macOS est absent du préfixe.")
                }
                guard !project.path.contains("\\") else {
                    throw LaunchError("Le chemin du projet contient un caractère incompatible avec Wine.")
                }
                arguments.append("Z:" + project.path.replacingOccurrences(of: "/", with: "\\"))
            }

            let (log, buffer) = try startLog("éditeur")
            let process = Process()
            process.executableURL = current.wine
            process.arguments = arguments
            process.currentDirectoryURL = current.editor.deletingLastPathComponent()
            process.environment = current.variables
            process.standardOutput = buffer
            process.standardError = buffer
            process.terminationHandler = { [weak self] ended in
                try? buffer.close()
                DispatchQueue.main.async {
                    self?.editors.removeValue(forKey: ended.processIdentifier)
                    let result = ended.terminationStatus == 0 ? nil
                        : "RSLogix a quitté avec le statut \(ended.terminationStatus). Journal : \(log.lastPathComponent)."
                    self?.updateStatus(result)
                }
            }
            try buffer.write(contentsOf: Data("Lancement \(project?.lastPathComponent ?? "éditeur")\n".utf8))
            try process.run()
            editors[process.processIdentifier] = process
            updateStatus(project.map { "Ouverture de \($0.lastPathComponent)…" } ?? "RSLogix est en cours de démarrage…")
        } catch {
            updateStatus(error.localizedDescription)
        }
    }

    @objc func chooseEnvironment() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.message = "Choisis le dossier work qui contient wine-engine et wine-tests."
        if panel.runModal() == .OK, let folder = panel.url {
            importEnvironment(prefix: folder.appendingPathComponent("wine-tests/prefix"),
                              engine: folder.appendingPathComponent("wine-engine/Wine Devel.app"))
        }
    }

    func importEnvironment(prefix: URL, engine: URL) {
        guard !working, !files.fileExists(atPath: environment.path) else { return }
        let sourceBin = engine.appendingPathComponent("Contents/Resources/wine/bin")
        let sourceServer = sourceBin.appendingPathComponent("wineserver")
        guard files.isExecutableFile(atPath: sourceServer.path),
              files.fileExists(atPath: prefix.appendingPathComponent("system.reg").path) else {
            updateStatus("Dossier de test incomplet. Il doit contenir Wine et le préfixe installé.")
            return
        }
        working = true
        updateStatus("Ferme RSLogix dans l’environnement de test si sa fenêtre est ouverte. Import en attente…")
        DispatchQueue.global(qos: .userInitiated).async {
            let staging = support.appendingPathComponent("Import-\(UUID().uuidString)", isDirectory: true)
            do {
                let (_, output) = try startLog("import")
                defer { try? output.close() }
                var variables = ProcessInfo.processInfo.environment
                variables["WINEPREFIX"] = prefix.path
                try runAndWait(sourceServer, ["-w"], environment: variables, output: output)
                try files.createDirectory(at: staging, withIntermediateDirectories: true,
                                          attributes: [.posixPermissions: 0o700])
                let destination = WineEnvironment(directory: staging)
                let ditto = URL(fileURLWithPath: "/usr/bin/ditto")
                try runAndWait(ditto, [engine.path, destination.engine.path], output: output)
                try runAndWait(ditto, [prefix.path, destination.prefix.path], output: output)
                try destination.validate()
                try files.moveItem(at: staging, to: environment)
                DispatchQueue.main.async {
                    self.working = false
                    self.updateStatus()
                    self.openOrImport()
                }
            } catch {
                try? files.removeItem(at: staging)
                DispatchQueue.main.async {
                    self.working = false
                    self.updateStatus(error.localizedDescription)
                }
            }
        }
    }

    @objc func showLogs() {
        do {
            try files.createDirectory(at: logs, withIntermediateDirectories: true)
            NSWorkspace.shared.open(logs)
        } catch { updateStatus(error.localizedDescription) }
    }

    @objc func repair() {
        guard !working, editors.isEmpty else { return }
        let configuration = current
        working = true
        updateStatus("Actualisation du préfixe Wine…")
        DispatchQueue.global(qos: .userInitiated).async {
            var message = "Préfixe Wine actualisé. Les projets sont disponibles."
            do {
                try configuration.validate()
                let (_, output) = try startLog("réparation")
                defer { try? output.close() }
                try runAndWait(configuration.bin.appendingPathComponent("wineserver"), ["-w"],
                               environment: configuration.variables, output: output)
                try runAndWait(configuration.wine, ["wineboot", "--update"],
                               environment: configuration.variables, output: output)
            } catch { message = error.localizedDescription }
            let result = message
            DispatchQueue.main.async {
                self.working = false
                self.updateStatus(result)
                if !self.pending.isEmpty { self.openOrImport(autoLaunch: false) }
            }
        }
    }

    @objc func associate() {
        guard let type = UTType(filenameExtension: "rss") else { return }
        let warning = NSAlert()
        warning.messageText = "Ouvrir les fichiers .RSS avec RSLogix Micro ?"
        warning.informativeText = "macOS applique ce choix à tous les fichiers de ce type, y compris les flux RSS qui partagent cette extension."
        warning.addButton(withTitle: "Associer")
        warning.addButton(withTitle: "Annuler")
        guard warning.runModal() == .alertFirstButtonReturn else { return }
        NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type) { error in
            DispatchQueue.main.async {
                self.updateStatus(error?.localizedDescription ?? "RSLogix Micro est associé aux fichiers .RSS.")
            }
        }
    }
}

@main enum Main {
    @MainActor static func main() {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--check-environment" {
            do {
                try WineEnvironment(directory: URL(fileURLWithPath: CommandLine.arguments[2])).validate()
                print("Wine et RSLogix présents.")
            } catch {
                fputs(error.localizedDescription + "\n", stderr)
                exit(1)
            }
        } else {
            let app = NSApplication.shared
            app.setActivationPolicy(.regular)
            let controller = Launcher()
            app.delegate = controller
            let menu = NSMenu()
            let root = NSMenuItem()
            menu.addItem(root)
            let appMenu = NSMenu()
            appMenu.addItem(withTitle: "Quitter RSLogix Micro", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            root.submenu = appMenu
            app.mainMenu = menu
            app.run()
        }
    }
}
