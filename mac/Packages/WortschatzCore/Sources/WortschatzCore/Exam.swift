import Foundation

// Prüfungsmodus (exam): a vocabulary test over a set on one page, graded like a test at school
// with a Swiss grade from 1 to 6 (or, as chosen, a German or American one or a percentage: `GradeScale`).
// Came first on the Mac; ported to Website/src/core/exam.js (Swiss only) and Windows Exam.cs.
//
// Grading reuses the Write and Learn grader (`Grading`, `Synonyms`) in two passes: first with
// only the forms that are no mistake at all (one of several answers, optional brackets,
// abbreviations, capitals outside German; a German noun's small first letter is noted here as a
// small mistake), then with the small mistakes allowed (a typo, missing accents, a missing
// article or reflexive pronoun). How much a small mistake costs is the exam's tolerance. An exam records nothing: mastery stays with
// Lernen and Schreiben.

/// How small mistakes count in an exam (`ExamSettings.tolerance`).
public enum ExamTolerance: String, Codable, Sendable, CaseIterable, Hashable {
    /// Only fully right answers score.
    case strict
    /// A small mistake costs half a point.
    case half
    /// Small mistakes cost nothing.
    case lenient

    /// The points of an answer with a small mistake.
    public var minorPoints: Double {
        switch self {
        case .strict: 0
        case .half: 0.5
        case .lenient: 1
        }
    }
}

/// The school grades an exam is marked with (`ExamSettings.scale`); Swiss unless chosen otherwise,
/// in either language of the app.
public enum GradeScale: String, Codable, Sendable, CaseIterable, Hashable {
    /// 6 to 1 in tenths, 6 is the best, 4 passes (1 + 5 × the share of points).
    case swiss
    /// 1 to 6, 1 is the best, 4 passes (the IHK key: from 92, 81, 67, 50 and 30 %).
    case german
    /// A to F, A is the best, D passes (from 90, 80, 70 and 60 %).
    case american
    /// The share of points, 0 to 100 % in whole percent; 60 % passes (where the Swiss 4 is).
    case percent
}

/// An exam's grade on its scale (`Exam.grade(points:of:scale:)`).
public struct ExamGrade: Sendable, Equatable, Hashable {
    /// How good the grade is: the results' colour (green from `.good`), confetti for `.top`.
    public enum Level: Int, Sendable, Comparable {
        case fail, pass, good, top

        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    public let scale: GradeScale
    /// Swiss: 1…6 in tenths (6 the best); German 1…6 (1 the best); American 1…5 for A…F; percent
    /// 0…100.
    public let value: Double
    /// Every point.
    public let isPerfect: Bool

    public init(scale: GradeScale, value: Double, isPerfect: Bool) {
        self.scale = scale
        self.value = value
        self.isPerfect = isPerfect
    }

    /// "5.3" (Swiss, always one decimal), "2" (German), "B" (American), "85 %" (percent).
    public var text: String {
        switch scale {
        case .swiss: Exam.gradeText(value)
        case .german: "\(Int(value))"
        case .american: ["A", "B", "C", "D", "F"][min(4, max(0, Int(value) - 1))]
        case .percent: L("%@ %%", "\(Int(value))")
        }
    }

    public var level: Level {
        switch scale {
        case .swiss: value >= 5.5 ? .top : value >= 5 ? .good : value >= 4 ? .pass : .fail
        // 1 (A) the best, 4 (D) the last that passes.
        case .german, .american: value <= 1 ? .top : value <= 2 ? .good : value <= 4 ? .pass : .fail
        case .percent: value >= 90 ? .top : value >= 80 ? .good : value >= 60 ? .pass : .fail
        }
    }

    public var passes: Bool { level != .fail }

    /// The results' title: the Swiss verdicts by grade (by share for a percentage), the grade's
    /// name in Germany.
    public var verdict: String {
        if scale == .swiss { return Exam.verdict(value) }
        if isPerfect { return L("Perfekt!") }
        switch (scale, Int(value)) {
        case (.percent, 90...): return L("Hervorragend!")
        case (.percent, 80...): return L("Sehr gut!")
        case (.percent, 70...): return L("Gut gemacht!")
        case (.percent, 60...): return L("Bestanden!")
        case (.american, 1): return L("Hervorragend!")
        case (.american, 2): return L("Sehr gut!")
        case (.american, 3): return L("Gut gemacht!")
        case (.american, 4): return L("Bestanden!")
        case (.american, _), (.percent, _): return L("Noch nicht genügend")
        case (_, 1): return L("Sehr gut!")
        case (_, 2): return L("Gut!")
        case (_, 3): return L("Befriedigend")
        case (_, 4): return L("Ausreichend")
        case (_, 5): return L("Mangelhaft")
        default: return L("Ungenügend")
        }
    }
}

/// The settings of an exam ("Prüfung einrichten"); the app keeps them for every set.
public struct ExamSettings: Codable, Sendable, Equatable, Hashable {
    /// Time limit in minutes; 0 = none.
    public var minutes: Int
    /// How many words are asked; 0 = all of them.
    public var count: Int
    /// The side that is answered (`.both`: chosen at random for each question).
    public var answerWith: AnswerWith
    public var tolerance: ExamTolerance
    /// Only the starred cards (when the set has any).
    public var starredOnly: Bool
    /// The grades ("Notensystem").
    public var scale: GradeScale

