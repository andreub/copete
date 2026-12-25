import AppKit
import CopeteCore

/// The `copete` command. Everything it touches is injected, so that tests never use the real history.
public struct Tool {
    /// Opens the history, unlocked. If it cannot ask the user for that (`mayAsk`), it fails.
    public var openStore: (_ mayAsk: Bool) throws -> ClipStore
    public var pasteboard: NSPasteboard
    public var defaults: UserDefaults
    public var input: () -> Data?
    public var output: (Data) -> Void
    public var errorOutput: (String) -> Void
    public var outputIsTerminal: Bool
    /// Tells the app that the history or the settings have changed.
    public var notifyApp: () -> Void
    public var openPanel: () throws -> Void
    public var lock: () throws -> Void
    public var unlock: () throws -> Void
    public var home: URL
    public var environment: [String: String]

    public init(store: @escaping (_ mayAsk: Bool) throws -> ClipStore, pasteboard: NSPasteboard, defaults: UserDefaults,
                input: @escaping () -> Data?, output: @escaping (Data) -> Void,
                errorOutput: @escaping (String) -> Void, outputIsTerminal: Bool,
                notifyApp: @escaping () -> Void, openPanel: @escaping () throws -> Void,
                lock: @escaping () throws -> Void, unlock: @escaping () throws -> Void,
                home: URL, environment: [String: String]) {
        openStore = store
        self.pasteboard = pasteboard
        self.defaults = defaults
        self.input = input
        self.output = output
        self.errorOutput = errorOutput
        self.outputIsTerminal = outputIsTerminal
        self.notifyApp = notifyApp
        self.openPanel = openPanel
        self.lock = lock
        self.unlock = unlock
        self.home = home
        self.environment = environment
    }

    struct Failure: Error {
        let message: String
        var code: Int32 = 1
        static func usage(_ message: String) -> Failure {
            Failure(message: tr("\(message)\nTry: copete --help", "\(message)\nPrueba: copete --help"), code: 2)
        }
    }

    public static let help = tr(englishHelp, spanishHelp)

    private static let englishHelp = """
        Usage: copete                       Show the history; ▸ is what is on the clipboard
               copete ID [--plain]          Put that clip on the clipboard
               ... | copete                 Copy the input to the clipboard, like pbcopy
               copete <command> [options]

          list [text] [-n N] [--json]    List the clips, most recent first (20 by default)
          get ID [-o FILE]               Write the content of a clip
          copy ID [--plain]              Same as "copete ID" (--plain: without formatting)
          add [text] [--name NAME]       Save a clip; without text, read standard input
          rename ID [name]               Change the name; without a name, remove it
          pin ID...                      Pin clips
          unpin ID...                    Unpin clips
          delete ID...                   Delete clips
          clear --yes                    Delete the whole history except pinned clips
          private [on|off|status]        Switch private mode; status only shows it
          lock                           Lock an encrypted history until you unlock it again
          unlock                         Unlock it in the open app, with Touch ID or your password
          open                           Open the panel
          completion install             Set up completion with the Tab key in your shell
          completion zsh|bash|fish       Only write the completion script
          -h, --help                     Show this help

        ID is the number shown by "list": 1 is always the last clip copied or used, so the
        numbers change when you copy. For scripts, id:N (from "add" or "list --json") does not.
        In the list, * is a pinned clip and ▸ the one on the clipboard.
        Use -- before a text that starts with a hyphen.
        If the history is encrypted, it may ask for Touch ID or your password.

        """

