import Foundation

/// What the phone itself makes of a phrase the moment it is over: things to do, each with its day and what goes beside it. They stand in
/// the list at once, and what the server makes of the same words a second or two later is put in their place (`Talk`). Plain rules, in
/// the app's four languages, and rather too little than too much: what isn't clearly something to do is left to the server.
struct SaidTasks: Equatable, Sendable {
    /// New things to do, in the order they were said.
    var tasks: [TaskDraft] = []
    /// "No, on Thursday", "tomorrow" after "buy milk": the task said last is for that day (and that time).
    var moves: DayKey?
    var adds = ""
    /// "…about the card limit", "…and bread": the title of the task said last goes on.
    var goesOn = ""
    /// The day named last: it holds for what follows, until another is named.
    var day: DayKey
    /// It stops in the middle of a thought: these words are read again, in front of the next ones.
    var open = ""
    /// Something in it is for the server to say: a task taken back, a rhythm ("every day for a month"), a thing that may be one or not.
    var waits = false
    /// "Forget the dentist": the words of what is taken back ("" for the last one). Only where nobody else will read it (`alone`).
    var takesBack: String?
    /// It has words the app knows (what is to be done, a day, a time): whoever wrote it down was listening in the right language.
    var knows = false

    /// Whether it changes the task said last.
    var bends: Bool { moves != nil || !adds.isEmpty || !goesOn.isEmpty }

