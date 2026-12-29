import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// SSH logins with a saved password (SRV-011). The scripts run for real; nothing opens Terminal
/// and nothing leaves this Mac.
@Suite(.timeLimit(.minutes(2)))
struct SSHPasswordSessionTests {
    private let secret = #"p ä$HOME'"\ `id` "#

    private func key(user: String = "root", host: String = "box.local") throws -> ServerPasswordKey {
        try #require(ServerPasswordKey(host: host, way: ServerWay(kind: .ssh, userName: user, port: 2222)))
    }

    /// Runs the askpass script without a terminal, so a question for the user fails.
    private func ask(_ question: String, _ session: SSHPasswordSession) async throws -> (code: Int32, output: String) {
        let result = try await ProcessRunner().run(ProcessRequest(executable: URL(filePath: "/usr/bin/perl"), arguments: [
            "-e", "use POSIX; POSIX::setsid(); exec @ARGV", session.directory.appending(component: "askpass").path, question,
        ], timeout: .seconds(20)))
        return (result.exitStatus, String(decoding: result.standardOutput, as: UTF8.self))
    }

    @Test func thePasswordIsGivenOutOnceForItsOwnLogin() async throws {
        let directory = try TemporaryDirectory(prefix: "MacExplorerSSH")
        let session = try SSHPasswordSession.create(for: try key(), port: 2222, password: try #require(ServerPassword(secret)), in: directory.url)
        for other in ["root@jump.local's password: ", "admin@box.local's password: ", "(root@box.local) Verification code: ", "(root@box.local) One-time password: ",
                      "Enter passphrase for key '/Users/a/.ssh/id': ", "Are you sure you want to continue connecting (yes/no/[fingerprint])? "] {
            let answer = try await ask(other, session)
            #expect(answer.code != 0 && answer.output.isEmpty, "\(other)")
        }
        let first = try await ask("root@box.local's password: ", session)
        #expect(first.code == 0 && first.output == secret + "\n")
        let second = try await ask("root@box.local's password: ", session)
        #expect(second.code != 0 && second.output.isEmpty, "a refused password is not tried again")
        session.withdrawPassword()
    }

    @Test func theOtherPasswordQuestionOfServersIsAnsweredToo() async throws {
        let directory = try TemporaryDirectory(prefix: "MacExplorerSSH")
        for question in ["(root@box.local) Password: ", "(root@box.local) Passwort: ", "(root@box.local) Password for root@box.local: "] {
            let session = try SSHPasswordSession.create(for: try key(), port: nil, password: try #require(ServerPassword(secret)), in: directory.url)
            #expect(try await ask(question, session).output == secret + "\n", "\(question)")
            session.withdrawPassword()
        }
    }

    @Test func aWithdrawnPasswordIsGoneAndNothingIsOnDisk() async throws {
        let directory = try TemporaryDirectory(prefix: "MacExplorerSSH")
        let session = try SSHPasswordSession.create(for: try key(), port: nil, password: try #require(ServerPassword(secret)), in: directory.url)
        let mode = try FileManager.default.attributesOfItem(atPath: session.directory.path)[.posixPermissions] as? Int
        #expect(mode == 0o700)
        for name in try FileManager.default.contentsOfDirectory(atPath: session.directory.path) where name != "password" {
            let text = try String(contentsOf: session.directory.appending(component: name), encoding: .utf8)
            #expect(!text.contains(secret) && !text.contains("HOME"), "\(name)")
        }
        session.withdrawPassword()
        let answer = try await ask("root@box.local's password: ", session)
        #expect(answer.code != 0 && answer.output.isEmpty)
    }

    @Test func theLoginScriptNamesUserHostAndPort() throws {
        let folder = URL(filePath: "/tmp/it's here", directoryHint: .isDirectory)
        let script = SSHPasswordSession.loginScript(for: try key(), port: 2222, directory: folder)
        #expect(script.contains("/usr/bin/ssh -p 2222 -l 'root' -- 'box.local'"))
        #expect(SSHPasswordSession.loginScript(for: try key(host: "[fe80::1]"), port: nil, directory: folder).contains("/usr/bin/ssh -l 'root' -- 'fe80::1'"))
    }

    /// The real `ssh` asks a real `sshd` of this test: the question has the expected words and the
    /// script answers it. The test server accepts nobody, so `ssh` ends without a login.
    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/sbin/sshd"))) func theRealClientTakesTheAnswer() async throws {
        let directory = try TemporaryDirectory(prefix: "MacExplorerSSHD")
        let runner = ProcessRunner()
        let hostKey = directory.url.appending(component: "hostkey")
        _ = try await runner.run(ProcessRequest(executable: URL(filePath: "/usr/bin/ssh-keygen"), arguments: ["-q", "-t", "ed25519", "-N", "", "-f", hostKey.path],
                                                timeout: .seconds(20)))
        let session = try SSHPasswordSession.create(for: try key(user: "nobody-here", host: "localhost"), port: 2222, password: try #require(ServerPassword(secret)),
                                                    in: directory.url)
        defer { session.withdrawPassword() }
        let server = ["/usr/sbin/sshd", "-i", "-f", "/dev/null", "-h", hostKey.path, "-o", "PasswordAuthentication=yes", "-o", "KbdInteractiveAuthentication=no",
                      "-o", "UsePAM=no", "-o", "StrictModes=no"].map(IntegrationSupport.shellQuoted).joined(separator: " ")
        let askpass = session.directory.appending(component: "askpass").path
        let result = try await runner.run(ProcessRequest(
            executable: URL(filePath: "/usr/bin/env"),
            arguments: ["SSH_ASKPASS=\(askpass)", "SSH_ASKPASS_REQUIRE=force", "/usr/bin/ssh", "-F", "/dev/null", "-v", "-o", "ProxyCommand=\(server)",
                        "-o", "UserKnownHostsFile=/dev/null", "-o", "StrictHostKeyChecking=no", "-o", "PreferredAuthentications=password",
                        "-o", "NumberOfPasswordPrompts=1", "-l", "nobody-here", "--", "localhost", "true"],
            timeout: .seconds(40)))
        let log = String(decoding: result.standardError, as: UTF8.self)
        #expect(log.contains("Next authentication method: password"), "\(log)")
        #expect(log.contains("Permission denied"), "the server refuses, \(log)")
        #expect(!FileManager.default.fileExists(atPath: session.directory.appending(component: "password").path), "the script answered the question")
        #expect(!log.contains(secret))
    }
}
