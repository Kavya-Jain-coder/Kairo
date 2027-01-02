import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
#if os(macOS)
import Darwin
import AppKit
import PDFKit
import Vision
#else
import Glibc
#endif

struct StudyPage: Sendable {
    let number: Int
    let lines: [String]
    let label: String
    init(_ number: Int, _ text: String, _ label: String = "") {
        self.number = number
        let raw = text.split(whereSeparator: \.isNewline).map {
            String($0).swap(#"[\p{C}\p{Zs}]+"#, " ").trimmed
        }.filter { !$0.isEmpty }
        var left = 12000
        var output: [String] = []
        for line in raw.prefix(150) where left > 0 {
            let piece = String(line.prefix(min(900, left)))
            output.append(piece)
            left -= piece.count
        }
        lines = output
        var tags = [label]
        if output.isEmpty && label.isEmpty { tags.append("No readable text") }
        if output != raw { tags.append("Excerpt only") }
        self.label = tags.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct StudyDocument: Sendable {
    let name: String
    let kind: String
    let pages: [StudyPage]
    let note: String
    var readable: Bool { pages.contains { !$0.lines.isEmpty } }
    var payload: [String: Any] {
        let parts: [[String: Any]] = pages.map { ["n": $0.number, "lines": $0.lines, "label": $0.label] }
        return ["name":name, "kind":kind, "pages":parts, "note":note]
    }
}

enum StudyReader {
    typealias Target = LocalSearch.FinderTarget
    enum Issue: Error { case changed, unreadable, tooLarge }
    static func readSet(_ files: [Target], ocr: Bool) throws -> [StudyDocument] {
        guard (1...4).contains(files.count), Set(files.map(\.absolute)).count == files.count else { throw Issue.changed }
        let docs = try files.map { file -> StudyDocument in
            try Task.checkCancellation()
            guard let url = file.verifiedURL(), file.studyEligible else { throw Issue.changed }
            let name = url.lastPathComponent, ext = url.pathExtension.lowercased()
            let data = try snapshot(file)
            let kind = ext == "pptx" ? "Slide" : (ext == "pdf" ? "Page" : "Section")
            func document(_ pages: [StudyPage], _ note: String = "") -> StudyDocument {
                StudyDocument(name: name, kind: kind, pages: pages, note: note)
            }
            do {
                if ext == "pptx" {
                    let pages = try StudyDeck.pages(data)
                    return document(pages, "Slide text only. Images and speaker notes are excluded.")
                }
                if ext == "pdf" {
                    #if os(macOS)
                    guard let pdf = PDFDocument(data: data) else { throw Issue.unreadable }
                    if pdf.isLocked { return document([], "Password protected. Choose an unlocked copy.") }
                    guard (1...80).contains(pdf.pageCount) else { throw Issue.tooLarge }
                    var pages: [StudyPage] = []
                    var scans = 0
                    for i in 0..<pdf.pageCount {
                        try Task.checkCancellation()
                        pages.append(autoreleasepool {
                            guard let page = pdf.page(at:i) else { return StudyPage(i+1, "", "Unreadable page") }
                            let text = page.string?.trimmed ?? ""
                            if !text.isEmpty { return StudyPage(i+1, text) }
                            if !ocr { return StudyPage(i+1, "", "Image only or blank · OCR off") }
                            if scans >= 12 { return StudyPage(i+1, "", "OCR limit reached") }
                            scans += 1
                            return recognize(page, number:i+1)
                        })
                    }
                    return document(pages)
                    #else
                    throw Issue.unreadable
                    #endif
                }
                guard data.count <= 1024 * 1024 else { throw Issue.tooLarge }
                guard let text = String(data:data, encoding:.utf8), !text.contains("\0") else { throw Issue.unreadable }
                let lines = text.components(separatedBy:"\n")
                guard lines.count <= 3200 else { throw Issue.tooLarge }
                return document(stride(from:0, to:lines.count, by:40).map { start in
                    StudyPage(start / 40 + 1, lines[start..<min(start+40, lines.count)].joined(separator:"\n"))
                }, "One section per 40 source lines.")
            } catch is CancellationError { throw CancellationError() }
            catch Issue.tooLarge { return document([], "Too large. Choose up to 80 pages or slides, or 1 MiB of text.") }
            catch { return document([], "Unreadable, unsupported encoding or protected file.") }
        }
        guard files.allSatisfy({ $0.verifiedURL() != nil }) else { throw Issue.changed }
        return docs
    }

    // Read only the approved regular file, including in a replacement race.
    private static func snapshot(_ file: Target) throws -> Data {
        let fd = open(file.absolute, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw Issue.changed }
        let handle = FileHandle(fileDescriptor:fd, closeOnDealloc:true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_size >= 0,
              file.matchesStudyFile(device:UInt64(truncatingIfNeeded:info.st_dev), inode:UInt64(info.st_ino), size:UInt64(info.st_size)),
              let data = try handle.read(upToCount:Int(info.st_size)+1) ?? (info.st_size == 0 ? Data() : nil),
              data.count == Int(info.st_size), file.verifiedURL() != nil else { throw Issue.changed }
        return data
    }

    #if os(macOS)
    private static func recognize(_ page: PDFPage, number: Int) -> StudyPage {
        let fallback = StudyPage(number, "", "No readable OCR text")
        let size = page.bounds(for:.mediaBox).size
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return fallback }
        let scale = 1600 / max(size.width, size.height)
        let preview = page.thumbnail(of:CGSize(width:max(1,size.width*scale), height:max(1,size.height*scale)), for:.mediaBox)
        guard let image = preview.cgImage(forProposedRect:nil, context:nil, hints:nil) else { return fallback }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = true
        do { try VNImageRequestHandler(cgImage:image, options:[:]).perform([request]) }
        catch { return fallback }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first }
        guard !lines.isEmpty else { return fallback }
        let label = lines.contains { $0.confidence < 0.8 } ? "OCR · low confidence · check original" : "OCR · check original"
        return StudyPage(number, lines.map(\.string).joined(separator:"\n"), label)
    }
    #endif
}

// Resolve presentation order through the slide relationships, not the ZIP
// member order. Only named, internal XML parts are streamed, never extracted.
private final class StudyDeck: NSObject, XMLParserDelegate {
    private var ids: [String] = []
    private var paths: [String:String] = [:]
    private var text = ""
    private var inText = false

    static func pages(_ data: Data) throws -> [StudyPage] {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir, withIntermediateDirectories:false, attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:dir) }
        let url = dir.appendingPathComponent("deck.pptx")
        try data.write(to:url, options:.withoutOverwriting)
        let ids = try part(url, "ppt/presentation.xml").ids
        guard !ids.isEmpty, Set(ids).count == ids.count else { throw StudyReader.Issue.unreadable }
        guard ids.count <= 80 else { throw StudyReader.Issue.tooLarge }
        let paths = try part(url, "ppt/_rels/presentation.xml.rels").paths
        return try ids.enumerated().map { number, id in
            try Task.checkCancellation()
            guard let path = paths[id], path.has(#"^slides/slide[0-9]{1,6}\.xml$"#, []) else {
                throw StudyReader.Issue.unreadable
            }
            return StudyPage(number+1, try part(url, "ppt/" + path).text)
        }
    }