    /// `day`: what holds from before. `before`: the title of the task said just before it. `last`: nothing more comes after it.
    /// `trusts`: the words are what was said; otherwise only what the app knows the words of is taken. `alone`: nobody else will read it,
    /// so nothing in it that may be something to do is left out.
    static func read(_ words: String, after open: String = "", today: DayKey, day: DayKey, weekStart: Int = DayKey.weekStart, before: String? = nil,
                     last: Bool = false, trusts: Bool = true, alone: Bool = false) -> SaidTasks {
        var said = SaidTasks(day: day)
        let text = Fillers.without([open, words].filter { !$0.isEmpty }.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " "))
        guard !text.isEmpty else { return said }
        // (Taking something back is a matter of which one is meant.)
        if let back = text.firstMatch(of: takesBack) {
            (said.waits, said.knows) = (!alone, true)
            if alone { said.takesBack = bare(" " + text[back.range.upperBound...] + " ") }
            return said
        }
        let parts = clauses(text)
        var verb: String?
        for (i, part) in parts.enumerated() {
            if i == parts.count - 1, !last, let left = unfinished(part) {
                said.open = left
                // (What stands before the last "and" is clear as it is.)
                guard left.split(separator: " ").count == 1, !isLeadIn(left), !isVerb(plain(left)) else { break }
            }
            var rest = " " + part + " "
            let when = Moment.take(from: &rest, today: today, weekStart: weekStart)
            let timed = when.day != nil || !when.note.isEmpty
            if let named = when.day { said.day = max(named, today) }
            let joined = joins(rest), led = leadIn(rest) != rest
            rest = Fillers.withoutTanya(bare(rest), after: said.tasks.last?.title ?? before, joined: joined)
            let has = isTask(rest)
            said.knows = said.knows || timed || led || has
            // The task said just before this: in the same breath, or in the phrase before.
            let previous = said.tasks.last?.title ?? before
            guard !rest.isEmpty else {
                // Only when: it is about the task said last. ("And in the evening I have to": that is another one, never said.)
                if !led, timed {
                    if var task = said.tasks.last {
                        if let day = when.day { task.date = day }
                        task.notes = notes(task.notes, when.note)
                        said.tasks[said.tasks.count - 1] = task
                    } else if before != nil {
                        (said.moves, said.adds) = (when.day, when.note)
                    }
                }
                continue
            }
            // "…about the card limit", "…and bread": no thing of its own, but more of the one before.
            if let previous, !timed, !led, !has, let more = more(of: previous, rest, joined ? conjunction(of: part) : nil) {
                if var task = said.tasks.last {
                    task.title = (task.title + more).cut(to: TaskItem.titleMax)
                    said.tasks[said.tasks.count - 1] = task
                } else {
                    said.goesOn += more
                }
                continue
            }
            guard has || !tells(rest) else { continue }
            if !has, !timed, !led {
                // A thing by its name alone: after something to do it may belong to that, and in words nobody is sure of it is nothing yet.
                guard alone || isThing(rest) && trusts && previous.map({ !isTask($0) }) ?? true else {
                    said.waits = true
                    continue
                }
            }
            // "Buy milk tomorrow and bread on Friday": what was to be done with the one is to be done with the other.
            var title = rest
            if !has, i > 0, joined, when.day != nil, let verb { title = verb + " " + rest }
            if has { verb = firstVerb(rest) }
            title = title.prefix(1).uppercased() + title.dropFirst()
            // (It is made into all of its days once, and by whoever has the last word on it.)
            if !alone, Rhythm.read(title) != nil { said.waits = true } else {
                said.tasks.append(TaskDraft(title: title.cut(to: TaskItem.titleMax), notes: when.note, date: said.day))
            }
        }
        return said
    }

    /// The task said last as these words leave it.
    func bent(_ task: TaskDraft) -> TaskDraft {
        var task = task
        if let moves { task.date = moves }
        task.notes = Self.notes(task.notes, adds)
        task.title = (task.title + goesOn).cut(to: TaskItem.titleMax)
        return task
    }

    /// (A time said again is the one that counts: "at three, no, at four".)
    private static func notes(_ a: String, _ b: String) -> String {
        guard !a.isEmpty, !b.isEmpty else { return a + b }
        return TaskTime.find(in: a) != nil && TaskTime.find(in: b) != nil ? b : "\(a), \(b.prefix(1).lowercased() + b.dropFirst())"
    }

    /// How the title of the task before goes on with these words: "about the card limit", "and bread", or one more thing to buy.
    private static func more(of previous: String, _ words: String, _ conjunction: String?) -> String? {
        let count = words.split(separator: " ").count
        guard count <= 6, !tells(words) else { return nil }
        if let conjunction { return " \(conjunction) \(words)" }
        if begins(words, with: leans) { return " " + words }
        return count <= 3 && begins(previous, with: gets) ? ", " + words.prefix(1).lowercased() + words.dropFirst() : nil
    }

    // MARK: One thing after another

    /// The separate things in what was said: a sentence, "and then", or "and" with something new to do after it.
    static func clauses(_ text: String) -> [String] {
        var parts: [String] = []
        for sentence in text.split(whereSeparator: { ".!?;\n".contains($0) }).map(String.init) where sentence.contains(where: \.isLetter) {
            // (A point inside a number or a time isn't an end.)
            if let was = parts.last, let end = was.last, end.isNumber, sentence.first?.isNumber == true { parts[parts.count - 1] = "\(was).\(sentence)" } else { parts.append(sentence) }
        }
        return parts.flatMap(split).map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains(where: \.isLetter) }
    }

    private static func split(_ sentence: String) -> [String] {
        let words = sentence.split(separator: " ").map(String.init)
        var parts: [[String]] = [[]]
        for (i, word) in words.enumerated() {
            let bare = plain(word), next = Array(words[(i + 1)...])
            let after = words[..<i].last.map { $0.hasSuffix(",") } ?? false
            let soFar = parts[parts.count - 1]
            let began = soFar.contains { !joiners.contains(plain($0)) }
            // "… and then …", "…, потом …": whatever comes is a thing of its own.
            if began, then.contains(bare), !next.isEmpty {
                parts.append([])
                continue
            }
            // ("I" in the middle of a sentence is a person, never the Polish "and"; and "a" is one only after a comma: "take a walk".)
            let joins = joiners.contains(bare) && word != "I" && (bare != "a" || after)
            if began, joins || after {
                let rest = joins ? next : [word] + next
                // ("i do taty": the Polish "to".)
                if !(bare == "i" && rest.first == "do"), startsAnew(rest, dayBefore: Moment.names(soFar.joined(separator: " "))) {
                    parts.append([word])
                    continue
                }
            }
            parts[parts.count - 1].append(word)
        }
        return parts.map { $0.joined(separator: " ") }
    }

    /// After "and", or a comma: something else to do (it begins with what is to be done, or it has a day of its own).
    private static func startsAnew(_ words: [String], dayBefore: Bool) -> Bool {
        var words = words[...]
        while let first = words.first.map(plain), skips.contains(first) { words = words.dropFirst() }
        let text = " " + words.joined(separator: " ") + " "
        guard let first = words.first.map(plain) else { return false }
        if isVerb(first) { return true }
        // (Its own day, right at its beginning, or one on each side; or "in the evening I have to".)
        var rest = text
        let when = Moment.take(from: &rest, today: DayKey(ordinal: 0), weekStart: 1)
        if leadIn(rest) != rest { return true }
        guard when.day != nil else { return false }
        return dayBefore || when.first || words.prefix(4).map(plain).contains(where: isVerb)
    }

    // MARK: What is to be done

    /// Without the words that only lead up to it ("I need to", «мне нужно»), and what is left hanging at its ends.
    private static func bare(_ text: String) -> String {
        var text = leadIn(text)
        for _ in 0..<4 {
            let was = text
            text = " " + text.trimmingCharacters(in: edges) + " "
            text = leadIn(text)
            text.replace(hanging, with: " ")
            if !isPronoun(text) { text.replace(leading, with: " ") }
            if text == was { break }
        }
        return text.trimmingCharacters(in: edges).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.;:!?–—-…"))

    private static func leadIn(_ text: String) -> String {
        var text = text
        for _ in 0..<4 {
            guard let found = text.firstMatch(of: leads) else { break }
            text.removeSubrange(found.range)
            text = " " + text.trimmingCharacters(in: .whitespaces) + " "
        }
        return text
    }

    private static func isLeadIn(_ text: String) -> Bool { leadIn(" \(text) ").trimmingCharacters(in: .whitespaces).isEmpty }

    static func plain(_ word: some StringProtocol) -> String { word.lowercased().trimmingCharacters(in: CharacterSet.punctuationCharacters) }

    private static func begins(_ text: String, with words: Set<String>) -> Bool { text.split(separator: " ").first.map { words.contains(plain($0)) } ?? false }

    /// It begins with a word that joins it to what was said before. (Not with the English "I".)
    private static func joins(_ text: String) -> Bool { begins(text, with: joiners) && !isPronoun(text) }
    private static func isPronoun(_ text: String) -> Bool {
        let words = text.split(separator: " ")
        return words.first == "I" && words.count > 1 && afterI.contains(plain(words[1]))
    }

    private static func conjunction(of text: String) -> String { text.split(separator: " ").first.map(plain) ?? "" }

    /// It says what is to be done.
    private static func isTask(_ text: String) -> Bool {
        let words = text.split(separator: " ").map(plain)
        guard let first = words.first, !tells(text) else { return false }
        return isVerb(first) || words.dropFirst().prefix(4).contains(where: isInfinitive)
    }

    /// A thing by its name alone, "dentist", «созвон с Мартой»: short, and nothing that tells or asks.
    private static func isThing(_ text: String) -> Bool {
        let words = text.split(separator: " ").map(plain)
        guard let first = words.first, words.count <= 6, first.count > 2 || words.count > 1, first.contains(where: \.isLetter) else { return false }
        return !words.contains(where: statements.contains)
    }

    /// It tells something, or asks.
    private static func tells(_ text: String) -> Bool { begins(text, with: statements) }

    private static func firstVerb(_ text: String) -> String? { text.split(separator: " ").first.flatMap { isVerb(plain($0)) ? String($0) : nil } }

    static func isVerb(_ word: String) -> Bool { verbs.contains(word) || isInfinitive(word) }

    /// What the word is called when it is to be done: «купить», "kupić", «купіць». (English has no sign of it: `verbs`.)
    static func isInfinitive(_ word: String) -> Bool {
        guard word.count > 3, !nouns.contains(word) else { return false }
        for end in ["ться", "тись", "чься", "цца"] where word.hasSuffix(end) { return true }
        if word.hasSuffix("ость") || word.hasSuffix("есть") && word.count < 6 || word.hasSuffix("асць") || word.hasSuffix("осць") || word.hasSuffix("ość") { return false }
        return word.hasSuffix("ть") || word.hasSuffix("ти") || word.hasSuffix("чь") || word.hasSuffix("ць") || word.hasSuffix("чы") || word.hasSuffix("ć") || word == "móc" || word == "pomóc" || word == "isci"
    }

    // MARK: A thought left in the middle

    /// The words that wait for the next ones, when what was said ends in "and", "to" or "I need to", or is "call" and nothing more.
    private static func unfinished(_ text: String) -> String? {
        let words = text.split(separator: " ").map(String.init)
        guard let end = words.last.map(plain), dangling.contains(end) else {
            var rest = " " + text + " "
            _ = Moment.take(from: &rest, today: DayKey(ordinal: 0), weekStart: 1)
            let left = bare(rest)
            return isLeadIn(rest) && !rest.allSatisfy(\.isWhitespace) || !left.contains(" ") && isVerb(plain(left)) ? text : nil
        }
        // ("Buy milk and": the milk is clear.) A preposition, or "I need to", needs all of it again.
        return joiners.contains(end) && words.count > 1 ? words.last : text
    }

    // MARK: Words

    /// They join two things.
    private static let joiners: Set<String> = ["and", "и", "i", "і", "й", "а", "a", "oraz", "ды", "да", "plus", "плюс", "also", "также", "таксама", "też"]
    /// What comes after them is a thing of its own.
    private static let then: Set<String> = ["then", "afterwards", "потом", "затем", "potem", "następnie", "потым", "затым"]
    private static let skips: Set<String> = ["also", "still", "ещё", "еще", "также", "потом", "затем", "then", "jeszcze", "też", "potem", "яшчэ", "таксама", "потым", "и", "and", "i", "і", "а", "a", "не", "please", "пожалуйста", "proszę", "калі", "ласка"]
    /// They lean on what was said before.
    private static let leans: Set<String> = ["about", "for", "with", "from", "to", "near", "of", "by", "про", "о", "об", "насчёт", "насчет", "для", "с", "со", "к", "по", "у", "от", "из", "do", "dla", "z", "ze", "od", "przy", "o", "пра", "дзеля", "да", "ад", "каля", "з"]
    /// What follows them is a list, and may go on: "buy milk", then "bread".
    private static let gets: Set<String> = ["buy", "get", "grab", "order", "bring", "pack", "pick", "купить", "купи", "закупить", "заказать", "закажи", "взять", "возьми", "докупить", "собрать",
                                            "kupić", "kup", "zamówić", "zamów", "wziąć", "weź", "spakować", "купіць", "замовіць", "узяць"]
    /// What comes after the English "I" when it is a person.
    private static let afterI: Set<String> = ["am", "was", "have", "had", "need", "want", "will", "would", "should", "could", "can", "must", "got", "gotta", "think", "don't", "don’t", "did", "didn't",
                                              "didn’t", "do", "just", "also", "really", "feel", "hope", "guess", "know", "like", "love", "forgot", "said", "see", "mean", "still", "never", "always", "wish"]
    /// They tell or ask; nothing is to be done.
    private static let statements: Set<String> = ["i", "i'm", "i’m", "it", "it's", "it’s", "that's", "that’s", "what", "what's", "what’s", "why", "how", "how's", "how’s", "who", "who's", "where", "where's", "when", "is", "are", "was", "were", "he", "she", "they", "we", "there", "am", "i’ve", "i've", "я", "он", "она", "они", "мы", "вы", "ты", "это", "что", "почему", "зачем", "как", "кто", "где", "когда", "был", "была", "было", "были", "есть", "мне", "меня", "ja", "on", "ona", "oni", "my", "to", "co", "dlaczego", "jak", "kto", "gdzie", "kiedy", "jest", "był", "była", "ён", "яна", "яны", "гэта", "што", "чаму", "хто", "дзе", "калі", "быў", "была"]
    private static let dangling: Set<String> = joiners.union(["to", "for", "the", "an", "at", "on", "in", "with", "about", "then", "that", "or", "by", "from", "my", "need", "have", "или", "что", "чтобы", "на", "в", "к", "с", "для", "про", "нужно", "надо", "потом", "ещё", "еще", "от", "по", "że", "żeby", "na", "w", "do", "z", "dla", "o", "muszę", "potem", "jeszcze", "lub", "ці", "каб", "у", "з", "да", "трэба", "потым", "яшчэ"]).subtracting(["да", "plus", "плюс", "też", "also"])
    /// They end as what is to be done does, and are things.
    private static let nouns: Set<String> = ["мать", "дочь", "ночь", "часть", "печать", "кровать", "сеть", "речь", "нефть", "смерть", "скатерть", "кость", "гость", "запчасть", "память", "почти", "дети", "сети", "гости", "части", "кости", "пути", "вести", "власти", "новости", "запчасти", "области", "пять", "шесть", "девять", "десять", "двадцать", "тридцать", "опять", "вспять", "путь", "суть", "треть", "четверть", "зять", "честь", "месть", "шерсть", "плоть", "локоть", "ноготь", "хоть", "чуть", "есть", "две-ть",
        "маць", "дзесяць", "пяць", "шэсць", "дзевяць", "госць", "ноч", "часць", "сець", "памяць", "очи", "ключи", "врачи", "мячи", "ночы", "ключы", "урачы", "вочы",
        "pięć", "sześć", "dziewięć", "dziesięć", "pamięć", "sieć", "część", "nić", "liść", "śmierć", "łokieć", "płeć", "gość", "kość", "chęć", "choć", "byc"]
    /// What people say when they tell themselves to do something.
    private static let verbs: Set<String> = Set("""
        add answer apply arrange ask assemble back bake book borrow bring brush build buy call cancel change charge check choose clean clear close collect compare complete confirm contact cook copy create cut deliver deploy design discuss do download draft draw drink drive drop eat edit email exercise explain export feed figure file fill find finish fix fold follow forward get give go grab hang help hire hold install invite iron join jog keep learn leave listen look mail make measure meditate meet mend message move mow order organize pack paint park pay phone pick plan plant play polish post practice prepare present print publish pull purchase push put read register remind remove renew rent repair replace reply request research reserve reset rest return review rewrite run save schedule search sell send set share ship shop show sign sing sketch skype sleep solve sort speak spend start stop study submit swim take talk teach tell test text thank think throw tidy train transfer translate travel try turn type unpack update upload use vacuum visit wait wake walk wash watch water weigh work wrap write
        позвони купи забери напиши сделай отправь закажи запиши запишись проверь помой помойся приготовь подготовь оплати заплати найди возьми принеси отнеси отдай верни почини убери уберись вынеси полей погуляй сходи съезди поезжай пойди иди встреть встреться поговори обсуди прочитай посмотри выучи повтори собери разбери закончи доделай начни продолжи обнови скачай установи распечатай подпиши поздравь напомни спроси ответь помоги запланируй забронируй отмени перенеси перезвони созвонись
        zadzwoń kup zrób napisz wyślij zamów zapisz sprawdź przygotuj zapłać opłać znajdź weź przynieś zanieś oddaj zwróć napraw posprzątaj wynieś podlej idź pójdź pojedź spotkaj porozmawiaj omów przeczytaj obejrzyj dokończ zacznij umyj odbierz zarezerwuj odwołaj przełóż umów
        патэлефануй купі забяры напішы зрабі адпраў замоў запішы праверь прыгатуй падрыхтуй аплаці заплаці знайдзі вазьмі прынясі аднясі аддай вярні адрамантуй прыбяры палі схадзі паедзь сустрэнь пагавары прачытай паглядзі скончы пачні перанясі забраніруй адмяні
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// "I need to", "don't forget to", «мне нужно», «надо бы», "muszę", «мне трэба».
    nonisolated(unsafe) private static let leads = /(?i)^\s*(?:(?:so|well|ok|okay|and|then|also|ну|так|и|а|ещё|еще|потом|i|a|no|więc|і|яшчэ|потым)[\s,]+)*(?:(?:i|we)\s+(?:also\s+)?(?:need|have|want|got|ought|plan)\s+to|(?:i|we)(?:['’]ve)\s+got\s+to|(?:i|we)\s+(?:should|must|gotta|will|can)(?:\s+also)?|i(?:['’]m| am)\s+(?:going to|gonna)|i(?:['’]d| would)\s+like\s+to|i(?:['’]ll)|i(?:['’]ve got| have)\s+(?:an?|the)|(?:у меня|у нас)(?:\s+(?:есть|будет))?|мне(?=\s+(?:к|ко|на|в|за|до)\s)|(?:mam|mamy)(?=\s)|у мяне(?:\s+(?:ёсць|будзе))?|(?:please\s+)?remind me(?:\s+to)?|remember to|(?:don['’]t|do not) forget(?:\s+to|\s+about)?|need to|have to|gotta|let['’]s|(?:please\s+)?add(?:\s+a)?\s+task(?:\s+to)?|(?:мне|нам)?\s*(?:ещё\s+|еще\s+|также\s+)?(?:нужно|надо|необходимо|следует)(?:\s+(?:будет|бы|ещё|еще|также))*|(?:я\s+)?(?:должен|должна|хочу|хотел бы|хотела бы|планирую|собираюсь|буду|обязательно)|не забыть|не забудь|напомни(?:\s+мне)?|добавь(?:\s+задачу)?|запиши(?:\s+задачу)?:?|поставь\s+задачу|(?:ja\s+)?(?:muszę|musimy|powinienem|powinnam|chcę|chciałbym|chciałabym|zamierzam|planuję)(?:\s+(?:też|jeszcze))?|trzeba(?:\s+(?:będzie|jeszcze))?|należy|nie zapomnij(?:\s+o)?|nie zapomnieć(?:\s+o)?|przypomnij(?:\s+mi)?(?:\s+(?:żeby|o))?|dodaj(?:\s+zadanie)?|(?:мне|нам)?\s*(?:яшчэ\s+)?(?:трэба|патрэбна|неабходна)(?:\s+(?:будзе|яшчэ))?|(?:я\s+)?(?:павінен|павінна|хачу|планую|збіраюся)|не забыцца|не забудзь|нагадай(?:\s+мне)?|дадай(?:\s+задачу)?)(?=[\s,:])[\s,:]*/
    /// Left at the end, or at the beginning, once its day has been taken out.
    nonisolated(unsafe) private static let hanging = /(?i)[\s,]+(?:and|or|to|at|on|in|by|for|the|и|а|или|на|в|во|к|до|i|a|oraz|na|w|we|do|і|ды|ці|у|ў)\s*$/
    nonisolated(unsafe) private static let leading = /(?i)^\s*(?:and|also|then|plus|и|а|также|ещё|еще|потом|затем|i|a|oraz|też|jeszcze|potem|і|ды|таксама|яшчэ|потым|please|пожалуйста|proszę)[\s,]+(?=\S)/
    /// "Forget the dentist", «отмени», «не надо».
    nonisolated(unsafe) private static let takesBack = /(?i)^\s*(?:(?:no|нет|nie|не),?\s+)?(?:forget (?:about |the |that|it)|scratch that|never mind|nevermind|not that one|delete (?:that|it|the)|remove (?:that|it|the)|отмени(?:ть)?\s+(?:это|последн)|забудь|это не надо|не надо|удали|убери (?:это|последн)|zapomnij|usuń|to nie|skasuj|забудзься|гэта не трэба|не трэба|выдалі)(?:\b|\s|$)/
}

// MARK: - Put right

extension SaidTasks {
    /// Which of the tasks this device has made (`own`) each of `said` is, now that somebody knows better: in their order, the ones most
    /// alike together and the rest by their places, so that what stands in the list stays where it is as far as it can. Nil: a new one.
    static func matches(_ own: [TaskDraft], _ said: [TaskDraft]) -> [Int?] {
        // (Any of its own is better than none: a title that was heard all wrong is put right where it stands.)
        let like = own.map { a in said.map { 0.01 + likeness(a.title, $0.title) } }
        var best = Array(repeating: Array(repeating: 0.0, count: said.count + 1), count: own.count + 1)
        for i in own.indices.reversed() {
            for j in said.indices.reversed() { best[i][j] = max(best[i + 1][j], best[i][j + 1], like[i][j] + best[i + 1][j + 1]) }
        }
        var out: [Int?] = [], i = 0
        while out.count < said.count {
            let j = out.count
            if i < own.count, best[i][j] - (like[i][j] + best[i + 1][j + 1]) < 1e-9 {
                out.append(i)
                i += 1
            } else if i < own.count, best[i][j] - best[i + 1][j] < 1e-9 {
                i += 1
            } else {
                out.append(nil)
            }
        }
        return out
    }

    /// How much two titles have in common, 0…1: their words, whatever their endings.
    static func likeness(_ a: String, _ b: String) -> Double {
        let x = stems(a), y = stems(b)
        return x.isEmpty || y.isEmpty ? 0 : 2 * Double(x.intersection(y).count) / Double(x.count + y.count)
    }

    /// The task "forget the dentist" means: the last one with one of these words in it, or the last of all.
    static func meant(by words: String, in tasks: [TaskDraft]) -> Int? {
        let of = stems(words).filter { $0.count > 3 }
        return of.isEmpty ? tasks.indices.last : tasks.lastIndex { !stems($0.title).isDisjoint(with: of) }
    }

    /// The words of a text, without case, dots and endings.
    static func stems(_ text: String) -> Set<String> { Set(words(of: text).map { String($0.prefix(5)) }) }

    /// The words themselves: no case, no punctuation, ё as е (`wordsOf` in src/lib/speak.ts).
    static func words(of text: String) -> [String] {
        text.lowercased().replacing("ё", with: "е").split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

// MARK: - When

extension SaidTasks {
    /// When something is to be done, as it was said: its day, and the time of day beside it.
    struct Moment {
        var day: DayKey?
        /// "At 3 pm", «Утром»: what goes into the note.
        var note = ""
        /// Its day stood right at the beginning.
        var first = false

        static func names(_ text: String) -> Bool {
            var text = " " + text + " "
            return take(from: &text, today: DayKey(ordinal: 0), weekStart: 1).day != nil
        }

        /// Takes the day and the time out of `text`.
        static func take(from text: inout String, today: DayKey, weekStart: Int) -> Moment {
            var when = Moment(), notes: [String] = []
            for _ in 0..<2 {
                guard let (range, day, part) = named(in: text, today: today, weekStart: weekStart) else { break }
                if when.day == nil { when.first = text[..<range.lowerBound].allSatisfy { !$0.isLetter } }
                // (Named twice, the later one counts: "on Friday, no, Thursday".)
                when.day = day
                if let part { notes.append(part) }
                text.replaceSubrange(range, with: " ")
            }
            // ("At three call Martha", "call Martha at three": at the beginning and at the end it is an hour.)
            for pattern in [hourFirst, hourLast] {
                guard let found = text.firstMatch(of: pattern), let n = self.hour(found.output.2) else { continue }
                notes.append("\(found.output.1) \(n):00")
                text.replaceSubrange(found.range, with: " ")
            }
            for pattern in times {
                guard let found = text.firstMatch(of: pattern) else { continue }
                notes.append(String(text[found.range]))
                text.replaceSubrange(found.range, with: " ")
            }
            when.note = Self.note(notes)
            return when
        }

        /// "At 3 pm", «В 3:00»: as it was said, and as a clock has it (the recogniser writes three o'clock as 03:00).
        private static func note(_ parts: [String]) -> String {
            let all = parts.map { $0.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ",.;"))).replacing(/\b0(\d:\d\d)/) { $0.output.1 } }.filter { !$0.isEmpty }
            guard let first = all.first else { return "" }
            return ([first.prefix(1).uppercased() + first.dropFirst()] + all.dropFirst().map { $0.prefix(1).lowercased() + $0.dropFirst() }).joined(separator: ", ")
        }

        private static func named(in text: String, today: DayKey, weekStart: Int) -> (Range<String.Index>, DayKey, String?)? {
            var best: (range: Range<String.Index>, day: DayKey, part: String?)?
            func take(_ range: Range<String.Index>, _ day: DayKey, _ part: String? = nil) {
                if best.map({ range.lowerBound < $0.range.lowerBound || (range.lowerBound == $0.range.lowerBound && range.upperBound > $0.range.upperBound) }) ?? true { best = (range, day, part) }
            }
            let monday = today.adding(days: -((today.dayOfWeek - weekStart + 7) % 7))
            if let m = text.firstMatch(of: near) {
                let word = m.output.1.lowercased()
                take(m.range, today.adding(days: ahead[word] ?? 0), m.output.2.flatMap(inThe))
            }
            if let m = text.firstMatch(of: weekday), let n = days.firstIndex(where: { names in names.contains(where: m.output.3.lowercased().hasPrefix) }) {
                let next = m.output.2 != nil
                let day = next ? monday.adding(days: 7 + (n - weekStart + 7) % 7) : today.adding(days: (n - today.dayOfWeek + 7) % 7)
                take(m.range, day, m.output.4.flatMap(inThe))
            }
            if let m = text.firstMatch(of: weekend) { take(m.range, [0, 6].contains(today.dayOfWeek) ? today : today.adding(days: 6 - today.dayOfWeek)) }
            if let m = text.firstMatch(of: nextWeek) { take(m.range, monday.adding(days: 7)) }
            if let m = text.firstMatch(of: later), let n = m.output.1.map({ number(String($0)) }) ?? 1 {
                take(m.range, today.adding(days: m.output.2.lowercased().firstMatch(of: weeks) != nil ? n * 7 : n))
            }
            if let m = text.firstMatch(of: dated) {
                let (n, name) = (m.output.1 ?? m.output.4, m.output.2 ?? m.output.3)
                if let n = n.flatMap({ Int($0) }), let name, let month = months.firstIndex(where: { $0.contains(where: name.lowercased().hasPrefix) }), let day = coming(n, month + 1, today) { take(m.range, day) }
            }
            if let m = text.firstMatch(of: onThe), let n = (m.output.1 ?? m.output.2).flatMap({ Int($0) }), let day = coming(n, nil, today) { take(m.range, day) }
            return best.map { ($0.range, $0.day, $0.part) }
        }

        /// The next such date.
        private static func coming(_ n: Int, _ month: Int?, _ today: DayKey) -> DayKey? {
            guard (1...31).contains(n) else { return nil }
            var (y, m) = (today.year, month ?? today.month)
            for _ in 0..<14 {
                if let day = DayKey(String(format: "%04d-%02d-%02d", y, m, n)), day >= today { return day }
                if month != nil { y += 1 } else { (y, m) = m == 12 ? (y + 1, 1) : (y, m + 1) }
            }
            return nil
        }

        private static func hour(_ word: Substring) -> Int? {
            if let n = Int(word) { return (1...23).contains(n) ? n : nil }
            return hours.firstIndex { $0.contains(word.lowercased()) }.map { $0 + 1 }
        }

        private static func number(_ word: String) -> Int? { Int(word) ?? counts[word.lowercased()] }

        /// "tomorrow morning": in the morning.
        private static func inThe(_ part: Substring) -> String? {
            let word = part.trimmingCharacters(in: .whitespaces).lowercased()
            return ["morning", "afternoon", "evening"].contains(word) ? "in the \(word)" : word == "night" ? "at night" : word
        }

        // MARK: Words

        /// Sunday first.
        private static let days: [[String]] = [["sunday", "воскресен", "niedziel", "нядзел"], ["monday", "понедельник", "poniedzia", "панядзел"], ["tuesday", "вторник", "wtor", "аўтор"],
                                               ["wednesday", "сред", "środ", "серад"], ["thursday", "четверг", "czwart", "чацв"], ["friday", "пятниц", "piąt", "пятніц"], ["saturday", "суббот", "sobot", "субот"]]
        private static let ahead = ["today": 0, "tonight": 0, "tomorrow": 1, "day after tomorrow": 2, "сегодня": 0, "завтра": 1, "послезавтра": 2, "dziś": 0, "dzisiaj": 0, "jutro": 1, "pojutrze": 2,
                                    "сёння": 0, "заўтра": 1, "паслязаўтра": 2, "завтрашнему дню": 1, "завтрашний день": 1]
        private static let counts = ["a": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "ten": 10, "один": 1, "одну": 1, "два": 2, "две": 2, "три": 3, "четыре": 4, "пять": 5, "шесть": 6, "семь": 7, "десять": 10,
                                     "jeden": 1, "dwa": 2, "trzy": 3, "cztery": 4, "pięć": 5, "sześć": 6, "siedem": 7, "dziesięć": 10, "адзін": 1, "дзве": 2, "тры": 3, "чатыры": 4, "пяць": 5, "шэсць": 6, "сем": 7, "дзесяць": 10]
        private static let months = [["jan", "январ", "stycz", "студз"], ["feb", "феврал", "lut", "лют"], ["mar", "март", "сакав"], ["apr", "апрел", "kwie", "красав"], ["may", "мая", "май", "maj"], ["jun", "июн", "czerw", "чэрв"],
                                     ["jul", "июл", "lip", "ліп"], ["aug", "август", "sierp", "жнів"], ["sep", "сентябр", "wrze", "верас"], ["oct", "октябр", "paźdz", "кастрыч"], ["nov", "ноябр", "listop", "ліст"], ["dec", "декабр", "grud", "снеж"]]

        nonisolated(unsafe) private static let near = /(?i)\b(?:(?:for|by|until|till|на|к|до|na|do|да)\s+)?(?:the\s+)?(day after tomorrow|today|tonight|tomorrow|сегодня|завтрашнему дню|завтрашний день|послезавтра|завтра|dziś|dzisiaj|jutro|pojutrze|сёння|паслязаўтра|заўтра)(?:['’]s)?(\s+(?:morning|afternoon|evening|night))?(?=$|[\s,])/
        nonisolated(unsafe) private static let weekday = /(?i)\b(?:(on|by|this|until|till|for|before|в|во|на|к|ко|до|w|we|na|do|у|ў|да)\s+)?(?:(?:the|this|эту|этот|это|tę|ten|гэтую|гэты)\s+)?(next\s+|следующ\w+\s+|следующ\p{L}+\s+|przyszł\p{L}+\s+|наступн\p{L}+\s+)?(sunday|monday|tuesday|wednesday|thursday|friday|saturday|воскресень[еюя]|понедельник[ау]?|вторник[ау]?|сред[ауые]|четверг[ау]?|пятниц[ауые]|суббот[ауые]|niedziel[aęi]|poniedział(?:ek|ku)|wtor(?:ek|ku)|środ[aęy]|czwart(?:ek|ku)|piąt(?:ek|ku)|sobot[aęy]|нядзел[яюі]|панядзел(?:ак|ку|ка)|аўтор(?:ак|ку|ка)|серад[ауы]|чацв(?:ер|ярга|яргу)|пятніц[ауы]|субот[ауы])(\s+(?:morning|afternoon|evening|night))?(?=$|[\s,])/
        nonisolated(unsafe) private static let weekend = /(?i)\b(?:(?:at|on|over|for|this|next|the|на|в|w|na|у|ў)\s+){0,2}(?:the\s+)?(?:weekend|выходны[ехм]|weekend(?:ie)?|выхадны[ях])(?=$|[\s,])/
        nonisolated(unsafe) private static let nextWeek = /(?i)\b(?:next week|на следующей неделе|на той неделе|w przyszłym tygodniu|na przyszły tydzień|на наступным тыдні)(?=$|[\s,])/
        nonisolated(unsafe) private static let later = /(?i)\b(?:in|через|za|праз)\s+(?:(\d{1,2}|a|one|two|three|four|five|six|seven|ten|один|одну|два|две|три|четыре|пять|шесть|семь|десять|jeden|dwa|trzy|cztery|pięć|sześć|siedem|dziesięć|адзін|дзве|тры|чатыры|пяць|шэсць|сем|дзесяць)\s+)?(days?|weeks?|день|дня|дней|недел[юиь]|dni|dzień|tydzień|tygodnie|tygodni|дзень|дні|дзён|тыдзень|тыдні|тыдняў)(?=$|[\s,])/
        nonisolated(unsafe) private static let weeks = /^(?:week|недел|tyd|tyg|тыд)/
        nonisolated(unsafe) private static let dated = /(?i)\b(?:(?:on|by|the|na|do|на|к|до|да)\s+){0,2}(?:(\d{1,2})(?:st|nd|rd|th|-?го|-?е|-?га)?\s+(?:of\s+)?(january|february|march|april|may|june|july|august|september|october|november|december|января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря|stycznia|lutego|marca|kwietnia|maja|czerwca|lipca|sierpnia|września|października|listopada|grudnia|студзеня|лютага|сакавіка|красавіка|чэрвеня|ліпеня|жніўня|верасня|кастрычніка|лістапада|снежня)|(january|february|march|april|may|june|july|august|september|october|november|december)\s+(\d{1,2})(?:st|nd|rd|th)?)(?=$|[\s,])/
        nonisolated(unsafe) private static let onThe = /(?i)\b(?:(?:on|by)\s+the\s+(\d{1,2})(?:st|nd|rd|th)|(?:(?:на|к|до|да)\s+)?(\d{1,2})-?(?:го|га|ого|числа|чысла))(?:\s+(?:числа|чысла))?(?=$|[\s,])/

        nonisolated(unsafe) private static let hourFirst = /(?i)^\s*(at|by|в|к|о|o|а|у)\s+(\d{1,2}|\p{L}+)(?=[\s,]+\p{L}{3})(?!\s+(?:am|pm|o['’]?clock|час|утра|дня|вечера|ночи|гадзін|раніцы|вечара|ночы|rano|wieczorem|po południu))/
        nonisolated(unsafe) private static let hourLast = /(?i)\b(at|by|before|after|until|в|к|до|после|o|do|po|а|у|да|пасля)\s+(\d{1,2}|\p{L}+)[\s,]*$/
        private static let hours: [Set<String>] = [["one", "час", "pierwszej", "першай"], ["two", "два", "drugiej", "дзве", "другой"], ["three", "три", "trzeciej", "тры", "трэцяй"], ["four", "четыре", "czwartej", "чатыры"], ["five", "пять", "piątej", "пяць"],
                                                   ["six", "шесть", "szóstej", "шэсць"], ["seven", "семь", "siódmej", "сем"], ["eight", "восемь", "ósmej", "восем"], ["nine", "девять", "dziewiątej", "дзевяць"], ["ten", "десять", "dziesiątej", "дзесяць"],
                                                   ["eleven", "одиннадцать", "jedenastej", "адзінаццаць"], ["twelve", "двенадцать", "dwunastej", "дванаццаць"]]
        /// A time of day, or a part of it.
        nonisolated(unsafe) private static let times: [Regex<AnyRegexOutput>] = [
            Regex(/(?i)\b(?:at|by|before|after|around|until|from)\s+(?:\d{1,2}(?::\d{2})?\s*(?:am|pm|a\.m\.|p\.m\.|o['’]?clock)|\d{1,2}:\d{2}|noon|midnight|(?:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)(?=\s*(?:$|,|o['’]?clock|in the)))(?:\s+o['’]?clock)?(?:\s+in the (?:morning|afternoon|evening))?(?=$|[\s,])/),
            Regex(/(?i)\b(?:в|к|до|после|около|с|а|у|да|пасля|каля|з)\s+(?:\d{1,2}[:.]\d{2}(?:\s+(?:утра|дня|вечера|ночи|раніцы|вечара|ночы))?|(?:\d{1,2}|час|два|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать|дзве|тры|чатыры|пяць|шэсць|сем|восем|дзевяць|дзесяць|адзінаццаць|дванаццаць)\s+(?:(?:часа|часов|час|гадзін\p{L}*)(?:\s+(?:утра|дня|вечера|ночи|раніцы|вечара|ночы))?|(?:утра|дня|вечера|ночи|раніцы|вечара|ночы)))(?=$|[\s,])/),
            Regex(/(?i)\b(?:o|przed|po|do|od|około)\s+(?:godz(?:inie|\.)?\s*)?(?:\d{1,2}[:.]\d{2}(?:\s+(?:rano|wieczorem|po południu))?|\d{1,2}\s+(?:rano|wieczorem|po południu)|(?:pierwszej|drugiej|trzeciej|czwartej|piątej|szóstej|siódmej|ósmej|dziewiątej|dziesiątej|jedenastej|dwunastej)(?:\s+(?:rano|wieczorem|po południu))?)(?=$|[\s,])/),
            Regex(/(?i)\b(?:(?:early |late )?in the (?:morning|afternoon|evening)|this (?:morning|afternoon|evening)|at night|(?:before|after) (?:lunch|dinner|breakfast|work|school)|(?:рано )?утром|(?:днём|днем)(?!\s+рожд)|вечером|ночью|с утра(?: пораньше)?|(?:после|до|перед) (?:обеда|обедом|работы|работой|завтрака|завтраком|ужина|ужином)|в обед|в полдень|rano|wieczorem|po południu|przed południem|w nocy|w południe|(?:po|przed) (?:pracy|pracą|obiedzie|obiadem)|раніцай|ранкам|удзень|увечары|вечарам|уночы|апоўдні|(?:пасля|да|перад) (?:абеду|абедам|працы|працай))(?=$|[\s,])/),
        ]
    }
}

/// Words people end or fill a list with, and that are nothing to do: "and so on", «и так далее».
enum Fillers {
    /// How each language says it, for the recognisers to expect: heard badly, they turn into names.
    static let phrases = ["ru": ["и так далее", "и тому подобное", "и всё такое"], "en": ["and so on", "and so forth", "et cetera"],
                          "pl": ["i tak dalej", "i tym podobne"], "be": ["і гэтак далей", "і таму падобнае"]]

    static func without(_ text: String) -> String {
        var text = " " + text + " "
        text.replace(end, with: " ")
        for _ in 0..<3 {
            let was = text
            text.replace(start, with: " ")
            text.replace(end, with: " ")
            if text == was { break }
        }
        text.replace(inside, with: " ")
        return text.split(separator: " ").joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;"))
    }

    /// «Купить молоко, хлеб и Таня»: said quickly, "and so on" turns into a name. At the end of a list of things it is none.
    static func withoutTanya(_ text: String, after previous: String?, joined: Bool) -> String {
        let words = text.split(separator: " ").map(String.init), plain = words.map(SaidTasks.plain)
        guard let last = plain.last, ["таня", "даня", "далия", "даля"].contains(last) else { return text }
        // (All there is of the phrase, "and Tanya": it ends the list before it.)
        let alone = words.count == 1 && joined && previous != nil
        guard alone || words.count > 2 && plain[words.count - 2] == "и" else { return text }
        let of = (alone ? previous! : text).lowercased()
        return withPeople.contains(where: of.contains) ? text : words.dropLast(2).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
    }

    /// What is done with people: there a name is a name.
    private static let withPeople = ["звон", "набра", "напис", "напиш", "встре", "поздрав", "приглас", "спрос", "сказ", "скаж", "ответ", "помо", "забра", "забер", "отвез", "навест", "познаком",
                                     "догов", "говор", "обща", "увид", "позва", "отправ", "перед", "подар", "подар", "созвон", "ужин", "обед", "гост"]

    /// What `text` ends with where the other hearing of the same words ends with "and so on": «…хлеб и Таня» beside «…хлеб и так далее».
    /// Nil: nothing of the kind.
    static func misheard(in text: String, beside other: String) -> String? {
        let said = SaidTasks.words(of: other), kept = SaidTasks.words(of: without(other)), heard = SaidTasks.words(of: text)
        // (it ends with one there, and with none here)
        guard kept.count > 1, said.count > kept.count, said.starts(with: kept), SaidTasks.words(of: without(text)) == heard else { return nil }
        guard let end = heard.lastIndex(of: kept[kept.count - 1]) else { return nil }
        let tail = heard[(end + 1)...]
        return (1...3).contains(tail.count) ? tail.joined(separator: " ") : nil
    }

    /// A title without the fillers at its end, those that were misheard too (`tail`); "" when it is nothing else.
    static func title(_ title: String, without tail: String?) -> String {
        var title = title
        if let tail {
            let words = title.split(separator: " ").map(String.init), n = tail.split(separator: " ").count
            if words.count >= n, SaidTasks.words(of: words.suffix(n).joined(separator: " ")).joined(separator: " ") == tail { title = words.dropLast(n).joined(separator: " ") }
        }
        guard (" " + title + " ").firstMatch(of: end) != nil else { return title.trimmingCharacters(in: CharacterSet(charactersIn: " ,;")) }
        return (" " + title + " ").replacing(end, with: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;"))
    }

    /// "… and so on": anywhere, with what joins it.
    nonisolated(unsafe) private static let end = /(?i)[\s,]+(?:(?:and|и|i|і|а)\s+)?(?:so on(?: and so forth)?|so forth|et ?cetera|etc\.?|stuff like that|things like that|all that stuff|так (?:дал|дол)\p{L}*(?:\s+и\s+так\s+дал\p{L}*)?|тому подобное|т\.?\s?д\.?|т\.?\s?п\.?|вс[её] так(?:ое|ие)(?: прочее)?|прочее|tak dalej|tym podobne|itd\.?|itp\.?|(?:гэтак|так) далей|таму падобнае|г\.?\s?д\.?)(?=$|[\s,.!?;])/
    nonisolated(unsafe) private static let start = /(?i)^\s*(?:(?:and|и|i|і)\s+)?(?:да(?=,)|yes(?=[\s,])|tak(?=,)|на этом вс[её]|пока вс[её]|no[\s,]+wait|wait(?=,)|no(?=,|\s)|nope|actually|sorry|i mean|oh|нет|ой|точнее|вернее|то есть|извини|стоп|nie(?=,)|czekaj|właściwie|znaczy|дакладней|so|well|ok|okay|alright|all right|right|um+|uh+|er+|hmm+|yeah|let me see|let['’]s see|let me think|what else|anything else|that['’]s (?:it|all)|ну|так(?!\s+(?:как|что))|значит|короче(?: говоря)?|в общем|вообще|ладно|окей|ок|э+м*|м+|вот|слушай|смотри|типа|как бы|что ещ[её]|вс[её]|это вс[её]|więc|dobra|dobrze|okej|y+|e+|to wszystko|co jeszcze|значыць|карацей|добра|гэта ўс[ёе]|што яшчэ)(?=$|[\s,.!?;])[\s,.!?;]*/
    /// How the person's latest tasks end for the server's speech model, which reads them before it listens (`SpokenLanguage.context`): it
    /// writes these words where it hears them, rather than a name out of those tasks. By the language they most likely speak.
    static func hint(_ language: String) -> String { phrases[SpokenLanguage.base(language)]?.first ?? "" }

    nonisolated(unsafe) private static let inside = /(?i)[\s,]+(?:um+|uh+|er+|hmm+|you know|э+м*|ну вот|как бы|короче|типа|yyy+|eee+)(?=[\s,])/
}
