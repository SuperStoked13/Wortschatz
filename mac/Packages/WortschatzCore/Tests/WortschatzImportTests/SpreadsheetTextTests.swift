import Foundation
import Testing
import WortschatzCore
@testable import WortschatzImport

@Suite("SpreadsheetText (CSV and Anki exports)")
struct SpreadsheetTextTests {
    static func cards(_ text: String) -> [String] {
        VocabParser.parseVocab(text, options: ParseOptions(termLang: .fr, defLang: .de)).cards.map { "\($0.term) = \($0.definition)" }
    }

    @Test("A three-column CSV with a header row becomes term and translation cards")
    func threeColumns() {
        let csv = """
            Begriff,Übersetzung,Beispiel
            le château,das Schloss,Le château est très vieux.
            "beau, belle",schön,Il fait beau aujourd'hui.
            la porte,die Tür,"Ferme la porte, s'il te plaît."
            fatigué,müde,Je suis fatigué ce soir.
            """
        let text = SpreadsheetText.normalized(csv, name: "vokabeln.csv", mimeType: "")
        #expect(text?.split(separator: "\n").first == "Begriff\tÜbersetzung\tBeispiel")
        #expect(Self.cards(text ?? "") == ["le château = das Schloss", "beau, belle = schön", "la porte = die Tür", "fatigué = müde"])
    }

    @Test("Cells with line breaks and quotes stay one card")
    func multilineCells() {
        let csv = "Französisch;Deutsch\r\nêtre en train de faire qc;\"gerade dabei sein,\r\netw. zu tun\"\r\n\"dire \"\"bonjour\"\"\";\"\"\"Guten Tag\"\" sagen\"\r\nla rue;die Strasse\r\n"
        let text = SpreadsheetText.normalized(csv, name: "export.csv", mimeType: "")
        #expect(text == "Französisch\tDeutsch\nêtre en train de faire qc\tgerade dabei sein, etw. zu tun\ndire \"bonjour\"\t\"Guten Tag\" sagen\nla rue\tdie Strasse")
        #expect(Self.cards(text ?? "").contains("être en train de faire qc = gerade dabei sein, etw. zu tun"))
    }

    @Test("Plain two-column CSV, hand-written commas and other text files stay as they are")
    func unchanged() {
        #expect(SpreadsheetText.normalized("la fenêtre;das Fenster\r\nle rôle;die Rolle\r\n", name: "a.csv", mimeType: "") == nil)
        #expect(SpreadsheetText.normalized("\"beau, belle\",schön\nla rue,die Strasse", name: "a.csv", mimeType: "") == nil)
        // Quizlet's comma export: a space after the comma is text, not a cell.
        #expect(SpreadsheetText.normalized(
            "beau, belle,schön\nla rue,die Strasse\nle chat,die Katze\nla porte,die Tür\nle frère,der Bruder", name: "a.csv", mimeType: "") == nil)
        #expect(SpreadsheetText.normalized("a,b,c\nd,e,f", name: "liste.txt", mimeType: "text/plain") == nil)
        // Unclosed quote, text after a closing quote.
        #expect(SpreadsheetText.normalized("\"a,b,c\nd,e,f", name: "a.csv", mimeType: "") == nil)
        #expect(SpreadsheetText.normalized("\"a\"x,b,c\nd,e,f", name: "a.csv", mimeType: "") == nil)
    }

    @Test("The CSV MIME type counts like the extension")
    func mimeType() {
        #expect(SpreadsheetText.normalized("a,b,c\nd,e,f", name: "", mimeType: "text/csv; charset=utf-8") == "a\tb\tc\nd\te\tf")
    }

    @Test("Anki exports lose their header lines, meta columns and HTML")
    func anki() {
        let export = """
            #separator:tab
            #html:true
            #guid column:1
            #notetype column:2
            #deck column:3
            #tags column:6
            Ab1\tBasic\tFranzösisch\t<b>se lever</b>\taufstehen\tunite4
            Ab2\tBasic\tFranzösisch\tl'œuf&nbsp;(m.)\tdas Ei [sound:ei.mp3]\t
            Ab3\tBasic\tFranzösisch\t"être en train de faire qc"\tgerade dabei sein,<br>etw. zu tun\tunite4 verben
            Ab4\tBasic\tFranzösisch\tle cœur\t&lt;Herz&gt; &#x2665; &#252;\t

            """
        #expect(SpreadsheetText.normalized(export, name: "Französisch.txt", mimeType: "") == """
            se lever\taufstehen
            l'œuf (m.)\tdas Ei
            être en train de faire qc\tgerade dabei sein, etw. zu tun
            le cœur\t<Herz> ♥ ü
            """)
    }

    @Test("Anki separators by name, plain fields without HTML")
    func ankiSeparators() {
        #expect(SpreadsheetText.anki("#separator:Semicolon\n#html:false\nle chat;die Katze\na <b>;b") == "le chat\tdie Katze\na <b>\tb")
        #expect(SpreadsheetText.anki("#separator:|\nle chat|die Katze") == "le chat\tdie Katze")
        #expect(SpreadsheetText.anki("# Vokabeln\nle chat\tdie Katze") == nil)
    }

    @Test("HTML text: tags and entities")
    func html() {
        #expect(SpreadsheetText.plainText(fromHTML: "<div>a</div><div>b &amp; c</div>") == " a  b & c ")
        #expect(SpreadsheetText.plainText(fromHTML: "x < y > z &unknown; &#65;") == "x < y > z &unknown; A")
    }
}
