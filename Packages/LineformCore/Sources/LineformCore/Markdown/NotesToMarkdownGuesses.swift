import Foundation

/// Convert to Markdown's reading of code lines: whether a line is code, and which language a block
/// is. Conservative on purpose: a line of prose must never be fenced, so only shapes prose does not
/// take count as `strong` (owner, 2026-11-28: "smart enough to recognize it, to a certain degree").
enum CodeGuess {
    enum Strength { case none, weak, strong }

    static func strength(of raw: String) -> Strength {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return .none }
        let range = NSRange(location: 0, length: (line as NSString).length)
        if strongPatterns.contains(where: { $0.firstMatch(in: line, range: range) != nil }) { return .strong }
        if weakPatterns.contains(where: { $0.firstMatch(in: line, range: range) != nil }) { return .weak }
        return .none
    }

    private static let strongPatterns: [NSRegularExpression] = [
        #"^\$ \S"#,                                                            // shell prompt
        #"^(git|npm|npx|yarn|pnpm|pip3?|docker|kubectl|cargo|sudo|apt|apt-get|xcodebuild|xcrun|chmod|mkdir) [\w./~:=@-]"#,
        #"^brew (install|update|upgrade|uninstall|tap|services|list|info) "#,
        #"^(swift|python3?|node|ruby|cd|ls|rm|cp|mv|ssh|export|cat|grep|touch|open|curl|wget) (-{1,2}\w|[\w~]*[/~=_][\w./~=_:-]*|\w+\.\w+)"#,
        #"^#!/"#,                                                              // shebang
        #"^#include\s*[<"]"#,
        #"^(def|async def) \w+\(.*\):?$"#,
        #"^((public|private|internal|static|override|@\w+|mutating) )*func \w+"#,
        #"^(export )?(async )?function\*? ?\w*\s*\("#,
        #"^(export )?(default )?class [A-Z]\w*"#,
        #"^(struct|enum|protocol|interface|extension) [A-Z]\w*"#,
        #"^(import [\w.]+( as \w+)?;?|import \{.*\} from .+|import [\w*]+( as \w+)? from .+|from [\w.]+ import .+|#import .+|using [\w.]+;|package [\w.]+;?)$"#,
        #"^(const|let|var|val) \w+(: ?[\w<>\[\]?]+)? ?=[^=]"#,
        #"^(console\.log|print|println|printf|puts|echo|System\.out\.\w+|fmt\.\w+)\(.*\)?;?$"#,
        #"^[\w.]+\(.*\);$"#,                                                   // call;
        #"^(SELECT|INSERT INTO|UPDATE|DELETE FROM|CREATE TABLE|ALTER TABLE|DROP TABLE) "#,
        #"^</?[a-z][\w-]*(\s[^>]*)?/?>"#,                                      // HTML tag
        #"^(if|for|while|switch|guard|else if) .*\{$"#,
        #"^\} ?(else|catch)\b.*\{?$"#,
        #"=>\s*\{?$"#,
        #"^[\w.\[\]]+ ?(\+|-|\*)?= ?.+;$"#,                                    // x = y;
    ].map { try! NSRegularExpression(pattern: $0) }

    /// Lines that carry on a block a strong line started.
    private static let weakPatterns: [NSRegularExpression] = [
        #"^[\}\]\)]+[;,)]*$"#,                                                 // closers
        #"[{;(\[,]$"#,
        #"^(return|break|continue|pass|end|fi|done|esac)\b"#,
        #"^[\w.\[\]]+ ?(\+|-|\*|/)?= ?[^ ].*$"#,                               // assignment
        #"^(\.|->|\|\||&&)\w"#,
        #"^(#|//|/\*|\*|--) "#,                                                // comment
        #"^(elif|else|except|finally|case|default)\b.*:$"#,
        #"\w\(.*\)$"#,
    ].map { try! NSRegularExpression(pattern: $0) }

    /// A language named in a heading (` python `, ` swift `…), as the fence's info string.
    static func languageNamed(in padded: String) -> String? {
        let names: [(String, String)] = [
            ("swift", "swift"), ("python", "python"), ("javascript", "javascript"), ("js", "javascript"),
            ("typescript", "typescript"), ("ts", "typescript"), ("bash", "bash"), ("zsh", "bash"), ("sh", "bash"),
            ("html", "html"), ("css", "css"), ("json", "json"), ("yaml", "yaml"), ("sql", "sql"),
            ("ruby", "ruby"), ("rust", "rust"), ("golang", "go"), ("kotlin", "kotlin"), ("java", "java"),
            ("c++", "cpp"), ("cpp", "cpp"), ("c#", "csharp"), ("php", "php"),
        ]
        // "Python notes" is about code only when the lines are code; the section decides that.
        return names.first { padded.contains(" \($0.0) ") }?.1
    }

    /// The fence language for a block, guessed from its lines; nil when unsure.
    static func language(of lines: [String]) -> String? {
        let text = lines.joined(separator: "\n")
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        let first = lines.first?.trimmingCharacters(in: .whitespaces) ?? ""
        if first.hasPrefix("$ ") || first.hasPrefix("#!/bin/") || has(#"(?m)^(git|npm|npx|brew|pip3?|sudo|cd|ls|docker|yarn|curl) "#) {
            return "bash"
        }
        if has(#"(?m)^\s*</?[a-z][\w-]*[\s>]"#) { return "html" }
        if has(#"(?m)^(SELECT|INSERT INTO|UPDATE|DELETE FROM|CREATE TABLE) "#) { return "sql" }
        if has(#"(?m)^\s*(def |from [\w.]+ import |import \w+$|elif |print\()"#) && !has(";\\s*$") { return "python" }
        if has(#"(?m)^\s*((public |private |static )*func |guard |import (Foundation|SwiftUI|UIKit|AppKit)$|struct \w+: )"#) {
            return "swift"
        }
        if has(#"(console\.log|=>|function\s*\w*\(|(const|let) \w+ ?=.*;$|document\.|require\()"#) { return "javascript" }
        if has(#"(?m)^\s*\{\s*$"#) && has(#""\w+"\s*:"#) { return "json" }
        return nil
    }
}

/// Convert to Markdown's reading of math lines, and their LaTeX.
enum MathGuess {
    /// A whole line that is an equation: an `=` (or ≤ ≥ ≠ ≈) with math on both sides and no prose
    /// words (`E = mc²`, `a² + b² = c²`, `x = (-b ± √(b² − 4ac)) / 2a`, `2 + 2 = 4`).
    static func isEquation(_ line: String) -> Bool {
        let relations: [Character] = ["=", "≤", "≥", "≠", "≈"]
        guard line.contains(where: { relations.contains($0) }), line.count <= 120 else { return false }
        guard !line.contains("://"), !line.hasSuffix("."), !line.contains("==") else { return false }
        guard onlyMathWords(line) else { return false }
        // Something on each side of the relation.
        let parts = line.split(whereSeparator: { relations.contains($0) })
        guard parts.count >= 2, parts.allSatisfy({ $0.contains(where: { $0.isLetter || $0.isNumber }) }) else { return false }
        // And some math: an operator, a power, a root or a letter variable beside a number.
        let math = "+-−×÷*/^²³√π∑∫±·"
        return line.contains(where: { math.contains($0) }) || line.range(of: #"\d[a-z]|[a-z]\d"#, options: .regularExpression) != nil
    }

    /// In a math section, a line with a formula in it.
    static func looksMathy(_ line: String) -> Bool {
        let math = "=+−×÷*/^²³√π∑∫±·≤≥≠≈<>"
        return line.contains(where: { math.contains($0) }) && line.contains(where: { $0.isNumber || $0.isLetter })
            && onlyMathWords(line) && !line.hasSuffix(".")
    }

    /// Every word is a variable (three letters at most) or a known function.
    private static func onlyMathWords(_ line: String) -> Bool {
        let functions: Set<String> = ["sin", "cos", "tan", "log", "ln", "sqrt", "lim", "sum", "max", "min", "exp", "mod", "abs", "area", "speed", "mass", "force", "energy", "time", "distance", "velocity", "volume", "density", "pressure", "total", "cost", "price", "tax", "rate"]
        let words = line.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        return words.allSatisfy { $0.count <= 3 || functions.contains($0.lowercased()) }
            && words.filter { $0.count > 3 }.count <= 3
    }

    /// The line as LaTeX: Unicode math signs become their commands.
    static func latex(_ line: String) -> String {
        var out = ""
        let characters = Array(line)
        // `sqrt(x)` and `√(x)` / `√x` become `\sqrt{x}`.
        var index = 0
        func appendRoot(from start: Int) -> Int {
            var i = start
            if i < characters.count, characters[i] == "(" {
                var depth = 0
                var j = i
                while j < characters.count {
                    if characters[j] == "(" { depth += 1 }
                    if characters[j] == ")" { depth -= 1; if depth == 0 { break } }
                    j += 1
                }
                let inner = String(characters[(i + 1)..<min(j, characters.count)])
                out += "\\sqrt{" + latex(inner) + "}"
                return min(j + 1, characters.count)
            }
            var inner = ""
            while i < characters.count, characters[i].isLetter || characters[i].isNumber || "²³".contains(characters[i]) {
                inner.append(characters[i]); i += 1
            }
            out += "\\sqrt{" + latex(inner) + "}"
            return i
        }
        let symbols: [Character: String] = [
            "×": "\\times ", "÷": "\\div ", "·": "\\cdot ", "±": "\\pm ", "∓": "\\mp ", "≤": "\\le ", "≥": "\\ge ",
            "≠": "\\neq ", "≈": "\\approx ", "∞": "\\infty ", "π": "\\pi ", "θ": "\\theta ", "α": "\\alpha ",
            "β": "\\beta ", "γ": "\\gamma ", "δ": "\\delta ", "Δ": "\\Delta ", "λ": "\\lambda ", "μ": "\\mu ",
            "σ": "\\sigma ", "Σ": "\\Sigma ", "ω": "\\omega ", "Ω": "\\Omega ", "φ": "\\phi ", "∑": "\\sum ",
            "∫": "\\int ", "∂": "\\partial ", "→": "\\to ", "−": "-", "½": "\\frac{1}{2}", "¼": "\\frac{1}{4}",
            "¾": "\\frac{3}{4}", "°": "^\\circ",
        ]
        let superscripts: [Character: Character] = [
            "⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4", "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9", "ⁿ": "n",
        ]
        while index < characters.count {
            let character = characters[index]
            if character == "√" { index = appendRoot(from: index + 1); continue }
            if character == "s", String(characters[index...].prefix(5)) == "sqrt(" { index = appendRoot(from: index + 4); continue }
            if superscripts[character] != nil {
                var power = ""
                while index < characters.count, let digit = superscripts[characters[index]] { power.append(digit); index += 1 }
                out += power.count == 1 ? "^" + power : "^{" + power + "}"
                continue
            }
            if let symbol = symbols[character] {
                out += symbol
                index += 1
                continue
            }
            if character == "*" { out += "\\cdot "; index += 1; continue }
            if character == "<" || character == ">" || character == "!", index + 1 < characters.count, characters[index + 1] == "=" {
                out += character == "<" ? "\\le " : character == ">" ? "\\ge " : "\\neq "
                index += 2
                continue
            }
            out.append(character)
            index += 1
        }
        // Tidy the spaces the commands leave before a space or a closing brace.
        return out.replacingOccurrences(of: "  ", with: " ")
            .replacingOccurrences(of: " }", with: "}")
            .trimmingCharacters(in: .whitespaces)
    }
}