    private static let spanishHelp = """
        Uso: copete                         Muestra el historial; ▸ es lo que hay en el portapapeles
             copete ID [--plain]            Pone ese clip en el portapapeles
             ... | copete                   Copia la entrada al portapapeles, como pbcopy
             copete <orden> [opciones]

          list [texto] [-n N] [--json]   Lista los clips, el más reciente primero (20 por defecto)
          get ID [-o FICHERO]            Escribe el contenido de un clip
          copy ID [--plain]              Lo mismo que «copete ID» (--plain: sin formato)
          add [texto] [--name NOMBRE]    Guarda un clip; sin texto, lee la entrada estándar
          rename ID [nombre]             Cambia el nombre; sin nombre, lo quita
          pin ID...                      Fija clips
          unpin ID...                    Suelta clips
          delete ID...                   Borra clips
          clear --yes                    Borra todo el historial menos los clips fijados
          private [on|off|status]        Cambia el modo privado; status solo dice cómo está
          lock                           Bloquea un historial cifrado hasta que lo desbloquees
          unlock                         Lo desbloquea en la app abierta, con Touch ID o tu contraseña
          open                           Abre el panel de Copete
          completion install             Activa el autocompletado con el tabulador en tu terminal
          completion zsh|bash|fish       Solo escribe el script de autocompletado
          -h, --help                     Muestra esta ayuda

        ID es el número que muestra «list»: 1 es siempre el último copiado o usado, así que los
        números cambian al copiar. Para scripts, id:N (de «add» o «list --json») no cambia.
        En la lista, * es un clip fijado y ▸ el que hay en el portapapeles.
        Usa -- antes de un texto que empiece por guion.
        Si el historial está cifrado, puede pedir Touch ID o tu contraseña.

        """

    /// Returns the exit code: 0 done, 1 failed, 2 wrong usage.
    public func run(_ arguments: [String]) -> Int32 {
        do {
            try execute(arguments)
            return 0
        } catch let failure as Failure {
            errorOutput("copete: \(failure.message)\n")
            return failure.code
        } catch {
            errorOutput("copete: \(error)\n")
            return 1
        }
    }

    private func execute(_ arguments: [String]) throws {
        if arguments.prefix(while: { $0 != "--" }).contains(where: { $0 == "-h" || $0 == "--help" }) {
            return write(Self.help)
        }
        // Without input, for example from /dev/null in a script, it lists the history as usual.
        if arguments.isEmpty, let data = input(), !data.isEmpty { return try copyInput(data) }
        let command = arguments.first ?? "list"
        var rest = Arguments(Array(arguments.dropFirst()))
        switch command {
        case "list", "ls": try list(&rest)
        case "get": try get(&rest)
        case "copy": try copy(&rest)
        case "add": try add(&rest)
        case "rename": try rename(&rest)
        case "pin", "unpin":
            try change(&rest) { try $0.setPinned(command == "pin", id: $1.id) }
        case "delete", "rm":
            try change(&rest) {
                try $0.delete(id: $1.id)
                if outputIsTerminal { write(tr("Deleted: \(Self.printable($1.title))\n", "Borrado: \(Self.printable($1.title))\n")) }
            }
        case "clear":
            let confirmed = rest.flag("--yes")
            try rest.finish(maximum: 0)
            guard confirmed else {
                throw Failure.usage(tr("this deletes the history (except pinned clips). Confirm it with: copete clear --yes", "esto borra el historial (menos lo fijado). Confírmalo con: copete clear --yes"))
            }
            try store().clearUnpinned()
            notifyApp()
        case "private": try privateMode(&rest)
        case "open":
            try rest.finish(maximum: 0)
            try openPanel()
        case "lock":
            try rest.finish(maximum: 0)
            try lock()
            if outputIsTerminal { write(tr("History locked\n", "Historial bloqueado\n")) }
        case "unlock":
            try rest.finish(maximum: 0)
            try unlock()
            if outputIsTerminal { write(tr("History unlocked\n", "Historial desbloqueado\n")) }
        case "completion": try completion(&rest)
        case "__ids": // For the completion scripts. The Tab key must not bring up Touch ID.
            for (index, clip) in try openStore(false).all(pinnedFirst: false).prefix(100).enumerated() { write("\(index + 1)\t\(Self.printable(String(clip.title.prefix(60))))\n") }
        case "help": write(Self.help)
        case _ where Int(command) != nil || command == "last" || command.hasPrefix("id:"):
            var all = Arguments(arguments)
            try copy(&all)
        default: throw Failure.usage(tr("unknown command: \(command)", "no conozco la orden «\(command)»"))
        }
    }

