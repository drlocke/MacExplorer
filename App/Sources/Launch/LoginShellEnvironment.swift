import ExplorerCore
import Foundation

/// Reads the environment of the user's login shell once at launch (NAV-043, NAV-047): apps
/// started from the Dock get launchd's minimal environment, so `%VARIABLES%` and tools on the
/// login-shell `PATH` typed into the address bar need the variables the user's shell profile
/// sets. The result goes to `AppModel.loginShellEnvironment`; the process environment wins over
/// it (the model merges).
///
/// The shell runs as a login and interactive shell (`-l -i`, so `.zprofile`, `.zshrc`,
/// `.bash_profile` … apply) with an empty standard input, a dumb terminal and a time limit;
/// whatever the profile prints is skipped up to a marker, after which `/usr/bin/env -0`
/// prints the variables separated by NUL bytes. A shell that fails or times out yields an empty
/// environment.
enum LoginShellEnvironment {
    /// The marker printed before the variables.
    static let marker = "__MACEXPLORER_LOGIN_ENVIRONMENT__"
    /// The time limit of the shell.
    static let timeout: Duration = .seconds(5)
    /// Variables that describe the helper shell itself, not the user's environment.
    static let ignoredNames: Set<String> = ["_", "SHLVL", "PWD", "OLDPWD", "TERM", "TERM_PROGRAM", "PS1", "PS2", "PROMPT", "RPROMPT", "ZSH_EXECUTION_STRING"]

    /// The user's login shell: `$SHELL` when it is an absolute path to an executable, else the
    /// account's shell, else `/bin/zsh`.
    static func userShell(environment: [String: String] = ProcessInfo.processInfo.environment,
                          isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> URL {
        var candidates: [String] = []
        if let shell = environment["SHELL"] { candidates.append(shell) }
        if let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell { candidates.append(String(cString: shell)) }
        let shell = candidates.first { $0.hasPrefix("/") && isExecutable($0) } ?? "/bin/zsh"
        return URL(fileURLWithPath: shell)
    }

    /// The request that prints the login shell's environment.
    static func request(shell: URL, homeDirectory: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)) -> ProcessRequest {
        ProcessRequest(
            executable: shell,
            arguments: ["-l", "-i", "-c", "printf '\\n%s\\n' '\(marker)'; /usr/bin/env -0"],
            environment: ["HOME": homeDirectory.path, "USER": NSUserName(), "LOGNAME": NSUserName(), "SHELL": shell.path, "TERM": "dumb"],
            currentDirectory: homeDirectory,
            standardInput: Data(),
            timeout: timeout,
            terminationGracePeriod: .milliseconds(500)
        )
    }

    /// Runs the login shell and returns its environment (empty when the shell fails).
    static func read(runner: any ProcessRunning, shell: URL = userShell()) async -> [String: String] {
        do {
            let result = try await runner.run(request(shell: shell))
            let variables = parse(result.standardOutput)
            if variables.isEmpty {
                Log.app.notice("The login shell printed no environment (status \(result.exitStatus, privacy: .public))")
            }
            return variables
        } catch {
            Log.app.notice("Reading the login shell environment failed: \(String(describing: error), privacy: .public)")
            return [:]
        }
    }

    /// The variables after the marker line: `NAME=value` entries separated by NUL bytes (values
    /// may contain newlines); names must be valid shell identifiers.
    static func parse(_ output: Data) -> [String: String] {
        let markerLine = Data(("\n" + marker + "\n").utf8)
        guard let range = output.range(of: markerLine, options: .backwards) else { return [:] }
        let payload = output[range.upperBound...]
        var variables: [String: String] = [:]
        for entry in payload.split(separator: 0, omittingEmptySubsequences: true) {
            let text = String(decoding: entry, as: UTF8.self)
            guard let equals = text.firstIndex(of: "=") else { continue }
            let name = String(text[..<equals])
            guard isValidName(name), !ignoredNames.contains(name) else { continue }
            variables[name] = String(text[text.index(after: equals)...])
        }
        return variables
    }

    /// Whether a text is a shell variable name (`[A-Za-z_][A-Za-z0-9_]*`).
    static func isValidName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, first == "_" || (first.isASCII && CharacterSet.letters.contains(first)) else { return false }
        return name.unicodeScalars.allSatisfy { $0 == "_" || ($0.isASCII && CharacterSet.alphanumerics.contains($0)) }
    }
}