    public init(
        minutes: Int = 10, count: Int = 20, answerWith: AnswerWith = .term, tolerance: ExamTolerance = .half,
        starredOnly: Bool = false, scale: GradeScale = .swiss
    ) {
        self.minutes = minutes
        self.count = count
        self.answerWith = answerWith
        self.tolerance = tolerance
        self.starredOnly = starredOnly
        self.scale = scale
    }

    public static let `default` = ExamSettings()

    /// The time limits offered (minutes, 0 = none).
    public static let minuteChoices = [0, 5, 10, 15, 20, 30, 45]
    /// The numbers of words offered (0 = all).
    public static let countChoices = [10, 15, 20, 30, 0]

    /// Lenient decoding: every missing or invalid field takes its default, numbers snap to the
    /// nearest choice offered (so the settings page always has one selected).
    public init(from decoder: any Decoder) throws {
        let d = ExamSettings.default
        let o = (try? JSONValue(from: decoder))?.objectValue ?? [:]
        minutes = o["minutes"]?.finiteNumber.map { Self.nearest($0, in: Self.minuteChoices) } ?? d.minutes
        count = o["count"]?.finiteNumber.map { Self.nearest($0, in: Self.countChoices) } ?? d.count
        answerWith = o["answerWith"]?.stringValue.flatMap(AnswerWith.init(rawValue:)) ?? d.answerWith
        tolerance = o["tolerance"]?.stringValue.flatMap(ExamTolerance.init(rawValue:)) ?? d.tolerance
        starredOnly = o["starredOnly"]?.boolValue ?? d.starredOnly
        scale = o["scale"]?.stringValue.flatMap(GradeScale.init(rawValue:)) ?? d.scale
    }

    /// The choice nearest to `value` (the lower one on a tie); 0 ("none", "all") only for 0 or less.
    static func nearest(_ value: Double, in choices: [Int]) -> Int {
        let positive = choices.filter { $0 > 0 }.sorted()
        guard value > 0, let first = positive.first else { return 0 }
        return positive.reduce(first) { best, choice in
            abs(Double(choice) - value) < abs(Double(best) - value) ? choice : best
        }
    }
}

/// A question on the exam sheet, with the texts it was asked with.
public struct ExamQuestion: Codable, Sendable, Equatable, Hashable, Identifiable {
    /// 1-based number on the sheet.
    public var number: Int
    public var cardId: String
    /// The side that is answered (`.term`: the definition is shown, the term typed).
    public var ask: AskSide
    public var prompt: String
    public var expected: String
    public var promptLang: Lang
    public var answerLang: Lang

    public var id: Int { number }

    public init(
        number: Int, cardId: String, ask: AskSide, prompt: String, expected: String, promptLang: Lang, answerLang: Lang
    ) {
        self.number = number
        self.cardId = cardId
        self.ask = ask
        self.prompt = prompt
        self.expected = expected
        self.promptLang = promptLang
        self.answerLang = answerLang
    }

    /// The card as it was asked.
    public var card: Card {
        Card(
            id: cardId, term: ask == .term ? expected : prompt, definition: ask == .term ? prompt : expected)
    }
}

/// How an answer was marked.
public enum ExamMark: String, Codable, Sendable, CaseIterable, Hashable {
    /// Right (a full point).
    case correct
    /// Right but for a small mistake (as many points as the tolerance gives).
    case minor
    case wrong
    /// No answer.
    case blank
}

/// One marked answer.
public struct ExamItemResult: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var question: ExamQuestion
    /// What was typed (trimmed).
    public var given: String
    public var mark: ExamMark
    public var points: Double
    /// The small mistake ("Tippfehler", "Akzente", …), the hint of a wrong answer ("Falscher
    /// Artikel") or why a right answer differs ("Anderes Wort mit gleicher Bedeutung").
    public var note: String?
    /// The answer belongs to another card with the same prompt.
    public var synonym: Bool
    /// That card's answer, which the typed one is compared with (a synonym with a small mistake).
    public var matched: String?

