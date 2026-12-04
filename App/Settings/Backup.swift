import SwiftUI
import UniformTypeIdentifiers

/// The whole notes folder as a document, for exporting a backup.
struct LibraryBackup: FileDocument {
    static let readableContentTypes: [UTType] = [.folder]

    /// Built once and never mutated, only handed to the exporter, so sharing
    /// it across isolation domains is safe even though FileWrapper isn't Sendable.
    nonisolated(unsafe) let wrapper: FileWrapper

    init(directory: URL) throws {
        wrapper = try FileWrapper(url: directory, options: .immediate)
    }

    init(configuration: ReadConfiguration) throws {
        wrapper = configuration.file
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { wrapper }

    static var defaultName: String {
        String(localized: "OpenInk 백업 \(Date.now.formatted(.iso8601.year().month().day()))")
    }
}
