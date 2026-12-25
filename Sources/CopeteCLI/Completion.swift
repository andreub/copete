import CopeteCore
import Foundation

/// Scripts that complete `copete` with the Tab key, including the clips themselves.
enum Completion {
    static let shells = ["zsh", "bash", "fish"]

    static let commands: [(name: String, summary: String)] = [
        ("list", tr("List the clips", "Lista los clips")),
        ("get", tr("Write the content of a clip", "Escribe el contenido de un clip")),
        ("copy", tr("Put a clip on the clipboard", "Pone un clip en el portapapeles")),
        ("add", tr("Save a clip", "Guarda un clip")),
        ("rename", tr("Rename a clip", "Cambia el nombre de un clip")),
        ("pin", tr("Pin clips", "Fija clips")),
        ("unpin", tr("Unpin clips", "Suelta clips")),
        ("delete", tr("Delete clips", "Borra clips")),
        ("clear", tr("Delete the history except pinned clips", "Borra el historial menos los clips fijados")),
        ("private", tr("Turn private mode on or off", "Activa o desactiva el modo privado")),
        ("lock", tr("Lock the encrypted history", "Bloquea el historial cifrado")),
        ("unlock", tr("Unlock the encrypted history", "Desbloquea el historial cifrado")),
        ("open", tr("Open the panel", "Abre el panel de Copete")),
        ("completion", tr("Shell completion", "Autocompletado de la terminal")),
    ]

    static func script(_ shell: String) -> String? {
        let names = commands.map(\.name).joined(separator: " ")
        switch shell {
        case "zsh":
            return """
                #compdef copete
                _copete() {
                    local -a items
                    if (( CURRENT == 2 )) && [[ -z $words[2] ]]; then
                        # Tab goes through the history and Enter copies the chosen clip at once. Enter goes
                        # back to normal afterwards, for the menus of other commands.
                        zmodload -i zsh/complist
                        if (( ! $+_copete_enter )); then
                            typeset -g _copete_enter="${$(bindkey -M menuselect '^M')##* }"
                            autoload -Uz add-zsh-hook
                            add-zsh-hook precmd _copete_restore_enter
                        fi
                        bindkey -M menuselect '^M' .accept-line
                        _copete_clips
                        return
                    fi
                    if (( CURRENT == 2 )); then
                        items=(
                \(commands.map { "            '\($0.name):\($0.summary)'" }.joined(separator: "\n"))
                        )
                        _describe -V 'command' items
                        return
                    fi
                    case "$words[2] $words[CURRENT]" in
                        'list -'*) compadd -- -n --json; return ;;
                        'get -'*) compadd -- -o; return ;;
                        'copy -'*) compadd -- --plain; return ;;
                        'add -'*) compadd -- --name; return ;;
                        'clear '*) compadd -- --yes; return ;;
                    esac
                    case $words[2] in
                        private) (( CURRENT == 3 )) && compadd -- on off status ;;
                        completion) (( CURRENT == 3 )) && compadd -- install \(shells.joined(separator: " ")) ;;
                        get)
                            if [[ $words[CURRENT-1] == -o ]]; then _files; else _copete_clips; fi ;;
                        rename) (( CURRENT == 3 )) && _copete_clips ;;
                        copy|pin|unpin|delete) _copete_clips ;;
                    esac
                }
                _copete_restore_enter() {
                    bindkey -M menuselect '^M' $_copete_enter
                    unset _copete_enter
                    add-zsh-hook -d precmd _copete_restore_enter
                }
                _copete_clips() {
                    local -a clips
                    local line
                    for line in ${(f)"$(command copete __ids 2>/dev/null)"}; do
                        clips+=("${line%%$'\\t'*}:${line#*$'\\t'}")
                    done
                    _describe -V 'clip' clips
                }
                if [[ $funcstack[1] == _copete ]]; then
                    _copete "$@"
                else
                    (( $+functions[compdef] )) || { autoload -Uz compinit && compinit }
                    compdef _copete copete
                    zstyle ':completion:*:*:copete:*' menu yes select
                fi

                """
        case "bash":
            return """
                _copete() {
                    local cur=${COMP_WORDS[COMP_CWORD]} previous=${COMP_WORDS[COMP_CWORD-1]} words= line
                    COMPREPLY=()
                    if [ "$COMP_CWORD" -eq 1 ]; then
                        words="\(names) $(command copete __ids 2>/dev/null | cut -f1)"
                    else
                        case "${COMP_WORDS[1]} $cur" in
                            'list -'*) words="-n --json" ;;
                            'get -'*) words="-o" ;;
                            'copy -'*) words="--plain" ;;
                            'add -'*) words="--name" ;;
                            'clear '*) words="--yes" ;;
                            'private '*) words="on off status" ;;
                            'completion '*) words="install \(shells.joined(separator: " "))" ;;
                            'get '*|'copy '*|'rename '*|'pin '*|'unpin '*|'delete '*)
                                if [ "${COMP_WORDS[1]} $previous" = 'get -o' ]; then
                                    while IFS= read -r line; do COMPREPLY+=("$line"); done < <(compgen -f -- "$cur")
                                    return
                                fi
                                words="$(command copete __ids 2>/dev/null | cut -f1)"
                                ;;
                        esac
                    fi
                    while IFS= read -r line; do COMPREPLY+=("$line"); done < <(compgen -W "$words" -- "$cur")
                }
                complete -F _copete copete

                """
        case "fish":
            return """
                complete -c copete -f
                \(commands.map { "complete -c copete -n __fish_use_subcommand -a \($0.name) -d '\($0.summary)'" }.joined(separator: "\n"))
                complete -c copete -n __fish_use_subcommand -k -a '(command copete __ids 2>/dev/null)'
                complete -c copete -n '__fish_seen_subcommand_from get copy rename pin unpin delete' -k -a '(command copete __ids 2>/dev/null)'
                complete -c copete -n '__fish_seen_subcommand_from private' -a 'on off status'
                complete -c copete -n '__fish_seen_subcommand_from completion' -a 'install \(shells.joined(separator: " "))'
                complete -c copete -n '__fish_seen_subcommand_from list' -s n -x -d '\(tr("Number of clips", "Número de clips"))'
                complete -c copete -n '__fish_seen_subcommand_from list' -l json -d '\(tr("Output for scripts", "Salida para scripts"))'
                complete -c copete -n '__fish_seen_subcommand_from get' -s o -r -F -d '\(tr("Output file", "Fichero de salida"))'
                complete -c copete -n '__fish_seen_subcommand_from copy' -l plain -d '\(tr("Without formatting", "Sin formato"))'
                complete -c copete -n '__fish_seen_subcommand_from add' -l name -x -d '\(tr("Name of the clip", "Nombre del clip"))'
                complete -c copete -n '__fish_seen_subcommand_from clear' -l yes -d '\(tr("Confirm", "Confirma el borrado"))'

                """
        default: return nil
        }
    }

