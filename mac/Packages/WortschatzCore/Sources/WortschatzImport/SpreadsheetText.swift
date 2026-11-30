import Foundation
import WortschatzCore

/// Spreadsheet and flashcard-app exports as tab-separated lines for the parser:
/// - CSV files that need a real CSV reader: cells with line breaks, or more than two columns
///   (term | translation | example), which the parser's comma detection does not take;
/// - Anki's «Notes in Plain Text» export: header lines (`#separator:tab`, `#html:true`, …), the
///   GUID, note type, deck and tag columns, and HTML in the fields.
///
/// Everything else stays as it is: plain two-column CSV (the parser reads it), and text that only
/// looks like CSV (a space after the comma, as in Quizlet's export of "beau, belle,schön").
enum SpreadsheetText {
    /// The rewritten text, nil when `text` stays as it is.
    static func normalized(_ text: String, name: String, mimeType: String) -> String? {
        if let anki = anki(text) { return anki }
        let ext = ImportFileType.extensionOf(name)
        let type = ImportFileType.normalizedMIME(mimeType)
        let isTable = ["csv", "tsv", "tab"].contains(ext)
            || ["text/csv", "text/tab-separated-values", "application/csv", "application/x-csv"].contains(type)
        return isTable ? csv(text) : nil
    }

    // MARK: - CSV

    struct Field: Equatable {
        var text: String
        /// The cell was written in quotes.
        var quoted: Bool
    }

    /// The records of `text` split at `separator` like RFC 4180: a cell starting with a quote runs
    /// to its closing quote (separators and line breaks inside are text, `""` is a quote). A quote
    /// inside an unquoted cell is kept. nil for an unclosed quote or text after a closing quote.
    static func records(_ text: String, separator: Unicode.Scalar) -> [[Field]]? {
        var records: [[Field]] = []
        var record: [Field] = []
        var field = String.UnicodeScalarView()
        var quoted = false
        var inQuotes = false
        var closed = false
        func endField() {
            record.append(Field(text: String(field), quoted: quoted))
            field = String.UnicodeScalarView()
            quoted = false
            closed = false
        }
        var scalars = text.unicodeScalars.makeIterator()
        var pending: Unicode.Scalar?
        func next() -> Unicode.Scalar? {
            if let c = pending {
                pending = nil
                return c
            }
            return scalars.next()
        }
        while let c = next() {
            if inQuotes {
                if c == "\"" {
                    let after = next()
                    if after == "\"" {
                        field.append("\"")
                    } else {
                        inQuotes = false
                        closed = true
                        pending = after
                    }
                } else {
                    field.append(c)
                }
            } else if c == separator {
                endField()
            } else if c == "\n" || c == "\r" {
                endField()
                records.append(record)
                record = []
                if c == "\r" {
                    let after = next()
                    if after != "\n" { pending = after }
                }
            } else if closed {
                return nil
            } else if c == "\"" && field.isEmpty && !quoted {
                quoted = true
                inQuotes = true
            } else {
                field.append(c)
            }
        }
        if inQuotes { return nil }
        if !record.isEmpty || !field.isEmpty || quoted {
            endField()
            records.append(record)
        }
        return records
    }

