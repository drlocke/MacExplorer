import ExplorerCore
import Foundation

/// A batch of vetted commands to run with administrator rights, with the reason shown in the
/// system authentication prompt ("MacExplorer wants to change the owner of “X”.").
public struct PrivilegedRequest: Hashable, Sendable {
    public var commands: [PrivilegedCommand]
    /// The sentence of the authentication prompt.
    public var reason: String

    public init(commands: [PrivilegedCommand], reason: String) {
        self.commands = commands
        self.reason = reason
    }

    /// One command.
    public init(_ command: PrivilegedCommand, reason: String) {
        self.init(commands: [command], reason: reason)
    }
}

/// Runs vetted commands with administrator rights (D-55, DEV-161, DEV-204). Jobs call it only
/// inside ``OperationContext/performAsAdministrator(_:_:)``, i.e. after the user chose
/// *Continue as Administrator*. Tests inject a fake that records the requests.
public protocol PrivilegedExecuting: Sendable {
    /// Runs the commands in order (stopping at the first failure) and returns their standard
    /// output. Throws ``ExplorerError`` `cancelled` when the user declines the authentication.
    func execute(_ request: PrivilegedRequest) async throws -> String
}

public extension PrivilegedExecuting {
    /// Lists a folder the user cannot read (DEV-162 "Open as Administrator (Read-Only)").
    func listDirectory(_ folder: URL, reason: String) async throws -> [PrivilegedDirectoryEntry] {
        let output = try await execute(PrivilegedRequest(PrivilegedCommand(.listDirectory(folder)), reason: reason))
        return PrivilegedDirectoryEntry.parse(lsOutput: output)
    }
}

/// Decides whether a privileged request may run: the explicit user confirmation of plan §4.10
/// ("only after the user explicitly chooses *Continue as Administrator*"). The composition root
/// wires it to the engine's record of the user's choice; there is deliberately no default.
public protocol PrivilegedConfirming: Sendable {
    /// Whether the user confirmed this request.
    func isConfirmed(_ request: PrivilegedRequest) async -> Bool
}

/// The production executor: one AppleScript `do shell script … with administrator privileges`
/// per request through `NSAppleScript` (D-55). The system shows its authentication prompt
/// (Touch ID capable) and caches the grant for about five minutes per process.
///
/// Every argument is quoted for the shell (single quotes) and the command string for AppleScript
/// (``AppleScriptSource``), so file names with quotes, `$`, backticks, backslashes or line breaks
/// can never change the command.
///
/// `NSAppleScript` is not safe for concurrent use: scripts executed at the same time on several
/// threads mix up their results and errors. All executors therefore share one process-wide
/// serial queue, so exactly one script runs at a time. `do shell script` sends no Apple Events,
/// so it does not need the main thread's run loop, and the main thread never blocks while the
/// authentication prompt is shown or the command runs.
public final class AppleScriptPrivilegedExecutor: PrivilegedExecuting {
    /// How the script runs.
    public enum Mode: Sendable, Hashable {
        /// `with administrator privileges` (production).
        case administrator
        /// Without elevation, as the current user: exercises the quoting end to end in tests.
        case currentUser
    }

    private let confirmation: any PrivilegedConfirming
    private let mode: Mode
    /// The one queue on which this process runs `NSAppleScript`.
    private static let queue = DispatchQueue(label: "de.macexplorer.operations.privileged", qos: .userInitiated)

    public init(confirmation: any PrivilegedConfirming, mode: Mode = .administrator) {
        self.confirmation = confirmation
        self.mode = mode
    }

