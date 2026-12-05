import Foundation

/// File reads and writes, optionally through `NSFileCoordinator` so they
/// don't collide with iCloud Drive syncing the same files.
struct FileAccess: Sendable {
    var coordinated: Bool

    func read(_ url: URL) throws -> Data {
        try coordinate(reading: url) { try Data(contentsOf: $0) }
    }

    func write(_ data: Data, to url: URL) throws {
        try coordinate(writing: url, options: .forReplacing) { try data.write(to: $0, options: .atomic) }
    }

    func remove(_ url: URL) throws {
        try coordinate(writing: url, options: .forDeleting) { try FileManager.default.removeItem(at: $0) }
    }

    func move(_ source: URL, to destination: URL) throws {
        guard coordinated else { return try FileManager.default.moveItem(at: source, to: destination) }
        #if canImport(Darwin)
        var coordinationError: NSError?
        var thrown: Error?
        NSFileCoordinator().coordinate(writingItemAt: source, options: .forMoving,
                                       writingItemAt: destination, options: .forReplacing,
                                       error: &coordinationError) { from, to in
            do { try FileManager.default.moveItem(at: from, to: to) } catch { thrown = error }
        }
        if let error = coordinationError ?? thrown { throw error }
        #else
        try FileManager.default.moveItem(at: source, to: destination)
        #endif
    }

    func copy(_ source: URL, to destination: URL) throws {
        guard coordinated else { return try FileManager.default.copyItem(at: source, to: destination) }
        let data = try coordinate(reading: source) { $0 }
        try coordinate(writing: destination, options: .forReplacing) { to in
            try FileManager.default.copyItem(at: data, to: to)
        }
    }

    private func coordinate<T>(reading url: URL, _ body: (URL) throws -> T) throws -> T {
        guard coordinated else { return try body(url) }
        #if canImport(Darwin)
        var coordinationError: NSError?
        var result: Result<T, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
            result = Result { try body(url) }
        }
        if let coordinationError { throw coordinationError }
        return try result!.get()
        #else
        return try body(url)
        #endif
    }

    private func coordinate(writing url: URL, options: NSFileCoordinator.WritingOptions, _ body: (URL) throws -> Void) throws {
        guard coordinated else { return try body(url) }
        #if canImport(Darwin)
        var coordinationError: NSError?
        var thrown: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &coordinationError) { url in
            do { try body(url) } catch { thrown = error }
        }
        if let error = coordinationError ?? thrown { throw error }
        #else
        try body(url)
        #endif
    }
}
