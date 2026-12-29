import Testing
@testable import Vagoo

/// The station lists, and which downloaded ones are refused.
struct StationFileTests {
    private let bundled = "latitude,longitude,name\n45.1,9.1,a\n45.2,9.2,b\n45.3,9.3,c"

    @Test func marconiIsInBari() throws {
        let rows = StationFile.rows(of: StationFile.stations.bundled)
        let marconi = try #require(rows.first { $0[2] == "marconi" })
        #expect(marconi == ["41.117201", "16.887479", "marconi"])
    }

    @Test func theAppsOwnListsAreUsable() {
        for file in StationFile.allCases {
            #expect(StationFile.isUsable(file.bundled, insteadOf: file.bundled))
        }
    }

    @Test func aCorrectedListIsUsable() {
        #expect(StationFile.isUsable("latitude,longitude,name\n41.1,16.8,a\n45.2,9.2,b\n45.3,9.3,c\n45.4,9.4,d\n", insteadOf: bundled))
    }

    @Test func aBrokenListIsRefused() {
        #expect(!StationFile.isUsable("", insteadOf: bundled))
        #expect(!StationFile.isUsable("<html>\n45.1,9.1,a\n45.2,9.2,b\n45.3,9.3,c", insteadOf: bundled))
        #expect(!StationFile.isUsable("latitude,longitude,name\n45.1,9.1,a", insteadOf: bundled))
        #expect(!StationFile.isUsable("latitude,longitude,name\n45.1,a\n45.2,b\n45.3,c", insteadOf: bundled))
    }
}
