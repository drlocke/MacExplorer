import Foundation
import Testing
@testable import ExplorerCore

/// SRV-008: what the answers of the ways say about a server.
struct ServerStatusTests {
    private let rdp = ServerWay(kind: .remoteDesktop)
    private let smb = ServerWay(kind: .smb)
    private var pc: ServerEntry { ServerEntry(name: "PC", address: "pc.local", system: .windows, ways: [rdp, smb]) }

    private func status(_ first: ServerWayStatus, _ second: ServerWayStatus) -> ServerStatus { ServerStatus(ways: [rdp.id: first, smb.id: second]) }

    @Test func oneAnswerMakesAServerReachable() {
        #expect(status(.refused, .answers).reachability(of: pc) == .reachable)
        #expect(status(.checking, .answers).reachability(of: pc) == .reachable)
        #expect(status(.checking, .refused).reachability(of: pc) == .checking)
        #expect(status(.refused, .noAnswer).reachability(of: pc) == .noService, "a closed port proves that the computer is there")
        #expect(status(.noAnswer, .noAnswer).reachability(of: pc) == .notReachable)
        #expect(status(.accessDenied, .noAnswer).reachability(of: pc) == .unknown)
        #expect(ServerStatus().reachability(of: pc) == .unknown)
    }

    @Test func aClosedPortIsNotCalledServerOff() {
        LocalizationOverride.withLanguage("en") {
            #expect(status(.refused, .answers).title(of: pc) == "Reachable")
            #expect(status(.refused, .answers).detail(of: pc) == "Remote Desktop doesn’t answer")
            #expect(status(.answers, .refused).detail(of: pc) == "File access doesn’t answer")
            #expect(status(.answers, .answers).detail(of: pc) == nil)
            #expect(status(.refused, .refused).title(of: pc) == "Doesn’t answer")
            #expect(status(.accessDenied, .accessDenied).detail(of: pc)?.contains("local network") == true)
            #expect(status(.refused, .answers).failureReason(of: rdp, in: pc)?.contains("3389") == true)
            #expect(status(.answers, .answers).failureReason(of: rdp, in: pc) == nil)
        }
        LocalizationOverride.withLanguage("de") {
            #expect(status(.refused, .answers).detail(of: pc) == "Remotedesktop antwortet nicht")
            #expect(status(.answers, .refused).detail(of: pc) == "Dateizugriff antwortet nicht")
            #expect(status(.noAnswer, .noAnswer).title(of: pc) == "Nicht erreichbar")
        }
    }

    @Test func namesOnlySSHKnowsStayUnknown() {
        let alias = ServerWay(kind: .ssh, sshAlias: "web1"), plain = ServerWay(kind: .ssh)
        let imported = ServerEntry(name: "web1", address: "web1", system: .linux, ways: [alias])
        #expect(ServerStatus.checking(imported).ways == [alias.id: .notCheckable])
        #expect(ServerStatus.checking(imported).reachability(of: imported) == .unknown)
        let typed = ServerEntry(name: "web1", address: "web1", system: .linux, ways: [plain])
        #expect(ServerStatus(ways: [plain.id: .nameNotFound]).reachability(of: typed) == .unknown)
        #expect(status(.nameNotFound, .nameNotFound).reachability(of: pc) == .notReachable)
    }

    @Test func everyStatusHasItsOwnSymbol() {
        #expect(Set(ServerReachability.allCases.map(\.symbolName)).count == ServerReachability.allCases.count)
    }
}
