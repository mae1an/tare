import Foundation
import TareCore

/// Weights kept in ~/Library/Application Support/Tare.
struct Store {
    let folder: URL

    init() {
        folder = URL.applicationSupportDirectory.appending(path: "Tare", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private var listURL: URL { folder.appending(path: "weights.json") }

    func loadList() -> [Weighing] {
        guard let data = try? Data(contentsOf: listURL) else { return [] }
        if let list = try? JSONDecoder().decode([Weighing].self, from: data) { return list }
        // A damaged file is set aside rather than overwritten.
        try? FileManager.default.moveItem(at: listURL, to: folder.appending(path: "weights-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
        return []
    }

    func save(_ list: [Weighing]) throws {
        try JSONEncoder().encode(list).write(to: listURL, options: .atomic)
    }
}

/// The last session's readings, for looking into an odd result. They stay on this Mac.
final class SessionLog {
    private var file: FileHandle?
    private var lines = 0

    init(folder: URL) {
        let url = folder.appending(path: "last-session.csv"), old = folder.appending(path: "previous-session.csv")
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size > 400 {
            try? FileManager.default.removeItem(at: old)
            try? FileManager.default.moveItem(at: url, to: old)
        }
        try? Data("tare 1.0\nseconds,sensor_grams,shown_grams,step,plate,contacts_sum,plate_trusted,touches\n".utf8).write(to: url)
        file = try? FileHandle(forWritingTo: url)
        _ = try? file?.seekToEnd()
    }

    func write(_ frames: [(Frame, Guide.Step, Float)], since start: Double) {
        guard let file, lines < 80_000, !frames.isEmpty else { return }
        lines += frames.count
        let text = frames.map { f, step, shown in
            String(format: "%.3f,%.1f,%.1f,", f.t - start, f.grams, shown) + "\(step)," + f.detail + "\n"
        }.joined()
        try? file.write(contentsOf: Data(text.utf8))
    }
}
