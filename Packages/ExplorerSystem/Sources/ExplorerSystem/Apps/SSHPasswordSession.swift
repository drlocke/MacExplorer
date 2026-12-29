import Darwin
import ExplorerCore
import Foundation

/// The files of one SSH login with a saved password (SRV-011).
///
/// `ssh` takes a password only from the terminal or from an askpass program. The session folder
/// (mode 0700) holds the script Terminal runs, the askpass script and a named pipe with the
/// password. The password is never written to disk and appears in no argument and no environment
/// variable. The pipe gives it out once and only for the login it was saved for; every other
/// question of `ssh` (host keys, jump hosts, one-time codes, a refused password) goes to the user
/// in the terminal window.
struct SSHPasswordSession: Sendable {
    /// The session folder; the script removes it when `ssh` ends.
    let directory: URL
    /// What Terminal opens. Its name is the title of the window.
    let script: URL
    private let pipe: URL
    private let descriptor: Int32

    static let directoryPrefix = "MacExplorer-SSH-"

    /// Creates the folder of a session. `host` and `user` were checked by ``ServerPasswordKey``.
    static func create(for key: ServerPasswordKey, port: Int?, password: ServerPassword, in parent: URL) throws -> SSHPasswordSession {
        let directory = parent.appendingPathComponent(directoryPrefix + UUID().uuidString, isDirectory: true) // posix-name: fixed prefix plus a UUID
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            let pipe = directory.appendingPathComponent("password") // posix-name: fixed name
            guard mkfifo(pipe.path, 0o600) == 0 else { throw ExplorerError.posix(errno, itemName: pipe.lastPathComponent) }
            // Open for reading and writing: the write needs no waiting reader.
            let descriptor = open(pipe.path, O_RDWR | O_NONBLOCK | O_CLOEXEC)
            guard descriptor >= 0 else { throw ExplorerError.posix(errno, itemName: pipe.lastPathComponent) }
            let bytes = Array((password.value + "\n").utf8)
            guard write(descriptor, bytes, bytes.count) == bytes.count else {
                let code = errno
                close(descriptor)
                throw ExplorerError.posix(code, itemName: pipe.lastPathComponent)
            }
            let name = RemoteAccessLauncher.fileName(forHost: key.host) + ".command"
            let session = SSHPasswordSession(directory: directory, script: directory.appendingPathComponent(name), // posix-name: host reduced to [A-Za-z0-9._-]
                                             pipe: pipe, descriptor: descriptor)
            let askpass = directory.appendingPathComponent("askpass") // posix-name: fixed name
            do {
                try createScript(askpassScript(for: key, directory: directory), to: askpass)
                try createScript(loginScript(for: key, port: port, directory: directory), to: session.script)
            } catch {
                close(descriptor)
                throw error
            }
            return session
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    private static func createScript(_ text: String, to url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o700]) else {
            throw ExplorerError(.writeFailed, url: url)
        }
    }

    /// Takes the password back when `ssh` did not ask for it, for example because a key was enough.
    func withdrawPassword() {
        unlink(pipe.path)
        close(descriptor)
    }

    /// The script Terminal runs.
    static func loginScript(for key: ServerPasswordKey, port: Int?, directory: URL) -> String {
        var arguments = ["/usr/bin/ssh"]
        if let port, port != 22 { arguments += ["-p", String(port)] }
        arguments += ["-l", IntegrationSupport.shellQuoted(key.user), "--", IntegrationSupport.shellQuoted(key.host)]
        return """
        #!/bin/bash
        folder=\(IntegrationSupport.shellQuoted(directory.path))
        export SSH_ASKPASS="$folder/askpass" SSH_ASKPASS_REQUIRE=force
        \(arguments.joined(separator: " "))
        code=$?
        /bin/rm -rf -- "$folder"
        exit $code

        """
    }

    /// The script `ssh` asks. It answers the password question of the saved login once and hands
    /// everything else to the user.
    static func askpassScript(for key: ServerPasswordKey, directory: URL) -> String {
        """
        #!/bin/bash
        folder=\(IntegrationSupport.shellQuoted(directory.path))
        user=\(IntegrationSupport.shellQuoted(key.user))
        host=\(IntegrationSupport.shellQuoted(key.host))
        question=$1
        saved=
        case "$question" in
        *[Oo]ne-[Tt]ime* | *OTP* | *OATH*) ;;
        "${user:0:30}@${host:0:128}'s password: " | "($user@$host) "*[Pp]asswor[dt]*) saved="$folder/password" ;;
        esac
        if [ -n "$saved" ] && [ -p "$saved" ]; then
            password=
            IFS= read -r -t 2 password <>"$saved"
            /bin/rm -f -- "$saved"
            if [ -n "$password" ]; then
                printf '%s\\n' "$password"
                exit 0
            fi
        fi
        printf '%s' "$question" >/dev/tty
        if [ "$SSH_ASKPASS_PROMPT" = none ]; then
            printf '\\n' >/dev/tty
            exit 0
        fi
        case "$question" in
        *yes/no*) IFS= read -r answer </dev/tty || exit 1 ;;
        *)
            trap '/bin/stty echo </dev/tty' EXIT
            trap 'exit 1' INT TERM HUP
            /bin/stty -echo </dev/tty
            IFS= read -r answer </dev/tty || exit 1
            printf '\\n' >/dev/tty
            ;;
        esac
        printf '%s\\n' "$answer"

        """
    }
}

extension TerminalLauncher {
    /// How long a saved password waits for the question of `ssh`.
    static let passwordLifetime: TimeInterval = 120

    /// Opens an SSH login in the terminal and answers its password question (SRV-011). The
    /// configured terminal is used when it runs command files, else Terminal.
    @discardableResult
    public func openSSH(_ key: ServerPasswordKey, port: Int?, password: ServerPassword, terminalBundleIdentifier: String) async throws(ExplorerError) -> URL {
        let runner = try await commandRunner(terminalBundleIdentifier: terminalBundleIdentifier)
        let session: SSHPasswordSession
        do {
            session = try await onQueue { directory in try SSHPasswordSession.create(for: key, port: port, password: password, in: directory) }
        } catch {
            throw ExplorerError(error)
        }
        do {
            try await openScript(session.script, with: runner)
        } catch {
            session.withdrawPassword()
            try? FileManager.default.removeItem(at: session.directory)
            throw error
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.passwordLifetime) { @Sendable in session.withdrawPassword() }
        return session.script
    }
}
