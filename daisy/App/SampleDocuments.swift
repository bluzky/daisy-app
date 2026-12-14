//
//  SampleDocuments.swift
//  daisy
//

import Foundation

/// The sample Markdown files that ship inside the app (the repo's `samples/`
/// folder, copied by the "Bundle Samples" build phase). Daisy → Open Sample
/// Documents copies them to a writable folder and opens that folder, since
/// the app bundle itself is read-only and signed.
nonisolated enum SampleDocuments {

    /// The folder the build phase copies the samples to, in the app's
    /// resources.
    static let bundledFolderName = "Samples"

    static func bundledFolder(in bundle: Bundle = .main) -> URL? {
        guard let url = bundle.resourceURL?.appendingPathComponent(bundledFolderName, isDirectory: true),
              FileManager.default.fileExists(atPath: url.path)
        else { return nil }
        return url
    }

    /// `~/Library/Application Support/Daisy/Samples`.
    static func defaultDestination(fileManager: FileManager = .default) throws -> URL {
        try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                            appropriateFor: nil, create: true)
            .appendingPathComponent("Daisy", isDirectory: true)
            .appendingPathComponent(bundledFolderName, isDirectory: true)
    }

    /// Copies every file in `source` to the same place under `destination`
    /// that has no file yet. Existing files are never replaced, so the user's
    /// edits to a sample survive; deleting a sample brings the shipped copy
    /// back next time, and samples added in a later version appear.
    static func install(from source: URL, to destination: URL,
                        fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        let items = try fileManager.contentsOfDirectory(
            at: source, includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles])
        for item in items {
            let target = destination.appendingPathComponent(item.lastPathComponent)
            let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory {
                try install(from: item, to: target, fileManager: fileManager)
            } else if (try? fileManager.attributesOfItem(atPath: target.path)) == nil {
                try fileManager.copyItem(at: item, to: target)
            }
        }
    }
}