    public var id: Int { question.number }

    public init(
        question: ExamQuestion, given: String, mark: ExamMark, points: Double, note: String? = nil,
        synonym: Bool = false, matched: String? = nil
    ) {
        self.question = question
        self.given = given
        self.mark = mark
        self.points = points
        self.note = note
        self.synonym = synonym
        self.matched = matched
    }
}

/// The marked exam.
public struct ExamResult: Codable, Sendable, Equatable, Hashable {
    public var items: [ExamItemResult]
    public var tolerance: ExamTolerance
    /// The grades it is marked with.
    public var scale: GradeScale
    /// Time taken (ms).
    public var elapsedMs: Double
    /// The time ran out before the exam was handed in.
    public var timedOut: Bool

    public init(
        items: [ExamItemResult], tolerance: ExamTolerance, scale: GradeScale = .swiss, elapsedMs: Double,
        timedOut: Bool
    ) {
        self.items = items
        self.tolerance = tolerance
        self.scale = scale
        self.elapsedMs = elapsedMs
        self.timedOut = timedOut
    }

    public var points: Double { items.reduce(0) { $0 + $1.points } }
    public var maxPoints: Int { items.count }
    /// The grade on the exam's scale.
    public var grade: ExamGrade { Exam.grade(points: points, of: maxPoints, scale: scale) }

    public func count(_ mark: ExamMark) -> Int { items.count { $0.mark == mark } }

    /// The cards worth practising: wrong, left blank, or with a small mistake.
    public var cardIdsToPractise: [String] {
        var seen = Set<String>()
        return items.filter { $0.mark != .correct }.map(\.question.cardId).filter { seen.insert($0).inserted }
    }
}

/// The exam's logic (see the file header).
public enum Exam {
    /// Notes of an answer that count as a small mistake (`.tones`: the accents of pinyin). An
    /// Arabic letter variant (`.variant`) and an answer in pinyin only (`.pinyin`) are no mistake.
    public static let smallMistakes: [GradeNote] = [.article, .pronoun, .letterCase, .accents, .tones, .typo]

    /// Forms that are no mistake (any capitals are fine outside German, where a noun's small first
    /// letter is noted as a small mistake).
    static let acceptedForms = Tolerance(
        articles: false, abbreviations: true, multipleAnswers: true, parentheses: true, ignoreCase: true,
        ignoreAccents: false, typos: false)

    /// The forms that are no mistake plus the small mistakes.
    static let smallMistakesAllowed = Tolerance(
        articles: true, abbreviations: true, multipleAnswers: true, parentheses: true, ignoreCase: true,
        ignoreAccents: true, typos: true)

    // MARK: - The sheet

    /// The cards an exam can ask: both sides with text, each id once, in set order; only
    /// `cardIds` when given (a retake of the wrong ones), else only the starred ones when the
    /// settings ask for them and there are any.
    public static func scope(_ cards: [Card], settings: ExamSettings, cardIds: [String]? = nil) -> [Card] {
        var seen = Set<String>()
        var pool = cards.filter { !$0.id.isEmpty && hasText($0.term) && hasText($0.definition) && seen.insert($0.id).inserted }
        if let cardIds {
            let wanted = Set(cardIds)
            pool = pool.filter { wanted.contains($0.id) }
        } else if settings.starredOnly, pool.contains(where: \.starred) {
            pool = pool.filter(\.starred)
        }
        return pool
    }

    /// How many questions an exam over `available` cards asks.
    public static func questionCount(_ settings: ExamSettings, available: Int) -> Int {
        settings.count > 0 ? min(settings.count, available) : available
    }

    /// The exam sheet: `settings.count` cards of the scope (all for 0) in random order, each
    /// asked on the side the settings say (`.both`: at random).
    public static func makeQuestions(
        cards: [Card], settings: ExamSettings, termLang: Lang, defLang: Lang, cardIds: [String]? = nil,
        rng: RNG = systemRNG()
    ) -> [ExamQuestion] {
        let pool = scope(cards, settings: settings, cardIds: cardIds)
        let picked = JSRandom.shuffled(pool, rng).prefix(questionCount(settings, available: pool.count))
        return picked.enumerated().map { index, card in
            let ask: AskSide =
                switch settings.answerWith {
                case .term: .term
                case .definition: .definition
                case .both: JSRandom.index(rng, 2) == 0 ? .term : .definition
                }
            let askTerm = ask == .term
            return ExamQuestion(
                number: index + 1, cardId: card.id, ask: ask,
                prompt: JSCompat.trim(askTerm ? card.definition : card.term),
                expected: JSCompat.trim(askTerm ? card.term : card.definition), promptLang: askTerm ? defLang : termLang,
                answerLang: askTerm ? termLang : defLang)
        }
    }

