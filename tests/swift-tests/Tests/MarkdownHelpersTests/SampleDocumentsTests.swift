import XCTest
@testable import MarkdownHelpers

final class SampleDocumentsTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ text: String, _ path: String, in folder: URL) throws {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func read(_ path: String, in folder: URL) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)
    }

    func testCopiesFilesAndSubfolders() throws {
        let source = root.appendingPathComponent("bundle")
        let destination = root.appendingPathComponent("Support/Daisy/Samples")
        try write("# Full", "full.md", in: source)
        try write("png", "images/logo.png", in: source)

        try SampleDocuments.install(from: source, to: destination)

        XCTAssertEqual(try read("full.md", in: destination), "# Full")
        XCTAssertEqual(try read("images/logo.png", in: destination), "png")
    }

    func testKeepsEditedSamplesAndRestoresMissingOnes() throws {
        let source = root.appendingPathComponent("bundle")
        let destination = root.appendingPathComponent("Samples")
        try write("shipped", "full.md", in: source)
        try write("shipped", "slides.md", in: source)
        try SampleDocuments.install(from: source, to: destination)

        try write("my edits", "full.md", in: destination)
        try FileManager.default.removeItem(at: destination.appendingPathComponent("slides.md"))
        try write("new in this version", "widgets.md", in: source)
        try SampleDocuments.install(from: source, to: destination)

        XCTAssertEqual(try read("full.md", in: destination), "my edits")
        XCTAssertEqual(try read("slides.md", in: destination), "shipped")
        XCTAssertEqual(try read("widgets.md", in: destination), "new in this version")
    }

    /// The repo's samples must not reach outside their folder: the app ships
    /// only `samples/`, so a `../` link would be broken there.
    func testRepoSamplesAreSelfContained() throws {
        let samples = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("samples")
        let files = try FileManager.default.contentsOfDirectory(atPath: samples.path)
            .filter { $0.hasSuffix(".md") }
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let text = try String(contentsOf: samples.appendingPathComponent(file), encoding: .utf8)
            XCTAssertFalse(text.contains("](../"), "\(file) links outside samples/")
            for match in text.matches(of: /\]\((images\/[^)\s]+)\)/) {
                let image = samples.appendingPathComponent(String(match.1))
                XCTAssertTrue(FileManager.default.fileExists(atPath: image.path), "\(file): \(match.1)")
            }
        }
    }
}