    // MARK: - Commands

    private func list(_ arguments: inout Arguments) throws {
        let json = arguments.flag("--json")
        var limit = 20
        if let value = try arguments.option("-n") {
            guard let number = Int(value), number > 0 else { throw Failure.usage(tr("-n needs a number greater than 0", "-n necesita un número mayor que 0")) }
            limit = number
        }
        let query = try arguments.finish().joined(separator: " ")
        let current = Shared.currentClip(on: pasteboard, defaults: defaults)
        let all = try store().all(pinnedFirst: false)
        // The numbers are those of the whole history, also when searching.
        let numbers = Dictionary(uniqueKeysWithValues: all.enumerated().map { ($1.id, $0 + 1) })
        let clips = ClipSearch.filter(all, query: query).prefix(limit)
        if json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            encoder.dateEncodingStrategy = .iso8601
            output(try encoder.encode(clips.map { ClipRecord($0, number: numbers[$0.id] ?? 0, current: $0.id == current) }) + Data("\n".utf8))
            return
        }
        if clips.isEmpty, outputIsTerminal {
            return write(query.isEmpty ? tr("The history is empty\n", "El historial está vacío\n") : tr("No results\n", "Sin resultados\n"))
        }
        let width = clips.map { String(numbers[$0.id] ?? 0).count }.max() ?? 0
        for clip in clips {
            let number = String(numbers[clip.id] ?? 0)
            let padding = String(repeating: " ", count: width - number.count)
            write("\(clip.id == current ? "▸" : " ") \(padding)\(number) \(clip.pinned ? "*" : " ") \(Self.printable(clip.title))\n")
        }
    }

    private func get(_ arguments: inout Arguments) throws {
        let file = try arguments.option("-o")
        let store = try store()
        let clip = try oneClip(&arguments, in: store)
        let isImage = clip.imageSize != nil
        let data = isImage ? try store.image(id: clip.id) ?? Data() : Data(clip.text.utf8)
        if let file {
            do { try data.write(to: URL(filePath: file), options: .withoutOverwriting) } catch CocoaError.fileWriteFileExists {
                throw Failure(message: tr("\(file) already exists", "\(file) ya existe"))
            }
        } else if isImage, outputIsTerminal {
            throw Failure(message: tr("that clip is an image: use -o image.png or redirect the output", "el clip \(clip.id) es una imagen: usa -o imagen.png o redirige la salida"))
        } else {
            output(data)
            if outputIsTerminal, !clip.text.hasSuffix("\n") { write("\n") }
        }
    }

    private func copy(_ arguments: inout Arguments) throws {
        let plain = arguments.flag("--plain")
        let store = try store()
        let clip = try oneClip(&arguments, in: store)
        if !clip.files.isEmpty {
            ClipboardMonitor.put(files: clip.files, on: pasteboard)
        } else if clip.imageSize != nil {
            guard let png = try store.image(id: clip.id) else { throw Failure(message: tr("the image is missing", "falta la imagen")) }
            ClipboardMonitor.put(png: png, on: pasteboard)
        } else {
            let rich = plain ? nil : try store.richData(id: clip.id)
            ClipboardMonitor.put(text: clip.text, rtf: rich?.rtf, html: rich?.html, on: pasteboard)
        }
        Shared.setCurrentClip(clip.id, on: pasteboard, defaults: defaults)
        try store.moveToTop(id: clip.id)
        if outputIsTerminal { write(tr("Copied: \(Self.printable(clip.title))\n", "Copiado: \(Self.printable(clip.title))\n")) }
        notifyApp()
    }

    /// Works like pbcopy: silent, and with the text exactly as it came. It is not marked as Copete's own,
    /// so the app records it like any other copy, with its rules for private mode and excluded apps.
    private func copyInput(_ data: Data) throws {
        if let text = String(data: data, encoding: .utf8) {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        } else if let image = CapturedImage(data: data) {
            pasteboard.clearContents()
            pasteboard.setData(image.png, forType: .png)
        } else {
            throw Failure(message: invalidInput)
        }
    }

    private var invalidInput: String {
        tr("the input is neither text nor a valid image of up to 20 MB", "la entrada no es texto ni una imagen válida de hasta 20 MB")
    }

    private func add(_ arguments: inout Arguments) throws {
        let name = try arguments.option("--name")
        let words = try arguments.finish()
        guard !defaults.bool(forKey: "privateMode") else {
            throw Failure(message: tr("private mode is on: nothing is saved", "el modo privado está activo: no se guarda nada"))
        }
        var clip = CapturedClip(text: words.joined(separator: " "), sourceName: "copete")
        if words.isEmpty {
            guard let data = input() else { throw Failure.usage(tr("write a text or pass it through standard input", "escribe un texto o pásalo por la entrada estándar")) }
            if let text = String(data: data, encoding: .utf8) {
                clip.text = text.hasSuffix("\n") ? String(text.dropLast()) : text // As $(...) does in the shell.
            } else if let image = CapturedImage(data: data) {
                clip.image = image
            } else {
                throw Failure(message: invalidInput)
            }
        }
        if clip.image == nil {
            guard !clip.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw Failure(message: tr("the text is empty", "el texto está vacío"))
            }
            guard clip.text.utf8.count <= RecordingPolicy.maximumBytes else {
                throw Failure(message: tr("the text is over 1 MB", "el texto pasa de 1 MB"))
            }
        }
        let limit = defaults.integer(forKey: "limit")
        let store = try store()
        try store.add(clip, limit: limit > 0 ? limit : Shared.defaultLimit)
        guard let id = try store.newestID() else { throw Failure(message: tr("it could not be saved", "no se ha podido guardar")) }
        if let name { try store.update(id: id, name: name, text: nil) }
        notifyApp()
        write("id:\(id)\n")
    }

    private func rename(_ arguments: inout Arguments) throws {
        let words = try arguments.finish()
        guard let first = words.first else { throw Failure.usage(tr("the ID is missing", "falta el ID")) }
        let store = try store()
        let clip = try find([first], in: store)[0]
        try store.update(id: clip.id, name: words.dropFirst().joined(separator: " "), text: nil)
        notifyApp()
    }

    private func change(_ arguments: inout Arguments, _ action: (ClipStore, Clip) throws -> Void) throws {
        let ids = try arguments.finish()
        guard !ids.isEmpty else { throw Failure.usage(tr("the ID is missing", "falta el ID")) }
        let store = try store()
        // Finds them all before changing any.
        for clip in try find(ids, in: store) { try action(store, clip) }
        notifyApp()
    }

    private func privateMode(_ arguments: inout Arguments) throws {
        let value = try arguments.finish(maximum: 1).first
        let current = defaults.bool(forKey: "privateMode")
        let new: Bool
        switch value {
        case nil, "toggle": new = !current
        case "status": return write(current ? "on\n" : "off\n")
        case "on": new = true
        case "off": new = false
        default: throw Failure.usage(tr("private takes on, off or status", "private admite on, off o status"))
        }
        defaults.set(new, forKey: "privateMode")
        defaults.synchronize() // The app reads it as soon as it is notified.
        notifyApp()
        write(new ? "on\n" : "off\n")
    }

    private func completion(_ arguments: inout Arguments) throws {
        let words = try arguments.finish(maximum: 2)
        guard words.first == "install" else {
            guard words.count == 1, let script = Completion.script(words[0]) else {
                throw Failure.usage(tr("completion takes install, zsh, bash or fish", "completion admite install, zsh, bash o fish"))
            }
            return write(script)
        }
        let shell = words.count == 2 ? words[1] : URL(filePath: environment["SHELL"] ?? "").lastPathComponent
        guard Completion.shells.contains(shell) else {
            throw Failure.usage(tr("unknown shell: \(shell). Try: copete completion install zsh", "no conozco la terminal «\(shell)»; prueba: copete completion install zsh"))
        }
        let (file, changed) = try Completion.install(shell: shell, home: home, environment: environment)
        write(changed
            ? tr("Completion for \(shell) set up in \(file.path)\nOpen a new terminal to use it.\n", "Autocompletado de \(shell) activado en \(file.path)\nAbre una terminal nueva para usarlo.\n")
            : tr("Completion for \(shell) was already set up in \(file.path)\n", "El autocompletado de \(shell) ya estaba activado en \(file.path)\n"))
    }

    // MARK: - Helpers

    private func oneClip(_ arguments: inout Arguments, in store: ClipStore) throws -> Clip {
        let ids = try arguments.finish(maximum: 1)
        guard !ids.isEmpty else { throw Failure.usage(tr("the ID is missing", "falta el ID")) }
        return try find(ids, in: store)[0]
    }

    private func find(_ ids: [String], in store: ClipStore) throws -> [Clip] {
        let clips = try store.all(pinnedFirst: false)
        return try ids.map { text in
            let clip: Clip? = if text.hasPrefix("id:") {
                clips.first { "id:\($0.id)" == text }
            } else if let number = text == "last" ? 1 : Int(text), clips.indices.contains(number - 1) {
                clips[number - 1]
            } else { nil }
            guard let clip else { throw Failure(message: tr("there is no clip \(text)", "no existe el clip «\(text)»")) }
            return clip
        }
    }

    private func store() throws -> ClipStore { try openStore(true) }

    private func write(_ text: String) { output(Data(text.utf8)) }

    /// Copied text can contain escape sequences that would control the terminal.
    static func printable(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map {
            $0.properties.generalCategory == .control ? " " : $0
        }))
    }
}