    // MARK: - Marking

    /// Marks one answer. `cards`: the set's cards (an answer that is right for another card with
    /// the same prompt counts too).
    public static func mark(
        _ given: String, question: ExamQuestion, cards: [Card], tolerance: ExamTolerance
    ) -> ExamItemResult {
        let answer = JSCompat.trim(given)
        var item = ExamItemResult(question: question, given: answer, mark: .blank, points: 0)
        guard hasText(answer) else { return item }
        let card = question.card
        func graded(_ allowed: Tolerance) -> SynonymGradeResult {
            Synonyms.gradeWithSynonyms(
                given: answer, card: card, cards: cards, ask: question.ask, tolerance: allowed,
                answerLang: question.answerLang)
        }
        /// The answer of the card the typed one matched, when that is another card.
        func matchedAnswer(_ graded: SynonymGradeResult) -> String? {
            graded.matchedCard.map { JSCompat.trim(question.ask == .term ? $0.term : $0.definition) }
        }

        let first = graded(acceptedForms)
        if first.result.correct {
            item.synonym = first.isSynonym
            item.matched = matchedAnswer(first)
            let small = first.result.notes.filter(smallMistakes.contains)
            if small.isEmpty {
                item.mark = .correct
                item.points = 1
                item.note = first.isSynonym ? Labels.NOTE_LABELS[.synonym] : nil
            } else {
                item.mark = .minor
                item.points = tolerance.minorPoints
                item.note = noteText(small)
            }
            return item
        }

        let second = graded(smallMistakesAllowed)
        if second.result.correct {
            item.mark = .minor
            item.points = tolerance.minorPoints
            item.synonym = second.isSynonym
            item.matched = matchedAnswer(second)
            item.note = noteText(second.result.notes.filter(smallMistakes.contains)) ?? Labels.NOTE_LABELS[.typo]
            return item
        }
        item.mark = .wrong
        item.note = second.result.hint.flatMap { Labels.HINT_LABELS[$0] }
        return item
    }

    /// Marks the whole sheet (`answers` by question number).
    public static func evaluate(
        _ questions: [ExamQuestion], answers: [Int: String], cards: [Card], tolerance: ExamTolerance,
        scale: GradeScale = .swiss, elapsedMs: Double, timedOut: Bool = false
    ) -> ExamResult {
        ExamResult(
            items: questions.map { mark(answers[$0.number] ?? "", question: $0, cards: cards, tolerance: tolerance) },
            tolerance: tolerance, scale: scale, elapsedMs: max(0, elapsedMs.isFinite ? elapsedMs : 0),
            timedOut: timedOut)
    }

    // MARK: - The grade

    /// The grade for `points` of `maxPoints` on `scale` (Swiss: `grade(points:of:)`; the others by
    /// the share of points, see `GradeScale`).
    public static func grade(points: Double, of maxPoints: Int, scale: GradeScale) -> ExamGrade {
        let clamped = maxPoints > 0 && points.isFinite ? min(Double(maxPoints), max(0, points)) : 0
        let value: Double =
            switch scale {
            case .swiss: grade(points: points, of: maxPoints)
            case .german: step(clamped, of: maxPoints, from: [92, 81, 67, 50, 30])
            case .american: step(clamped, of: maxPoints, from: [90, 80, 70, 60])
            // Whole percent, halves up (exact: points are halves, so points × 100 is whole).
            case .percent: maxPoints > 0 ? (100 * clamped / Double(maxPoints)).rounded() : 0
            }
        return ExamGrade(scale: scale, value: value, isPerfect: maxPoints > 0 && clamped == Double(maxPoints))
    }

    /// 1 from the first share of points (percent), 2 from the second, …, one more below the last.
    static func step(_ points: Double, of maxPoints: Int, from minimums: [Int]) -> Double {
        // Points are halves, so points × 100 is exact: 23 of 25 is exactly 92 %.
        let index = maxPoints > 0 ? minimums.firstIndex { points * 100 >= Double($0 * maxPoints) } : nil
        return Double((index ?? minimums.count) + 1)
    }

