import Foundation

extension SearchIntent {
    // No paths, inferred targets, or arbitrary verbs. A number is useful only
    // with the in-memory results of the immediately preceding local search.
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

    private static let requests = [
        #"^(?:show|reveal) (?:me )?(?:the )?\#(item) in finder$"#,
        #"^(?:mujhe |मुझे )?\#(item) \#(finder) \#(show)$"#,
        #"^(?:mujhe |मुझे )?\#(finder) \#(item) \#(show)$"#
    ].map { try! NSRegularExpression(pattern: $0) }

    static func resultRequest(_ raw: String) -> SearchIntent? {
        guard raw.has(#"\b(?:\#(noun)|finder|फ़ाइंडर|फाइंडर)\b"#) else { return nil }
        // A filename may itself contain an ordinal or number. Leave an
        // explicit new folder search to the normal search parser.
        if raw.has(#"\b(?:downloads?|desktop|documents?|finder|डाउनलोड(?:्स)?|डेस्कटॉप|डॉक्यूमेंट्स|फ़?ाइंडर)\b"#),
           raw.has(#"\b(?:search|find|locate|look for|khojo|dhundho|खोजो|ढूंढो)\b"#) { return nil }
        let hasReference = raw.has(#"\b(?:\#(ordinal)) (?:\#(noun)|one)\b"#)
            || raw.has(#"\b(?:\#(noun)) (?:number |नंबर |no )?#?(?:\p{Nd}+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\b"#)
        let finderReference = raw.has(#"\b(?:in finder|\#(finder))\b"#)
            && raw.has(#"\b(?:\#(noun)|one|it|this|that)\b"#)
        guard hasReference || finderReference else { return nil }
        guard !Speech.blocksActions(raw), !Speech.refusalBeforeWake(raw) else { return .blocked }
        guard raw.utf8.count <= 240, !raw.has(#"[\p{C}\p{Zl}\p{Zp}]"#) else { return .resultHelp }
        let line = CommandInput.body(raw).lowercased().swap(#"[.?!।]+$"#, "").swap(#"\s+"#, " ").trimmed
        for pattern in requests {
            guard let match = pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let range = Range(match.range(at: 1), in: line) ?? Range(match.range(at: 2), in: line)
            else { continue }
            let token = String(line[range])
            if token.has(#"^\p{Nd}{1,2}$"#), token.first?.wholeNumberValue != 0 {
                let number = token.compactMap(\.wholeNumberValue).reduce(0) { $0 * 10 + $1 }
                if (1...FileQuery.maximum).contains(number) { return .reveal(number) }
            } else if let index = positions.firstIndex(where: { $0.contains(token) }) {
                return .reveal(index + 1)
            }
        }
        return .resultHelp
    }
}
