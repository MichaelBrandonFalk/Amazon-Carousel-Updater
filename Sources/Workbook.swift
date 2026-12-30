import Foundation

struct AppFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Rail: Codable {
    let position: Int
    let name: String
    let titles: [String]
    let dynamic: Bool
    var skipContent: Bool { dynamic || titles.isEmpty || normalized(name) == "leavingsoon" }
}

struct RailSheet {
    let name: String
    let rails: [Rail]
}

func normalized(_ value: String) -> String {
    value.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
}

func railsForPositions(_ value: String, rails: [Rail]) throws -> [Rail] {
    let tokens = value.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-").components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    var selected = Set<Int>()
    for token in tokens {
        guard token.range(of: "^\\d+(?:\\s*-\\s*\\d+)?$", options: .regularExpression) != nil else { throw AppFailure("Enter Column A positions such as 5-10 or 5,7,10.") }
        let parts = token.components(separatedBy: "-").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard let low = parts[0], let high = parts.last ?? nil, low > 0, high >= low else { throw AppFailure("Use positive positions and ascending ranges.") }
        let matches = rails.filter { $0.position >= low && $0.position <= high }
        guard !matches.isEmpty else { throw AppFailure("No worksheet carousel matches position \(token).") }
        selected.formUnion(matches.map(\.position))
    }
    return rails.filter { selected.contains($0.position) }
}

func selectedCarouselOrder(_ existing: [String], rails: [Rail]) throws -> [String] {
    let keys = Set(rails.map { normalized($0.name) })
    for rail in rails {
        guard rail.position >= 2, rail.position <= existing.count, existing.filter({ normalized($0) == normalized(rail.name) }).count == 1 else { throw AppFailure("Cannot safely place \(rail.name) at position \(rail.position).") }
    }
    var result = existing.filter { !keys.contains(normalized($0)) }
    for rail in rails.sorted(by: { $0.position < $1.position }) { result.insert(existing.first { normalized($0) == normalized(rail.name) }!, at: rail.position - 1) }
    return result
}

func canonicalTitle(_ target: String) -> String {
    let aliases = ["whc": "When Hope Calls", "iggyandmrkrik": "Iggy and Mr. Kirk", "acindereallachristmasball": "A Cinderella Christmas Ball", "watchmaker": "Ainsley McGregor Mysteries: A Case for the Watchmaker", "athousandtomorrows": "Karen Kingsburys A Thousand Tomorrows"]
    return aliases[normalized(target)] ?? target
}
func existingPinnedTitle(_ target: String, pins: [String]) throws -> String? {
    let canonical = canonicalTitle(target)
    let exact = pins.filter { normalized($0) == normalized(canonical) }
    guard exact.count <= 1 else { throw AppFailure("Ambiguous pinned title: " + target) }
    if let match = exact.first { return match }
    if canonical.range(of: "season\\s*\\d+", options: [.regularExpression, .caseInsensitive]) != nil { return nil }
    let seasons = pins.filter { normalized($0.replacingOccurrences(of: "[\\s:,-]+season\\s*\\d+.*$", with: "", options: [.regularExpression, .caseInsensitive])) == normalized(canonical) }
    if seasons.count == 1 { return seasons[0] }
    let first = seasons.filter { normalized($0) == normalized(canonical) + "season1" }
    if first.count == 1 { return first[0] }
    guard first.count <= 1 else { throw AppFailure("Ambiguous pinned Season 1: " + target) }
    return nil
}
func workbookColumn(_ reference: String) throws -> Int {
    guard reference.range(of: "^[A-Za-z]{1,3}[1-9][0-9]{0,6}$", options: .regularExpression) != nil else { throw AppFailure("Invalid workbook cell reference.") }
    let letters = reference.uppercased().utf8.prefix { $0 >= 65 && $0 <= 90 }
    let column = letters.reduce(0) { $0 * 26 + Int($1 - 64) }
    let row = Int(reference.dropFirst(letters.count)) ?? 0
    guard column <= 16384, row <= 1048576 else { throw AppFailure("Invalid workbook cell reference.") }
    return column
}
struct RailMove { let name: String; let position: Int; let direction: String }
func fullCarouselOrder(_ existing: [String], names: [String]) throws -> [String] {
    let wanted = Set(names.map(normalized))
    guard wanted.count == names.count else { throw AppFailure("Duplicate target carousel.") }
    for name in names { guard existing.filter({ normalized($0) == normalized(name) }).count == 1 else { throw AppFailure("Carousel is missing or ambiguous: " + name) } }
    return names.map { name in existing.first { normalized($0) == normalized(name) }! } + existing.filter { !wanted.contains(normalized($0)) }
}
func carouselMoves(_ existing: [String], expected: [String], allowedNames: [String]) throws -> [RailMove] {
    let allowed = Set(allowedNames.map(normalized)), pinned = normalized("Top 10 in the U.S.")
    guard normalized(existing.first ?? "") == pinned, normalized(expected.first ?? "") == pinned, !allowed.contains(pinned), existing.filter({ normalized($0) == pinned }).count == 1 else { throw AppFailure("Top 10 must remain uniquely at position 1.") }
    func counts(_ values: [String]) -> [String: Int] { values.reduce(into: [:]) { $0[normalized($1), default: 0] += 1 } }
    guard counts(existing) == counts(expected) else { throw AppFailure("Carousel inventory changed.") }
    for name in allowed { guard existing.filter({ normalized($0) == name }).count == 1 else { throw AppFailure("Selected carousel is missing or ambiguous.") } }
    guard existing.filter({ !allowed.contains(normalized($0)) }).map(normalized) == expected.filter({ !allowed.contains(normalized($0)) }).map(normalized) else { throw AppFailure("Unselected carousel order changed.") }
    var current = existing, moves: [RailMove] = []
    func swap(_ source: Int, _ destination: Int) throws {
        let name = current[source]
        guard source > 0, destination > 0, allowed.contains(normalized(name)) else { throw AppFailure("Unsafe carousel move.") }
        current.swapAt(source, destination)
        moves.append(RailMove(name: name, position: destination, direction: destination > source ? "down" : "up"))
    }
    for index in expected.indices.dropFirst() {
        if normalized(current[index]) == normalized(expected[index]) { continue }
        if allowed.contains(normalized(expected[index])) {
            guard var source = current.indices.dropFirst(index).first(where: { normalized(current[$0]) == normalized(expected[index]) }) else { throw AppFailure("Cannot find the target carousel.") }
            while source > index { try swap(source, source - 1); source -= 1 }
        } else {
            guard var source = current.indices.dropFirst(index).first(where: { !allowed.contains(normalized(current[$0])) }), normalized(current[source]) == normalized(expected[index]) else { throw AppFailure("Unselected carousel order changed.") }
            while source > index { try swap(source - 1, source); source -= 1 }
        }
    }
    guard current.map(normalized) == expected.map(normalized) else { throw AppFailure("Carousel plan did not converge.") }
    return moves
}

