import Foundation

// Word lists, quiz bank and pure rules shared by the solo games and the online boards.
// The same files and rules run on the server (backend/functions/games/party_rules.ts).

// MARK: - Text

nonisolated enum TextFold {
    /// "Œuf à la crème" -> "Oeuf a la creme".
    static func strip(_ s: String) -> String {
        s.replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "Œ", with: "OE")
            .replacingOccurrences(of: "æ", with: "ae").replacingOccurrences(of: "Æ", with: "AE")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr_FR"))
    }
}

// MARK: - Bundled data

nonisolated enum WordBank {
    static let words: [String: [String]] = {
        guard let url = Bundle.main.url(forResource: "words_fr", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [:] }
        return dict
    }()
}

nonisolated struct QuizItem: Decodable, Hashable, Sendable {
    let c: String
    let d: Int
    let q: String
    let a: [String] // first is correct
}

nonisolated struct QuizCategory: Decodable, Hashable, Sendable {
    let key: String
    let label: String
}

struct QuizQuestion: Hashable {
    let q: String
    let answers: [String] // first is correct
    let category: String
    let categoryKey: String
    let difficulty: Int
}

nonisolated enum QuizHistorySnapshot {
    static func record(question: QuizQuestion, selected: String, remaining: Double, points: Int) -> (question: JSONValue, answers: JSONValue) {
        let questionRow = JSONValue.object([
            "q": .string(question.q),
            "a": .array([.string(question.answers.first ?? "")]),
            "shuffled": .array(question.answers.map { JSONValue.string($0) }),
            "c": .string(question.categoryKey),
            "d": .number(Double(question.difficulty)),
        ])
        let answerRow = JSONValue.object(["0": .object([
            "choice": .string(selected),
            "remaining": .number(max(0, remaining)),
            "points": .number(Double(points)),
        ])])
        return (questionRow, answerRow)
    }

    static func detail(questions: [JSONValue], answers: [JSONValue]) -> JSONValue {
        let answerMap = Dictionary(uniqueKeysWithValues: answers.enumerated().map { (String($0.offset), $0.element) })
        return .object(["quiz": .object(["questions": .array(questions), "answers": .object(answerMap)])])
    }
}

