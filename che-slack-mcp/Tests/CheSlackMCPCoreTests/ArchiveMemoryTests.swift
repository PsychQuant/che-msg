import Foundation
import Testing
@testable import CheSlackMCPCore

/// spec: slack-chat-archive, "Work remembered between calls": how much one
/// server process keeps, and calls on several archives at once.
@Suite("ArchiveMemory")
struct ArchiveMemoryTests {
    static func key(_ conversation: Int, team: String = "T01") -> ArchiveMemory.Key {
        .init(teamID: team, userID: "U01", conversationID: "C\(conversation)", outputDir: "/archive")
    }

    static func entry(names: Int = 1, threads: Int = 0) -> ArchiveMemory.Entry {
        .init(names: ["1.0": Dictionary(uniqueKeysWithValues: (0..<names).map {
                  ("U\($0)", .init(value: "Name", error: nil))
              })],
              emptyThreads: Dictionary(uniqueKeysWithValues: (0..<threads).map {
                  ("\(1000 + $0).0", .init(latestReply: "9999.0", after: nil))
              }))
    }

    // spectra-scenario: slack-chat-archive / More stopped archives than the server remembers / 21 conversations, 5001 names and 10001 threads
    @Test("spec: 21 conversations, 5001 names and 10001 threads: the archive stopped longest ago is dropped, and 5000 names and the 10000 newest threads are kept")
    func limits() {
        let memory = ArchiveMemory()

        for conversation in 0...20 { memory.store(Self.entry(), for: Self.key(conversation), since: 0) }
        #expect(memory.recall(Self.key(0)).isEmpty)
        #expect((1...20).allSatisfy { memory.recall(Self.key($0)) == Self.entry() })

        memory.store(Self.entry(names: 5001, threads: 10_001), for: Self.key(1), since: 0)
        let kept = memory.recall(Self.key(1))
        #expect(kept.names["1.0"]?.count == 5000 && kept.emptyThreads.count == 10_000)
        #expect(kept.emptyThreads["1000.0"] == nil && kept.emptyThreads["11000.0"] != nil)
    }

    /// The next walk gets to the newest message first.
    @Test("past the limit of names, those of the newest messages are kept")
    func namesOfSeveralMessages() {
        let memory = ArchiveMemory(limits: .init(names: 5))
        let names = Self.entry(names: 3).names["1.0"]

        memory.store(.init(names: ["1.0": names ?? [:], "2.0": names ?? [:], "3.0": names ?? [:]]), for: Self.key(1), since: 0)

        #expect(memory.recall(Self.key(1)).names.mapValues(\.count) == ["3.0": 3, "2.0": 2])
    }

    // spectra-scenario: slack-chat-archive / The workspace is removed while an archive runs / two workspaces, one removed while a call on each runs
    @Test("spec: what a call found is not kept when its workspace was found removed since it started, imported again or not; another workspace's is")
    func removedDuringACall() {
        let memory = ArchiveMemory()
        memory.keepOnly(teamIDs: ["T01", "T02"])
        let started = memory.removals
        memory.keepOnly(teamIDs: ["T02"])

        for imported in [["T02"], ["T01", "T02"]] {
            memory.keepOnly(teamIDs: imported)
            for team in ["T01", "T02"] { memory.store(Self.entry(), for: Self.key(1, team: team), since: started) }
            #expect(memory.recall(Self.key(1)).isEmpty && !memory.recall(Self.key(1, team: "T02")).isEmpty)
        }
        memory.store(Self.entry(), for: Self.key(1), since: memory.removals)
        #expect(!memory.recall(Self.key(1)).isEmpty)
    }

    @Test("storing again counts as the latest, and an empty entry leaves nothing")
    func order() {
        let memory = ArchiveMemory(limits: .init(archives: 2))
        for conversation in [1, 2, 1, 3] { memory.store(Self.entry(), for: Self.key(conversation), since: 0) }
        #expect(memory.recall(Self.key(2)).isEmpty && !memory.recall(Self.key(1)).isEmpty)

        memory.store(.init(), for: Self.key(1), since: 0)
        #expect(memory.recall(Self.key(1)).isEmpty && !memory.recall(Self.key(3)).isEmpty)
    }

    @Test("calls on several archives at once each find their own entry")
    func concurrentCalls() async {
        let memory = ArchiveMemory()
        await withTaskGroup(of: Bool.self) { group in
            for conversation in 0..<20 {
                group.addTask {
                    (1...200).allSatisfy { names in
                        memory.store(Self.entry(names: names), for: Self.key(conversation), since: 0)
                        memory.keepOnly(teamIDs: ["T01"])
                        return memory.recall(Self.key(conversation)) == Self.entry(names: names)
                    }
                }
            }
            for await kept in group { #expect(kept) }
        }
    }
}