private final class XMLReader: NSObject, XMLParserDelegate {
    var start: ((String, [String: String]) -> Void)?
    var end: ((String) -> Void)?
    var characters: ((String) -> Void)?
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes attributeDict: [String: String]) { start?(elementName, attributeDict) }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) { end?(elementName) }
    func parser(_ parser: XMLParser, foundCharacters string: String) { characters?(string) }
    func parse(_ data: Data) throws {
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = self
        guard parser.parse() else { throw AppFailure("Invalid workbook XML: \(parser.parserError?.localizedDescription ?? "unknown error")") }
    }
}

final class WorkbookReader {
    private let url: URL
    private var entries = Set<String>()
    private var readBytes = 0
    init(url: URL) { self.url = url }

    private func unzip(_ args: [String], limit: Int = 32_000_000) throws -> Data {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        task.arguments = args
        let output = Pipe()
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        try task.run()
        defer { if task.isRunning { task.terminate(); task.waitUntilExit() } }
        var data = Data()
        while let chunk = try output.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
            data.append(chunk)
            if data.count > limit { task.terminate(); task.waitUntilExit(); throw AppFailure("Workbook XML exceeds the supported size.") }
        }
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw AppFailure("Cannot read this .xlsx workbook. Save it as an unencrypted Excel workbook and try again.") }
        return data
    }

    private func read(_ path: String) throws -> Data {
        guard entries.contains(path), !path.contains("..") else { throw AppFailure("Workbook component is missing or unsafe: \(path)") }
        let data = try unzip(["-p", url.path, path])
        readBytes += data.count
        guard readBytes <= 128_000_000 else { throw AppFailure("Workbook XML exceeds the supported size.") }
        return data
    }

    func sheets() throws -> [RailSheet] {
        readBytes = 0
        guard url.pathExtension.lowercased() == "xlsx" else { throw AppFailure("Choose an .xlsx workbook.") }
        let fileSize = (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        guard fileSize < 25_000_000 else { throw AppFailure("Choose a workbook smaller than 25 MB.") }
        let listing = try unzip(["-Z1", url.path], limit: 2_000_000)
        entries = Set(String(decoding: listing, as: UTF8.self).split(separator: "\n").map(String.init))
        guard entries.count <= 20_000 else { throw AppFailure("Workbook has too many ZIP entries.") }
        var relationships: [String: String] = [:]
        let relParser = XMLReader()
        relParser.start = { name, attrs in
            if name == "Relationship", attrs["TargetMode"] != "External", let id = attrs["Id"], let target = attrs["Target"] {
                relationships[id] = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
            }
        }
        try relParser.parse(read("xl/_rels/workbook.xml.rels"))
        var visibleSheets: [(String, String)] = []
        let workbookParser = XMLReader()
        workbookParser.start = { name, attrs in
            if name == "sheet", attrs["state", default: "visible"] == "visible", let title = attrs["name"], let id = attrs["r:id"], let path = relationships[id] { visibleSheets.append((title, path)) }
        }
        try workbookParser.parse(read("xl/workbook.xml"))
        var strings: [String] = []
        if entries.contains("xl/sharedStrings.xml") {
            let parser = XMLReader()
            var collecting = false, text = "", inText = false
            parser.start = { name, _ in
                if name == "si" { collecting = true; text = "" }
                if name == "t" { inText = true }
            }
            parser.characters = { if collecting && inText { text += $0 } }
            parser.end = { name in
                if name == "t" { inText = false }
                if name == "si" { strings.append(text); collecting = false }
            }
            try parser.parse(read("xl/sharedStrings.xml"))
        }
        var result: [RailSheet] = []
        for (name, path) in visibleSheets {
            let rows = try parseRows(read(path), strings: strings)
            if let rails = try railRows(rows, sheetName: name), !rails.isEmpty { result.append(RailSheet(name: name, rails: rails)) }
        }
        guard !result.isEmpty else { throw AppFailure("No visible worksheet has Position and Rail Name headers.") }
        return result
    }

    private func parseRows(_ data: Data, strings: [String]) throws -> [[Int: String]] {
        let parser = XMLReader()
        var rows: [[Int: String]] = [], row: [Int: String] = [:]
        var invalidReference = false, invalidSharedString = false
        var column = 0, type = "", value = "", inline = "", capture = "", formula = false
        parser.start = { name, attrs in
            if name == "row" { row = [:] }
            if name == "c" {
                do { column = try workbookColumn(attrs["r", default: ""]) }
                catch { invalidReference = true; column = 0 }
                type = attrs["t", default: ""]; value = ""; inline = ""; formula = false
            }
            if name == "f" { formula = true }
            if name == "v" || name == "t" { capture = name }
        }
        parser.characters = { text in
            if capture == "v" { value += text }
            if capture == "t" { inline += text }
        }
        parser.end = { name in
            if name == "v" || name == "t" { capture = "" }
            if name == "c" {
                var text = type == "inlineStr" ? inline : value
                if type == "s" {
                    if !value.isEmpty, value.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }), let index = Int(value), strings.indices.contains(index) { text = strings[index] }
                    else { invalidSharedString = true }
                }
                // Cached formula values are data; formulas themselves are never executed.
                if formula && text.isEmpty { text = "" }
                row[column] = text.replacingOccurrences(of: "\u{00a0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if name == "row" { rows.append(row) }
        }
        try parser.parse(data)
        guard !invalidReference else { throw AppFailure("Invalid workbook cell reference.") }
        guard !invalidSharedString else { throw AppFailure("Invalid workbook shared-string reference.") }
        return rows
    }

    private func railRows(_ rows: [[Int: String]], sheetName: String) throws -> [Rail]? {
        guard let headerIndex = rows.firstIndex(where: { row in row.values.contains(where: { $0.lowercased() == "position" }) && row.values.contains(where: { $0.lowercased() == "rail name" }) }) else { return nil }
        let header = rows[headerIndex]
        for label in ["position", "rail name"] {
            guard header.values.filter({ $0.lowercased() == label }).count == 1 else { throw AppFailure("\(sheetName): ambiguous required header \(label).") }
        }
        let positionColumn = header.first(where: { $0.value.lowercased() == "position" })!.key
        let railColumn = header.first(where: { $0.value.lowercased() == "rail name" })!.key
        let titleColumns = header.keys.sorted().filter { col in
            header[col, default: ""].range(of: "^(?:#\\s*\\d+\\s*)?title$", options: .regularExpression.union(.caseInsensitive)) != nil
        }.prefix(6)
        var rails: [Rail] = [], usedPositions = Set<Int>(), usedNames = Set<String>()
        for row in rows.dropFirst(headerIndex + 1) {
            let name = row[railColumn, default: ""]
            let positionText = row[positionColumn, default: ""]
            let titles = titleColumns.map { row[$0, default: ""] }.filter { !$0.isEmpty }
            if name.isEmpty || (positionText.isEmpty && titles.isEmpty) { continue }
            guard let number = Double(positionText), number.isFinite, number >= 1, number <= 1000, number.rounded() == number else { throw AppFailure("\(sheetName): invalid position for \(name).") }
            let position = Int(number)
            guard usedPositions.insert(position).inserted, usedNames.insert(normalized(name)).inserted else { throw AppFailure("\(sheetName): duplicate position or rail name at \(name).") }
            if normalized(name) == normalized("Top 10 in the U.S.") { continue }
            let dynamic = titles.count == 1 && titles[0].lowercased() == "dynamic"
            if !dynamic && Set(titles.map(normalized)).count != titles.count { throw AppFailure("\(name) has duplicate leading title targets.") }
            rails.append(Rail(position: position, name: name, titles: dynamic ? [] : titles, dynamic: dynamic))
        }
        let sorted = rails.sorted { $0.position < $1.position }
        if sorted.first?.position == 1 {
            guard sorted.allSatisfy({ $0.position < 1000 }) else { throw AppFailure("\(sheetName): shifted position exceeds 1000.") }
            return sorted.map { Rail(position: $0.position + 1, name: $0.name, titles: $0.titles, dynamic: $0.dynamic) }
        }
        return sorted
    }
}