nonisolated enum QuizBank {
    private struct File: Decodable { let categories: [QuizCategory]; let questions: [QuizItem] }
    private static let file: File = {
        guard let url = Bundle.main.url(forResource: "quiz_bank", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let f = try? JSONDecoder().decode(File.self, from: data) else { return File(categories: [], questions: []) }
        return f
    }()

    static var categories: [QuizCategory] { file.categories }
    static var all: [QuizItem] { file.questions }

    static func label(_ key: String) -> String {
        key == "mix" ? "Mélange" : categories.first { $0.key == key }?.label ?? key
    }

    private static let level = ["easy": 1, "medium": 2, "hard": 3]
    private static let near = ["easy": [2, 3], "medium": [1, 3], "hard": [2, 1]]

    static func available(category: String, difficulty: String) -> Int {
        all.filter { (category == "mix" || $0.c == category) && (difficulty == "mix" || $0.d == level[difficulty]) }.count
    }

    /// Same selection as the server: category, then level, topped up with the closest level, avoiding recent questions.
    static func pick(category: String, difficulty: String, count: Int) -> [QuizQuestion] {
        let usedKey = "quiz.used.v1"
        let used = Set(UserDefaults.standard.stringArray(forKey: usedKey) ?? [])
        let inCat = all.filter { category == "mix" || $0.c == category }
        func fresh(_ list: [QuizItem]) -> [QuizItem] {
            let f = list.filter { !used.contains($0.q) }
            return f.shuffled() + list.filter { used.contains($0.q) }.shuffled()
        }
        var picked: [QuizItem]
        if difficulty == "mix" {
            picked = Array(fresh(inCat).prefix(count))
        } else {
            picked = Array(fresh(inCat.filter { $0.d == level[difficulty] }).prefix(count))
            for d in near[difficulty] ?? [] where picked.count < count {
                picked += fresh(inCat.filter { $0.d == d }).prefix(count - picked.count)
            }
        }
        if picked.count < count {
            let have = Set(picked.map(\.q))
            picked += fresh(all.filter { !have.contains($0.q) }).prefix(count - picked.count)
        }
        let previous = UserDefaults.standard.stringArray(forKey: usedKey) ?? []
        let newUsed = previous.filter { q in !picked.contains { $0.q == q } } + picked.map(\.q)
        UserDefaults.standard.set(Array(newUsed.suffix(300)), forKey: usedKey)
        return picked.map { QuizQuestion(q: $0.q, answers: $0.a, category: label($0.c), categoryKey: $0.c, difficulty: $0.d) }
    }
}

// MARK: - Pendu

nonisolated enum HangmanRules {
    static let categories: [(String, String)] = [
        ("animaux", "Animaux"), ("pays", "Pays"), ("villes", "Villes"), ("fruits_legumes", "Fruits et légumes"),
        ("metiers", "Métiers"), ("objets", "Objets"), ("sports", "Sports"),
    ]
    static let maxErrors = 6

    static func label(_ key: String) -> String { key == "mix" ? "Mélange" : categories.first { $0.0 == key }?.1 ?? key }
    static func word(_ s: String) -> String { TextFold.strip(s).uppercased() }
    static func isLetter(_ c: Character) -> Bool { ("A"..."Z").contains(String(c)) && c.isASCII }
    static func letterCount(_ s: String) -> Int { word(s).filter(isLetter).count }

    static func difficulty(of s: String) -> String {
        let n = letterCount(s)
        return n <= 6 ? "easy" : n <= 9 ? "medium" : "hard"
    }

    struct Pick: Hashable { let word: String; let display: String; let label: String }

    static func pick(category: String, difficulty: String, avoid: Set<String>) -> Pick? {
        let cats = category == "mix" ? categories.map(\.0) : [category]
        var pool: [Pick] = []
        for c in cats {
            for w in WordBank.words[c] ?? [] where letterCount(w) >= 4 {
                pool.append(Pick(word: word(w), display: w, label: label(c)))
            }
        }
        let fit = pool.filter { self.difficulty(of: $0.display) == difficulty && !avoid.contains($0.word) }
        return fit.randomElement() ?? pool.filter { !avoid.contains($0.word) }.randomElement() ?? pool.randomElement()
    }

    static func mask(_ word: String, guessed: Set<Character>) -> String {
        String(word.map { isLetter($0) ? (guessed.contains($0) ? $0 : "_") : $0 })
    }

    static func points(errors: Int, first: Bool) -> Int { 10 + 2 * max(0, maxErrors - errors) + (first ? 3 : 0) }
}

// MARK: - Petit Bac

nonisolated enum PetitBacRules {
    static let categories: [(String, String)] = [
        ("prenoms", "Prénom"), ("pays", "Pays"), ("villes", "Ville"), ("animaux", "Animal"), ("metiers", "Métier"),
        ("objets", "Objet"), ("fruits_legumes", "Fruit ou légume"), ("celebrites", "Célébrité"), ("sports", "Sport"),
    ]
    static let defaultCategories = ["prenoms", "pays", "villes", "animaux", "metiers", "objets"]
    static let letters: [String] = "ABCDEFGHIJLMNOPRSTV".map(String.init)

    static func label(_ key: String) -> String { categories.first { $0.0 == key }?.1 ?? key }

    static func normalize(_ s: String) -> String {
        var t = TextFold.strip(s).lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "`", with: "'")
        t = t.replacingOccurrences(of: "-", with: " ").replacing(/\s+/, with: " ")
        for _ in 0..<2 { t = t.replacing(/^(le |la |les |l'|l |un |une |des |du |de la |de l'|d')/, with: "") }
        t = t.replacing(/[^a-z' ]/, with: "").replacingOccurrences(of: "'", with: " ").replacing(/\s+/, with: " ")
            .trimmingCharacters(in: .whitespaces)
        return t.split(separator: " ").map { w -> String in
            var w = String(w)
            if w.count > 3, let last = w.last, last == "s" || last == "x" { w.removeLast() }
            return w
        }.joined(separator: " ")
    }

    static let dictionary: [String: Set<String>] = {
        var idx: [String: Set<String>] = [:]
        for (cat, _) in categories {
            var set = Set<String>()
            for w in WordBank.words[cat] ?? [] {
                let n = normalize(w)
                if !n.isEmpty { set.insert(n) }
                if cat == "celebrites" {
                    let parts = n.split(separator: " ")
                    if parts.count > 1, let last = parts.last, last.count >= 3 { set.insert(String(last)) }
                }
            }
            idx[cat] = set
        }
        return idx
    }()

    enum Status: String { case empty, bad, ok, doubt }

    static func status(_ cat: String, letter: String, answer: String) -> Status {
        let n = normalize(answer)
        guard let first = n.first else { return .empty }
        if String(first) != letter.lowercased() { return .bad }
        return dictionary[cat]?.contains(n) == true ? .ok : .doubt
    }

    /// A real answer from the word list, for computer players.
    static func robotAnswer(_ cat: String, letter: String) -> String? {
        let l = letter.lowercased()
        return (WordBank.words[cat] ?? []).filter { normalize($0).hasPrefix(l) }.randomElement()
    }
}

// MARK: - Dominos

nonisolated struct DominoTile: Hashable, Sendable {
    let a: Int
    let b: Int
    init(_ a: Int, _ b: Int) { self.a = a; self.b = b }
    var pips: Int { a + b }
    var isDouble: Bool { a == b }
    func same(_ o: DominoTile) -> Bool { (a == o.a && b == o.b) || (a == o.b && b == o.a) }
    var json: JSONValue { .ints([a, b]) }
    init?(json: JSONValue) {
        let v = json.ints
        guard v.count == 2 else { return nil }
        self.init(v[0], v[1])
    }
}

nonisolated enum DominoSide: String { case left, right }

nonisolated enum DominoRules {
    static func set() -> [DominoTile] {
        var out: [DominoTile] = []
        for a in 0...6 { for b in a...6 { out.append(DominoTile(a, b)) } }
        return out
    }

    static func handSize(_ players: Int) -> Int { players <= 2 ? 7 : 5 }

    static func canPlay(_ t: DominoTile, ends: (Int, Int)?, side: DominoSide) -> Bool {
        guard let ends else { return true }
        let v = side == .left ? ends.0 : ends.1
        return t.a == v || t.b == v
    }

    static func hasMove(_ hand: [DominoTile], ends: (Int, Int)?) -> Bool {
        hand.contains { canPlay($0, ends: ends, side: .left) || canPlay($0, ends: ends, side: .right) }
    }

    /// Chain tiles are oriented left to right.
    static func place(_ chain: [DominoTile], ends: (Int, Int)?, tile: DominoTile, side: DominoSide) -> (chain: [DominoTile], ends: (Int, Int))? {
        guard let ends else { return ([tile], (tile.a, tile.b)) }
        guard canPlay(tile, ends: ends, side: side) else { return nil }
        if side == .left {
            let other = tile.a == ends.0 ? tile.b : tile.a
            return ([DominoTile(other, ends.0)] + chain, (other, ends.1))
        }
        let other = tile.a == ends.1 ? tile.b : tile.a
        return (chain + [DominoTile(ends.1, other)], (ends.0, other))
    }

    static func opener(_ hands: [[DominoTile]]) -> Int {
        var best = -1, who = 0
        for (i, h) in hands.enumerated() {
            for t in h {
                let v = t.isDouble ? 100 + t.a : t.pips
                if v > best { best = v; who = i }
            }
        }
        return who
    }
}