    /// Sets it up for good. Returns the file and whether it had to be changed.
    static func install(shell: String, home: URL, environment: [String: String]) throws -> (file: URL, changed: Bool) {
        let manager = FileManager.default
        if shell == "fish" {
            // fish loads this folder by itself.
            let config = environment["XDG_CONFIG_HOME"].map { URL(filePath: $0) } ?? home.appending(path: ".config")
            let file = config.appending(path: "fish/completions/copete.fish")
            let script = Data((script(shell) ?? "").utf8)
            if (try? Data(contentsOf: file)) == script { return (file, false) }
            try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try script.write(to: file)
            return (file, true)
        }
        let folder = shell == "zsh" ? environment["ZDOTDIR"].map { URL(filePath: $0) } ?? home : home
        // Terminal opens login shells: on macOS bash reads .bash_profile, not .bashrc.
        let file = folder.appending(path: shell == "zsh" ? ".zshrc" : ".bash_profile")
        let call = "copete completion \(shell)"
        let current = manager.fileExists(atPath: file.path) ? try Data(contentsOf: file) : Data()
        if String(decoding: current, as: UTF8.self).contains(call) { return (file, false) }

        // eval and not source <(...): the bash that comes with macOS ignores the latter.
        let line = "command -v copete >/dev/null && eval \"$(\(call))\"\n"
        let separator = current.isEmpty ? "" : current.last == UInt8(ascii: "\n") ? "\n" : "\n\n"
        if !manager.fileExists(atPath: file.path) { try Data().write(to: file) }
        // Appends in place, so that a link to a dotfiles repository stays a link.
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("\(separator)# Copete: shell completion\n\(line)".utf8))
        return (file, true)
    }
}