    public func execute(_ request: PrivilegedRequest) async throws -> String {
        guard !request.commands.isEmpty else { return "" }
        for command in request.commands { try command.validate() }
        guard await confirmation.isConfirmed(request) else {
            throw ExplorerError(.cancelled, underlyingDescription: "administrator request not confirmed")
        }
        let source = AppleScriptSource.script(for: request, withAdministratorPrivileges: mode == .administrator)
        Log.ops.info("Running \(request.commands.count, privacy: .public) privileged command(s): \(request.commands.map(\.description).joined(separator: "; "), privacy: .private)")
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, any Error>) in
            Self.queue.async {
                continuation.resume(with: Result { try Self.run(source) })
            }
        }
    }

    /// Compiles and runs the script (on the private queue).
    private static func run(_ source: String) throws -> String {
        guard let script = NSAppleScript(source: source) else {
            throw ExplorerError(.underlying, domain: "NSAppleScript", underlyingDescription: "script could not be created")
        }
        var errorInfo: NSDictionary?
        // The descriptor is nil on failure although the Swift signature says otherwise.
        let result: NSAppleEventDescriptor? = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            throw AppleScriptSource.error(from: errorInfo)
        }
        return result?.stringValue ?? ""
    }
}

/// Builds the AppleScript source of a privileged request and maps its errors (pure functions).
public enum AppleScriptSource {
    /// Quotes one argument for `/bin/sh`: `'…'` with every `'` written as `'\''`.
    public static func shellQuoted(_ argument: String) -> String {
        "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The shell command line of one command (tool path and quoted arguments).
    public static func shellCommand(_ command: PrivilegedCommand) -> String {
        ([command.executable] + command.arguments).map(shellQuoted).joined(separator: " ")
    }

    /// An AppleScript string literal: `\` and `"` escaped, line breaks and tabs as escapes.
    public static func appleScriptLiteral(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }

    /// The complete script: the commands joined with `&&` (stop at the first failure), the
    /// prompt, and the elevation clause.
    public static func script(for request: PrivilegedRequest, withAdministratorPrivileges: Bool) -> String {
        let commandLine = request.commands.map(shellCommand).joined(separator: " && ")
        var source = "do shell script " + appleScriptLiteral(commandLine)
        if withAdministratorPrivileges {
            source += " with prompt " + appleScriptLiteral(request.reason) + " with administrator privileges"
        }
        return source + " without altering line endings"
    }

    /// Maps an `NSAppleScript` error dictionary: −128 (user cancelled) → `cancelled`; a
    /// non-zero exit status → `accessDenied`, `notFound`, `alreadyExists` or `processFailed`
    /// by the tool's message.
    public static func error(from info: NSDictionary) -> ExplorerError {
        let number = (info[NSAppleScript.errorNumber] as? NSNumber)?.intValue ?? 0
        let message = (info[NSAppleScript.errorMessage] as? String) ?? (info[NSAppleScript.errorBriefMessage] as? String) ?? ""
        if number == -128 { return ExplorerError(.cancelled, domain: "NSAppleScript", code: number, underlyingDescription: message) }
        if number == -60_005 || number == -60_007 {
            // errAuthorizationDenied / errAuthorizationInteractionNotAllowed.
            return ExplorerError(.accessDenied, domain: "NSAppleScript", code: number, underlyingDescription: message)
        }
        let lower = message.lowercased()
        let kind: ExplorerError.Kind
        var posix: Int32?
        if lower.contains("operation not permitted") {
            kind = .accessDenied
            posix = EPERM
        } else if lower.contains("permission denied") {
            kind = .accessDenied
            posix = EACCES
        } else if lower.contains("no such file or directory") {
            kind = .notFound
            posix = ENOENT
        } else if lower.contains("file exists") || lower.contains("not overwritten") {
            kind = .alreadyExists
            posix = EEXIST
        } else if lower.contains("read-only file system") {
            kind = .readOnlyVolume
            posix = EROFS
        } else if lower.contains("no space left") {
            kind = .diskFull
            posix = ENOSPC
        } else {
            kind = .processFailed(exitStatus: Int32(truncatingIfNeeded: number))
        }
        return ExplorerError(kind, domain: "NSAppleScript", code: number, posixCode: posix, underlyingDescription: message)
    }
}