    /// A CSV file as tab-separated lines, nil when it does not need rewriting or does not read as
    /// a consistent table: one separator (tab, semicolon or comma) gives the same number of cells
    /// (at least two) on 80 % of the non-empty rows.
    static func csv(_ text: String) -> String? {
        var best: (records: [[Field]], separator: Unicode.Scalar, share: Double)?
        for separator in ["\t", ";", ","] as [Unicode.Scalar] {
            guard let records = records(text, separator: separator) else { continue }
            let rows = records.filter { !isEmpty($0) }
            guard rows.count >= 2 else { continue }
            var counts: [Int: Int] = [:]
            for row in rows { counts[row.count, default: 0] += 1 }
            guard let common = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }),
                  common.key >= 2 else { continue }
            let share = Double(common.value) / Double(rows.count)
            if share >= 0.8 && (best == nil || share > best!.share) { best = (records, separator, share) }
        }
        guard let best else { return nil }
        let records = best.records
        // Written by hand, not exported: "beau, belle,schön".
        if best.separator != "\t",
           records.contains(where: { row in row.dropFirst().contains { !$0.quoted && $0.text.first == " " } }) {
            return nil
        }
        let needsReader = records.contains { row in
            row.count > 2 || row.contains { $0.quoted && $0.text.contains(where: \.isNewline) }
        }
        guard needsReader else { return nil }
        return records.map { tabLine($0.map(\.text)) }.joined(separator: "\n")
    }

    // MARK: - Anki

    /// Header keys of Anki's text export (`#key:value` lines before the notes).
    private static let ankiKeys: Set<String> = [
        "separator", "html", "tags column", "deck column", "notetype column", "guid column", "columns", "deck",
        "notetype", "tags", "if matches",
    ]

    /// Anki's «Notes in Plain Text» export (it starts with `#separator:` or `#html:`) as tab-separated
    /// lines of the note fields; nil for other text.
    static func anki(_ text: String) -> String? {
        guard text.hasPrefix("#separator:") || text.hasPrefix("#html:") else { return nil }
        var header: [String: String] = [:]
        var rest = Substring(text)
        while rest.hasPrefix("#") {
            let end = rest.firstIndex(where: \.isNewline) ?? rest.endIndex
            let line = rest[rest.index(after: rest.startIndex)..<end]
            guard let colon = line.firstIndex(of: ":") else { break }
            let key = line[..<colon].lowercased()
            guard ankiKeys.contains(key) else { break }
            header[key] = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            rest = end < rest.endIndex ? rest[rest.index(after: end)...] : rest[end...]
        }
        let separator: Unicode.Scalar
        switch header["separator"]?.lowercased() {
        case nil, "tab": separator = "\t"
        case "comma": separator = ","
        case "semicolon": separator = ";"
        case "space": separator = " "
        case "pipe": separator = "|"
        case "colon": separator = ":"
        case let value?: separator = value.unicodeScalars.count == 1 ? value.unicodeScalars.first! : "\t"
        }
        let html = header["html"]?.lowercased() == "true"
        let metaColumns = Set(["guid column", "notetype column", "deck column", "tags column"].compactMap { header[$0].flatMap(Int.init) })
        let body = String(rest)
        let records = records(body, separator: separator)
            ?? body.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
                line.split(separator: Character(separator), omittingEmptySubsequences: false).map { Field(text: String($0), quoted: false) }
            }
        let lines = records.compactMap { record -> String? in
            let fields = record.enumerated().filter { !metaColumns.contains($0.offset + 1) }
                .map { html ? plainText(fromHTML: $0.element.text) : $0.element.text }
            let line = tabLine(fields)
            return line.isEmpty ? nil : line
        }
        return lines.joined(separator: "\n")
    }

    /// The text of an HTML field: line breaks and block ends become spaces, other tags and sound
    /// references (`[sound:x.mp3]`) are removed, entities decoded.
    static func plainText(fromHTML html: String) -> String {
        guard html.contains(where: { $0 == "<" || $0 == "&" || $0 == "[" }) else { return html }
        var out = ""
        var s = Substring(html)
        while let c = s.first {
            if c == "<", s.dropFirst().first.map({ $0.isLetter || $0 == "/" }) == true, let close = s.firstIndex(of: ">") {
                let name = s.dropFirst().drop(while: { $0 == "/" }).prefix(while: \.isLetter).lowercased()
                if ["br", "div", "p", "li", "tr", "td", "th"].contains(name) { out += " " }
                s = s[s.index(after: close)...]
            } else if c == "&", let semicolon = s.prefix(12).firstIndex(of: ";"),
                      let decoded = entity(s[s.index(after: s.startIndex)..<semicolon]) {
                out += decoded
                s = s[s.index(after: semicolon)...]
            } else if s.hasPrefix("[sound:"), let close = s.firstIndex(of: "]") {
                s = s[s.index(after: close)...]
            } else {
                out.append(c)
                s = s.dropFirst()
            }
        }
        return out
    }

    private static func entity(_ name: Substring) -> String? {
        switch name {
        case "nbsp", "ensp", "emsp", "thinsp": return " "
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        default:
            guard name.hasPrefix("#") else { return nil }
            let digits = name.dropFirst()
            let value = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
        }
    }

    // MARK: - Output

    private static func isEmpty(_ record: [Field]) -> Bool {
        record.allSatisfy { JSCompat.trim($0.text).isEmpty }
    }

    /// The cells as one tab-separated line: line breaks, tabs and runs of spaces inside a cell
    /// become one space, cells are trimmed, empty cells at the end are dropped.
    private static func tabLine(_ cells: [String]) -> String {
        var cells = cells.map { cell in
            cell.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        while cells.last?.isEmpty == true { cells.removeLast() }
        return cells.joined(separator: "\t")
    }
}
