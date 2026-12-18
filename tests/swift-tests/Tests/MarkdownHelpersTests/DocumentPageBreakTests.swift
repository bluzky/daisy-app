import XCTest
@testable import MarkdownHelpers

final class DocumentPageBreakTests: XCTestCase {

    private let breakTag = "<div class=\"md-page-break\""

    private func html(_ markdown: String) -> String {
        MarkdownHTML.render(markdown: markdown).articleHTML
    }

    private func count(_ needle: String, in haystack: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
    }

    func testAMarkerBecomesABreakBetweenTheBlocks() throws {
        let out = html("First\n\n<!-- pagebreak -->\n\nSecond")
        XCTAssertEqual(count(breakTag, in: out), 1)
        let first = try XCTUnwrap(out.range(of: "First")).upperBound
        let mark = try XCTUnwrap(out.range(of: breakTag)).lowerBound
        let second = try XCTUnwrap(out.range(of: "Second")).lowerBound
        XCTAssertLessThan(first, mark)
        XCTAssertLessThan(mark, second)
        XCTAssertFalse(out.contains("<!-- pagebreak -->"))
    }

    func testSpellingsCaseAndSpacing() {
        for marker in ["<!-- page-break -->", "<!--pagebreak-->", "<!-- PageBreak -->", "  <!--  pagebreak  -->"] {
            XCTAssertEqual(count(breakTag, in: html("A\n\n\(marker)\n\nB")), 1, marker)
        }
    }

    func testOtherCommentsAreNotBreaks() {
        for marker in ["<!-- pagebreak now -->", "<!-- page break -->", "<!-- pagebreak --> <!-- x -->"] {
            XCTAssertEqual(count(breakTag, in: html("A\n\n\(marker)\n\nB")), 0, marker)
        }
    }

    func testTheBreakKeepsItsSourceLine() {
        let out = html("A\n\n<!-- pagebreak -->\n\nB")
        XCTAssertTrue(out.contains("\(breakTag) aria-hidden=\"true\" data-source-line=\"3\" data-source-start=\"3\" data-source-end=\"3\"></div>"))
    }

    func testBlankLinesAroundTheBreakAreDropped() {
        let out = html("A\n\n\n\n<!-- pagebreak -->\n\n\n\nB\n\n\n\nC")
        // Only the blank lines between B and C survive.
        XCTAssertEqual(count("md-source-blank-line", in: out), 3)
    }

    func testMarkersInsideOtherBlocksAreIgnored() {
        let inList = html("- item\n\n  <!-- pagebreak -->\n\n  more")
        XCTAssertEqual(count(breakTag, in: inList), 0)
        let inColumns = html("<!-- columns -->\nL\n\n<!-- pagebreak -->\n\n<!-- column -->\nR\n\n<!-- end-columns -->")
        XCTAssertEqual(count(breakTag, in: inColumns), 0)
        let inCard = html("<!-- card -->\nA\n\n<!-- pagebreak -->\n\nB\n<!-- end-card -->")
        XCTAssertEqual(count(breakTag, in: inCard), 0)
    }

    func testPrintBreaksForBothPrintAndPDFExport() throws {
        let css = MarkdownHTML.render(markdown: "text", vendorLoading: .lazy).html
        XCTAssertTrue(css.contains("break-before: page;"))
        // Not limited to plain Print: PDF export adds `previewPrintClass`.
        XCTAssertFalse(css.contains(":root:not(.\(MarkdownHTML.previewPrintClass)) .md-page-break"))
    }

    func testDocxWritesAWordPageBreakAtTopLevelOnly() throws {
        XCTAssertEqual(count("w:type=\"page\"", in: try docx("A\n\n<!-- pagebreak -->\n\nB")), 1)
        XCTAssertEqual(count("w:type=\"page\"", in: try docx("- A\n\n  <!-- pagebreak -->\n\n  B")), 0)
        XCTAssertEqual(count("w:type=\"page\"", in: try docx("A\n\n<!-- other -->\n\nB")), 0)
    }

    private func docx(_ markdown: String) throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("out.docx")
        try DocxExporter.write(markdown: markdown, assetBaseURL: directory, theme: .github, to: file)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", file.path, "word/document.xml"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
