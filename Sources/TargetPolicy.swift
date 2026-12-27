import Foundation

/// Pure rules for deciding which visible target matches and which presses need approval.
enum TargetPolicy {
    enum Gate: Equatable { case go, ask(String), never(String) }

    /// Paying is always left to the person; anything that sends, publishes, deletes or agrees is asked about first.
    static func gate(press name: String) -> Gate {
        let first = name.lowercased().split(separator: ",").first.map(String.init) ?? "", w = first.split(separator: " "), n = w.count > 5 ? w.prefix(2).joined(separator: " ") : first // a chat row that quotes "pay me" is not a pay button
        if n.has("\\b(?:buy|purchase|checkout|check out|place (?:the |your )?order|order now|pay(?: now)?|proceed to pay|confirm (?:payment|order|purchase)|send money|transfer (?:money|funds)|withdraw|donate|add (?:money|card))\\b|₹|भुगतान|खरीद") && !n.has("\\b(?:paypal\\.com|payments? (?:tab|history|settings)|pay(?:roll|load))\\b") { return .never(name) }
        if n.has("\\b(?:send|post|publish|submit|delete|remove|trash|erase|empty|clear all|discard|don.t save|block|report|leave|log ?out|sign ?out|confirm|accept|agree|allow|approve|authori[sz]e|grant|install|uninstall|(?:un)?subscribe|share|tweet|invite|reset|overwrite|replace all|deactivate|unfriend|unfollow|(?:voice|video|audio) ?call|start call|call now)\\b|भेज|हटा|मिटा|डिलीट") && !n.has("^(?:search|find|view|show|open|go to)\\b") { return .ask(name) }
        return .go
    }

    /// Which of these is meant by a name: the place in the list, or the names that fit equally well.
    static func pick(_ want: String, among all: [(name: String, editable: Bool, secret: Bool, search: Bool)], field: Bool, row: Bool, exact: Bool = false) -> (Int?, [String]) {
        func norm(_ s: String) -> String { s.lowercased().swap("[^\\p{L}\\p{N}]+", " ").trimmed }
        func head(_ s: String) -> String { norm(String(s.split(separator: ",").first ?? "")) } // a chat row reads "Name, last message, time"
        let w = norm(want); guard !w.isEmpty else { return (nil, []) }
        let pool = all.indices.filter { !all[$0].secret && (!field || all[$0].editable) && (!row || !all[$0].editable) }
        if field {
            if w.has("^(?:search|find|khoj|dhoo?ndh?)"), let i = pool.first(where: { all[$0].search }) { return (i, []) }
            if w.has("^(?:message|msg|reply|chat|text|compose|sandesh)") { let boxes = pool.filter { !all[$0].search }; if let i = boxes.last(where: { norm(all[$0].name).has("message|type|reply|write|compose|comment|text|sandesh") }) ?? boxes.last { return (i, []) } }
            if w.has("^(?:address|url|link)"), let i = pool.first(where: { norm(all[$0].name).has("address|url|search or type|location") }) { return (i, []) }
        }
        var fits: [(Int, Int)] = []
        for i in pool {
            let n = norm(all[i].name), h = head(all[i].name); guard !n.isEmpty else { continue }
            var score = 0
            if n == w || h == w { score = 100 } else if h.hasPrefix(w + " ") || n.hasPrefix(w + " ") { score = 85 } else if (" " + n + " ").contains(" " + w + " ") { score = 70 }
            else if w.split(separator: " ").allSatisfy({ (" " + n + " ").contains(" \($0) ") }) { score = 55 }
            else if w.count >= 5, !w.contains(" "), n.split(separator: " ").contains(where: { abs($0.count - w.count) <= 1 && Speech.far(String($0), w) <= 1 }) { score = 40 }
            if score >= (exact ? 85 : 1) { fits.append((score, i)) } // `exact`: it is, or begins with, the name; not merely something that mentions it
        }
        guard let top = fits.map(\.0).max() else { return (nil, []) }
        let best = fits.filter { $0.0 == top }.map(\.1); var heads: [String] = []; for i in best where !heads.contains(head(all[i].name)) { heads.append(head(all[i].name)) }
        if top < 100, heads.count > 1 { var names: [String] = []; for i in best { let n = String(all[i].name.split(separator: ",").first ?? "").trimmed; if !names.contains(n) { names.append(n) } }; return (nil, names) }
        return (best.first, [])
    }
}
