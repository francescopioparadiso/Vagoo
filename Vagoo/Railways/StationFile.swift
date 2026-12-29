import Foundation

/// The two station lists. The app ships with them, and at every launch downloads the ones
/// on GitHub, read from the next launch on: a station is corrected with a push, not a release.
nonisolated enum StationFile: String, CaseIterable {
    case stations
    case italoStations = "italo_stations"

    /// Installed apps read the files from here: never move or rename them, nor their columns.
    private static let source = URL(string: "https://raw.githubusercontent.com/francescopioparadiso/Vagoo/main/Vagoo/Resources/")!

    private var name: String { rawValue + ".csv" }
    private var downloadedURL: URL { URL.cachesDirectory.appending(path: name) }

    // MARK: - Reading

    /// The columns of every station, from the downloaded list or, without one, the app's own.
    var rows: [[String]] {
        Self.rows(of: (try? String(contentsOf: downloadedURL, encoding: .utf8)) ?? bundled)
    }

    /// The list the app shipped with.
    var bundled: String {
        guard let url = Bundle.main.url(forResource: rawValue, withExtension: "csv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            print("❌ Error: \(name) not found in bundle")
            return ""
        }
        return text
    }

    static func rows(of text: String) -> [[String]] {
        text.split(whereSeparator: \.isNewline).dropFirst().map { row in
            row.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
    }

    // MARK: - Updating

    static func refresh() {
        Task.detached(priority: .utility) {
            for file in allCases { await file.download() }
        }
    }

    private func download() async {
        guard let (data, response) = try? await URLSession.shared.data(from: Self.source.appending(path: name)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8),
              Self.isUsable(text, insteadOf: bundled) else { return }
        try? data.write(to: downloadedURL, options: .atomic)
    }

    /// Whether a downloaded list can take the place of the app's own: the same columns, and
    /// not cut short. A bad push must not leave the app without stations.
    static func isUsable(_ text: String, insteadOf bundled: String) -> Bool {
        let header = text.prefix { !$0.isNewline }
        let columns = header.components(separatedBy: ",").count
        let complete = rows(of: text).filter { $0.count == columns }
        return header == bundled.prefix { !$0.isNewline } && complete.count > rows(of: bundled).count / 2
    }
}