struct Arguments {
    private var words: [String]
    private var literal: [String] = []

    init(_ arguments: [String]) {
        let parts = arguments.split(separator: "--", maxSplits: 1, omittingEmptySubsequences: false)
        words = parts.first.map(Array.init) ?? []
        if parts.count == 2 { literal = Array(parts[1]) }
    }

    mutating func flag(_ name: String) -> Bool {
        guard let index = words.firstIndex(of: name) else { return false }
        words.remove(at: index)
        return true
    }

    mutating func option(_ name: String) throws -> String? {
        guard let index = words.firstIndex(of: name) else { return nil }
        guard index + 1 < words.count else { throw Tool.Failure.usage(tr("\(name) needs a value", "\(name) necesita un valor")) }
        let value = words[index + 1]
        words.removeSubrange(index...index + 1)
        return value
    }

    /// The remaining words. Call it once all the options have been read.
    @discardableResult func finish(maximum: Int = .max) throws -> [String] {
        if let unknown = words.first(where: { $0.hasPrefix("-") && $0 != "-" }) {
            throw Tool.Failure.usage(tr("unknown option: \(unknown)", "no conozco la opción \(unknown)"))
        }
        let all = words + literal
        guard all.count <= maximum else { throw Tool.Failure.usage(tr("unexpected argument: \(all[maximum])", "sobra «\(all[maximum])»")) }
        return all
    }
}

private struct ClipRecord: Encodable {
    /// Changes when other clips are copied or used.
    let number: Int
    /// Never changes.
    let id: Int64
    let type: String
    let title: String
    let name: String?
    let text: String?
    let files: [String]?
    let width: Int?
    let height: Int?
    let source: String?
    let date: Date
    let pinned: Bool
    /// It is on the pasteboard now.
    let current: Bool

    init(_ clip: Clip, number: Int, current: Bool) {
        self.number = number
        self.current = current
        id = clip.id
        type = !clip.files.isEmpty ? "files" : clip.imageSize != nil ? "image" : "text"
        title = clip.title
        name = clip.name
        text = type == "text" ? clip.text : nil
        files = type == "files" ? clip.files : nil
        width = clip.imageSize?.width
        height = clip.imageSize?.height
        source = clip.sourceName
        date = clip.date
        pinned = clip.pinned
    }
}
