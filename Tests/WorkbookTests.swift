import Foundation

@main
struct WorkbookTests {
    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        let sheets = try WorkbookReader(url: folder.appendingPathComponent("valid.xlsx")).sheets()
        precondition(sheets.count == 1, "Hidden sheets must not be offered")
        let rails = sheets[0].rails
        precondition(rails.map(\.position) == [2, 3, 4], "Positions must sort numerically")
        for (filename, expected) in [("shift_gaps.xlsx", [2, 6, 10]), ("no_shift.xlsx", [2, 5, 9])] {
            let url = folder.appendingPathComponent(filename)
            let original = try Data(contentsOf: url)
            for _ in 0..<2 {
                let parsed = try WorkbookReader(url: url).sheets()
                precondition(parsed[0].rails.map(\.position) == expected, "Shift once, preserving gaps")
            }
            let after = try Data(contentsOf: url)
            precondition(after == original, "Workbook bytes must remain unchanged")
        }
        do { _ = try WorkbookReader(url: folder.appendingPathComponent("shift_overflow.xlsx")).sheets(); fatalError("Shift overflow accepted") }
        catch { precondition(error.localizedDescription.contains("shifted position exceeds 1000")) }
        precondition(rails[0].name == "Romance", "Shared string names must resolve")
        precondition(rails[1].titles == ["Alpha & Beta", "Second Title"], "Inline XML, whitespace, declared title limit")
        precondition(rails[2].dynamic && rails[2].skipContent, "Dynamic rails must skip content edits")
        precondition(normalized("Café") == normalized("Cafe\u{0301}"))
        precondition(normalized("La Niña") != normalized("La Nia"))
        precondition(canonicalTitle("WHC") == "When Hope Calls")
        let firstSeason = try existingPinnedTitle("WHC", pins: ["When Hope Calls - Season 3", "When Hope Calls - Season 1"])
        precondition(firstSeason == "When Hope Calls - Season 1")
        let needCatalog = try existingPinnedTitle("WHC", pins: ["When Hope Calls - Season 2", "When Hope Calls - Season 3"])
        precondition(needCatalog == nil, "Ambiguous later seasons must allow a Season 1 catalog search")
        let uniqueSeason = try existingPinnedTitle("WHC", pins: ["When Hope Calls: Season 2"])
        precondition(uniqueSeason == "When Hope Calls: Season 2")
        for pins in [["When Hope Calls - Season 1", "When Hope Calls: Season 1"], ["When Hope Calls", "When Hope Calls"]] {
            do { _ = try existingPinnedTitle("WHC", pins: pins); fatalError("Ambiguous pinned series accepted") }
            catch { precondition(error.localizedDescription.lowercased().contains("ambiguous")) }
        }
        for filename in ["invalid_shared_string.xlsx", "duplicate_headers.xlsx"] {
            do { _ = try WorkbookReader(url: folder.appendingPathComponent(filename)).sheets(); fatalError("Malformed workbook accepted") }
            catch { precondition(error.localizedDescription.contains("shared-string") || error.localizedDescription.contains("ambiguous required header")) }
        }
        let lastColumn = try workbookColumn("XFD1048576")
        precondition(lastColumn == 16384)
        for reference in ["XFE1", "A1048577", "A0", String(repeating: "A", count: 1000) + "1"] {
            do { _ = try workbookColumn(reference); fatalError("Invalid cell accepted") } catch {}
        }
        do { _ = try WorkbookReader(url: folder.appendingPathComponent("invalid_reference.xlsx")).sheets(); fatalError("Malformed reference accepted") } catch { precondition(error.localizedDescription.contains("cell reference")) }
        let moveBefore = ["Top 10 in the U.S.", "Other", "A"] + (0..<80).map { "Tail " + String($0) }
        let moveExpected = try selectedCarouselOrder(moveBefore, rails: [Rail(position: 2, name: "A", titles: [], dynamic: false)])
        let directMoves = try carouselMoves(moveBefore, expected: moveExpected, allowedNames: ["A"])
        precondition(directMoves.count == 1, "Nearby promotion must not take a bottom-of-list detour")
        let duplicateBefore = ["Top 10 in the U.S.", "A", "Other", "Other", "B"]
        let duplicateExpected = try selectedCarouselOrder(duplicateBefore, rails: [Rail(position: 4, name: "A", titles: [], dynamic: false), Rail(position: 2, name: "B", titles: [], dynamic: false)])
        var duplicateCurrent = duplicateBefore
        for move in try carouselMoves(duplicateBefore, expected: duplicateExpected, allowedNames: ["A","B"]) {
            let source = duplicateCurrent.firstIndex(of: move.name)!
            precondition(abs(source - move.position) == 1 && move.position > 0)
            duplicateCurrent.swapAt(source, move.position)
        }
        precondition(duplicateCurrent == duplicateExpected)
        let scopeRails = (2...13).map { Rail(position: $0, name: "Rail \($0)", titles: [], dynamic: false) }
        let ranged = try railsForPositions("5-10", rails: scopeRails)
        let listed = try railsForPositions("5,7-8,7", rails: scopeRails)
        precondition(ranged.map(\.position) == [5,6,7,8,9,10], "Use Column A positions, not worksheet row numbers")
        precondition(listed.map(\.position) == [5,7,8], "Deduplicate overlapping selections")
        for input in ["", "0", "8-5", "5.5", "99", "5,99", "5;8"] {
            do { _ = try railsForPositions(input, rails: scopeRails); fatalError("Invalid scope accepted") } catch {}
        }
        let planned = try selectedCarouselOrder(["Top 10 in the U.S.", "B", "Other", "Other", "A", "Tail"], rails: [Rail(position: 3, name: "A", titles: [], dynamic: false), Rail(position: 5, name: "B", titles: [], dynamic: false)])
        precondition(planned == ["Top 10 in the U.S.", "Other", "A", "Other", "B", "Tail"], "Keep unselected relative order and duplicates")
        do {
            _ = try WorkbookReader(url: folder.appendingPathComponent("duplicate.xlsx")).sheets()
            fatalError("Duplicate positions must be rejected")
        } catch { precondition(error.localizedDescription.contains("duplicate")) }
        if CommandLine.arguments.count > 2 {
            let actual = try WorkbookReader(url: URL(fileURLWithPath: CommandLine.arguments[2])).sheets()
            print("Local workbook: \(actual.count) usable sheet(s), \(actual[0].rails.count) rails; values not exported")
        }
        print("WORKBOOK TESTS PASS")
    }
}