    private static func part(_ url: URL, _ member: String) throws -> StudyDeck {
        let reader = StudyDeck()
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:"/usr/bin/unzip")
        process.arguments = ["-p", url.path, member]
        process.environment = ["LC_ALL":"C"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { if process.isRunning { process.terminate() }; try? pipe.fileHandleForReading.close() }
        var data = Data()
        while let chunk = try pipe.fileHandleForReading.read(upToCount:65536), !chunk.isEmpty {
            try Task.checkCancellation()
            guard data.count + chunk.count <= 2_000_000 else { throw StudyReader.Issue.tooLarge }
            data.append(chunk)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0, let xml = String(data:data,encoding:.utf8),
              !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY"), !xml.contains("\0") else { throw StudyReader.Issue.unreadable }
        let parser = XMLParser(data:data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse() else { throw StudyReader.Issue.unreadable }
        return reader
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String:String] = [:]) {
        switch elementName {
        case "p:sldId":
            if let id = attributes["r:id"] { ids.append(id) }
        case "Relationship":
            if let id = attributes["Id"], let target = attributes["Target"], attributes["TargetMode"] != "External" {
                if paths[id] != nil { parser.abortParsing() }
                paths[id] = target.hasPrefix("/ppt/") ? String(target.dropFirst(5)) : target
            }
        case "a:t": inText = true
        case "a:br": text += "\n"
        default: break
        }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        if name == "a:t" { inText = false }
        if name == "a:p" { text += "\n" }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if inText { text += string } }
}
