import Foundation

// Used only for an existing local file review. A correction cannot approve
// anything, request another operation, or introduce a new path.
enum ResultCorrection: Equatable {
    case choose(Int), cancel, unrelated

    private static let refusal = #"^(?:no|nope|nahi|nahin|nhi|नहीं|नही)(?:[,，]?\s+|[,，]|$)"#
    private static let forms = [
        #"^(?:(?:switch to|change to|choose|use) )?(?:the )?(?:result|file|match|नतीजा|फ़ाइल|फाइल|रिज़ल्ट|रिजल्ट) (?:number |नंबर |no )?#?([\p{L}\p{M}\p{N}]+)(?: instead)?$"#,
        #"^(?:use |choose |switch to |change to )?(?:the )?([\p{L}\p{M}\p{N}]+) (?:one|result|file|match|wali|waali|wala|waala|वाली|वाला|फ़ाइल|फाइल|नतीजा)(?: instead)?$"#
    ].map { try! NSRegularExpression(pattern: $0) }

    static func parse(_ text: String) -> Self {
        let line = text.trimmed.lowercased()
            .swap(#"^(?:(?:hey|hi|suno|सुनो) )?\#(Speech.wakeName)[,，]?\s+"#, "")
        let negative = line.has(refusal)
        let fallback: Self = negative ? .cancel : .unrelated
        guard text.utf8.count <= 192, !text.has(#"[\p{C}\p{Zl}\p{Zp}]"#) else { return fallback }
        let body = line.swap(refusal, "").swap(#"[.!।]$"#, "").swap(#"\p{Zs}+"#, " ")
        for form in forms {
            guard let match = form.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
                  let range = Range(match.range(at: 1), in: body) else { continue }
            guard let number = SearchIntent.resultNumber(String(body[range])) else { return fallback }
            return .choose(number)
        }
        return fallback
    }
}

extension LocalSearch {
    // A replacement inherits the original list, operation and deadlines.
    // Only its selected row and review ID can change.
    struct Review: Sendable {
        let action: ResultAction
        let number: Int
        let file: FinderTarget
        let deadline: TimeInterval
        let selection: Selection
        let changed: Bool

        init?(_ action: ResultAction, number: Int?, selection: Selection, now: TimeInterval) {
            guard let resolved = selection.resolve(action, number: number, now: now) else { return nil }
            self.action = action
            self.selection = selection
            self.number = resolved.0
            file = resolved.1
            deadline = min(selection.expiresAt, now + 90)
            changed = false
        }

        var choices: [Int] {
            selection.buttons.indices.compactMap { selection.buttons[$0].isEmpty ? nil : $0 + 1 }
        }

        func active(at now: TimeInterval) -> Bool {
            now < deadline && selection.target(number, now: now) != nil
        }

        init?(replacing original: Self, with number: Int, now: TimeInterval) {
            guard number != original.number, original.active(at: now),
                  original.choices.contains(number),
                  let file = original.selection.target(number, now: now) else { return nil }
            action = original.action
            selection = original.selection
            deadline = original.deadline
            self.number = number
            self.file = file
            changed = true
        }
    }
}
