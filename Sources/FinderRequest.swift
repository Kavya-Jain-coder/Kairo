import Foundation

extension SearchIntent {
    // No user-supplied filesystem paths. A pronoun can only refer to one
    // unambiguous result, resolved separately against a live local search.
    private static let positions = [
        ["first", "one", "pehli", "pehla", "pahli", "पहली", "पहला", "एक", "ek"],
        ["second", "two", "dusri", "doosri", "dusra", "doosra", "दूसरी", "दूसरा", "दो", "do"],
        ["third", "three", "teesri", "tisri", "teesra", "तीसरी", "तीसरा", "तीन", "teen"],
        ["fourth", "four", "chauthi", "चौथी", "चार", "chaar"],
        ["fifth", "five", "paanchvi", "पाँचवीं", "पाँच", "पांच", "paanch"],
        ["sixth", "six", "छह", "chhe"], ["seventh", "seven", "सात", "saat"],
        ["eighth", "eight", "आठ", "aath"], ["ninth", "nine", "नौ", "nau"],
        ["tenth", "ten", "दस", "das"], ["eleventh", "eleven", "ग्यारह", "gyarah"],
        ["twelfth", "twelve", "बारह", "barah"]
    ]
    private static let ordinal = #"first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|eleventh|twelfth|pehl[ia]|pahli|d(?:oo|u)sr[ia]|teesr[ia]|tisri|chauthi|paanchvi|पहली|पहला|दूसरी|दूसरा|तीसरी|तीसरा|चौथी|पाँचवीं"#
    private static let noun = #"result|file|match|फ़ाइल|फाइल|नतीजा|रिजल्ट|रिज़ल्ट"#
    private static let item = #"(?:(?:\#(noun)) (?:number |नंबर |no )?#?([\p{L}\p{M}\p{N}]+)|(\#(ordinal)|\p{Nd}{1,2}) (?:\#(noun)|one))"#
    private static let finder = #"(?:finder|फ़ाइंडर|फाइंडर) (?:mein|me|mei|में)"#
    private static let show = #"(?:dikhao|dikha do|दिखाओ|दिखा दो|दिखाइए)"#

    private static let path = #"(?:full |absolute )?(?:file )?path"#
    private static let copy = #"(?:path|पाथ|पथ) (?:copy|कॉपी) (?:karo|kar do|करो|कर दो|कीजिए)"#
    private static let implicitCopy = [
        #"^copy (?:its|that file['’]s|this file['’]s) \#(path)$"#,
        #"^copy (?:the )?\#(path) (?:of|for) (?:it|that file|this file)$"#,
        #"^(?:uska|iska|उसका|इसका) (?:full |पूरा )?\#(copy)$"#
    ]
    private static let copyRequests = [
        #"^copy (?:the )?\#(path) (?:of|for) (?:the )?\#(item)$"#,
        #"^copy (?:the )?\#(item)(?:['’]s)? \#(path)$"#,
        #"^\#(item) (?:ka|का) (?:full |पूरा )?\#(copy)$"#
    ].map { try! NSRegularExpression(pattern: $0) }

    private static let requests = [
        #"^(?:show|reveal) (?:me )?(?:the )?\#(item) in finder$"#,
        #"^(?:mujhe |मुझे )?\#(item) \#(finder) \#(show)$"#,
        #"^(?:mujhe |मुझे )?\#(finder) \#(item) \#(show)$"#
    ].map { try! NSRegularExpression(pattern: $0) }

    static func resultRequest(_ raw: String) -> SearchIntent? {
        let copying = raw.has(#"\b(?:copy|कॉपी)\b"#) && raw.has(#"\b(?:paths?|पाथ|पथ)\b"#)
        guard copying || raw.has(#"\b(?:\#(noun)|finder|फ़ाइंडर|फाइंडर)\b"#) else { return nil }
        // A filename may itself contain an ordinal or number. Leave an
        // explicit new folder search to the normal search parser.
        if raw.has(#"\b(?:downloads?|desktop|documents?|finder|डाउनलोड(?:्स)?|डेस्कटॉप|डॉक्यूमेंट्स|फ़?ाइंडर)\b"#),
           raw.has(#"\b(?:search|find|locate|look for|khojo|dhundho|खोजो|ढूंढो)\b"#) { return nil }
        let hasReference = raw.has(#"\b(?:\#(ordinal)) (?:\#(noun)|one)\b"#)
            || raw.has(#"\b(?:\#(noun)) (?:number |नंबर |no )?#?(?:\p{Nd}+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\b"#)
        let finderReference = raw.has(#"\b(?:in finder|\#(finder))\b"#)
            && raw.has(#"\b(?:\#(noun)|one|it|this|that)\b"#)
        guard copying || hasReference || finderReference else { return nil }
        // "PDF file" names a type, not a previous row. Re-enter the normal
        // search path, including all of its refusal, scope and review checks.
        if !copying, !hasReference, finderReference,
           case .files(.finder, let filter) = fileRequest(Speech.bare(raw).swap(#"\s+"#, " ")),
           filter.type != nil { return nil }
        // Keep ordinary how-to questions in chat. A path, possessive or
        // numbered reference still goes through local handling.
        if copying, !hasReference, !finderReference,
           !raw.has(#"[/~\\]|\b(?:its|this|result|and|or|aur|uska|iska|downloads|documents|desktop)\b"#),
           CommandInput.generalQuestion(CommandInput.body(raw).swap(#"^search google for "#, "", [.caseInsensitive])) {
            return nil
        }
        guard !Speech.blocksActions(raw), !Speech.refusalBeforeWake(raw) else { return .blocked }
        guard raw.utf8.count <= 240, !raw.has(#"[\p{C}\p{Zl}\p{Zp}]"#) else { return .resultHelp }
        let line = CommandInput.body(raw).lowercased().swap(#"[.?!।]+$"#, "").swap(#"\s+"#, " ").trimmed
        if copying, implicitCopy.contains(where: { line.has($0) }) { return .copyPath(nil) }
        for pattern in copying ? copyRequests : requests {
            guard let match = pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let range = Range(match.range(at: 1), in: line) ?? Range(match.range(at: 2), in: line)
            else { continue }
            guard let number = resultNumber(String(line[range])) else { return .resultHelp }
            return copying ? .copyPath(number) : .reveal(number)
        }
        return .resultHelp
    }

    static func resultNumber(_ token: String) -> Int? {
        if token.has(#"^\p{Nd}{1,2}$"#), token.first?.wholeNumberValue != 0 {
            let value = token.compactMap(\.wholeNumberValue).reduce(0) { $0 * 10 + $1 }
            return (1...FileQuery.maximum).contains(value) ? value : nil
        }
        guard let index = positions.firstIndex(where: { $0.contains(token) }),
              index < FileQuery.maximum else { return nil }
        return index + 1
    }
}