    /// The Swiss grade for `points` of `maxPoints`: 1 + 5 × points / maximum, rounded to tenths
    /// (6 = everything right, 4 = half the points, the pass mark).
    public static func grade(points: Double, of maxPoints: Int) -> Double {
        guard maxPoints > 0, points.isFinite else { return 1 }
        let clamped = min(Double(maxPoints), max(0, points))
        // In tenths in one step: 34.5 of 50 is exactly 4.45 and must round up to 4.5 (going
        // through the share would land on 4.4499… and round down).
        return ((10 + 50 * clamped / Double(maxPoints)).rounded()) / 10
    }

    /// "5.3" (Swiss notation, always one decimal).
    public static func gradeText(_ grade: Double) -> String {
        let tenths = Int((grade * 10).rounded())
        return "\(tenths / 10).\(abs(tenths % 10))"
    }

    /// "17.5" or "18" (points, halves where there are any).
    public static func pointsText(_ points: Double) -> String {
        let halves = Int((points * 2).rounded())
        return halves % 2 == 0 ? "\(halves / 2)" : "\(halves / 2).5"
    }

    /// 4 and above passes.
    public static func passes(_ grade: Double) -> Bool { grade >= 4 }

    /// The results' title by grade.
    public static func verdict(_ grade: Double) -> String {
        switch grade {
        case 6...: L("Perfekt!")
        case 5.5...: L("Hervorragend!")
        case 5...: L("Sehr gut!")
        case 4.5...: L("Gut gemacht!")
        case 4...: L("Bestanden!")
        default: L("Noch nicht genügend")
        }
    }

    // MARK: - Internals

    /// The labels of small mistakes, joined ("Artikel fehlte · Akzente").
    static func noteText(_ notes: [GradeNote]) -> String? {
        let labels = notes.compactMap { Labels.NOTE_LABELS[$0] }
        return labels.isEmpty ? nil : labels.joined(separator: " · ")
    }

    static func hasText(_ s: String) -> Bool {
        s.unicodeScalars.contains { !JSCompat.isWhitespace($0) }
    }

}

/// Texts of the exam settings and results (German source, translated with `L`).
public enum ExamCopy {
    /// "Ohne Zeitlimit", "1 Minute", "10 Minuten".
    public static func minutes(_ minutes: Int) -> String {
        minutes <= 0 ? L("Ohne Zeitlimit") : Labels.plural(minutes, "Minute", "Minuten")
    }

    public static func toleranceTitle(_ tolerance: ExamTolerance) -> String {
        switch tolerance {
        case .strict: L("Streng")
        case .half: L("Halber Punkt")
        case .lenient: L("Grosszügig")
        }
    }

    /// What a small mistake costs.
    public static func toleranceText(_ tolerance: ExamTolerance) -> String {
        switch tolerance {
        case .strict: L("Nur ganz richtige Antworten geben einen Punkt.")
        case .half: L("Ein kleiner Fehler kostet einen halben Punkt.")
        case .lenient: L("Kleine Fehler kosten nichts.")
        }
    }

    /// The scale's country ("Notensystem").
    public static func scaleTitle(_ scale: GradeScale) -> String {
        switch scale {
        case .swiss: L("Schweiz")
        case .german: L("Deutschland")
        case .american: L("USA")
        case .percent: L("Prozent")
        }
    }

    /// The scale's grades in a sentence.
    public static func scaleText(_ scale: GradeScale) -> String {
        switch scale {
        case .swiss: L("Von 6 bis 1, mit Zehnteln. 6 ist die beste Note, ab 4 bestanden.")
        case .german: L("Von 1 bis 6. 1 ist die beste Note, bis 4 bestanden.")
        case .american: L("Von A bis F. A ist die beste Note, bis D bestanden.")
        case .percent: L("Von 0 bis 100 Prozent. Ab 60 Prozent bestanden.")
        }
    }

    /// Which mistakes are small.
    public static var smallMistakesText: String {
        L(
            "Kleine Fehler sind ein Tippfehler, fehlende Akzente, die Grossschreibung deutscher Nomen und ein fehlender Artikel oder ein fehlendes Pronomen. Ein falscher Artikel ist ein Fehler.")
    }

    /// "17.5 von 20 Punkten".
    public static func scoreLine(_ result: ExamResult) -> String {
        L("%@ von %@", Exam.pointsText(result.points), Labels.plural(result.maxPoints, "Punkt", "Punkten"))
    }

    /// The mark's label in the results ("Richtig", "Halber Punkt", …).
    public static func markLabel(_ item: ExamItemResult) -> String {
        switch item.mark {
        case .correct: L("Richtig")
        case .minor:
            switch item.points {
            case 1: L("Richtig")
            case 0.5: L("Halber Punkt")
            default: L("Kleiner Fehler")
            }
        case .wrong: L("Falsch")
        case .blank: L("Keine Antwort")
        }
    }
}
