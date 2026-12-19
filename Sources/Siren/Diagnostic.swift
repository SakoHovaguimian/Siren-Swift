import Foundation
import SwiftSyntax

struct FindingSite: Encodable,
                    Hashable {

    let line: Int
    let column: Int
    let name: String

}

struct Finding: Encodable,
                Hashable {

    let rule: Int
    let severity: String
    let path: String
    let line: Int
    let column: Int
    let endLine: Int
    let message: String
    let occurrences: Int
    let sites: [FindingSite]?

}

struct FileReport: Encodable {

    let path: String
    let encountered: [Int]
    let findings: [Finding]
    let lines: Int

}

extension SyntaxProtocol {

    func ancestor<T: SyntaxProtocol>(_ type: T.Type) -> T? {

        var current = parent

        while let node = current {

            if let match = node.as(T.self) {
                return match
            }

            current = node.parent

        }

        return nil

    }

    var hasLayoutComment: Bool {

        tokens(viewMode: .sourceAccurate).contains {
            $0.leadingTrivia.contains(where: \.isComment) || $0.trailingTrivia.contains(where: \.isComment)
        }

    }

}

extension Scanner {

    func start(_ node: some SyntaxProtocol) -> SourceLocation {
        locations.location(for: node.positionAfterSkippingLeadingTrivia)
    }

    func line(_ node: some SyntaxProtocol) -> Int {
        start(node).line
    }

    func end(_ node: some SyntaxProtocol) -> Int {
        locations.location(for: node.endPositionBeforeTrailingTrivia).line
    }

    func spans(_ node: some SyntaxProtocol) -> Bool {
        end(node) > line(node)
    }

    func indent(_ n: Int) -> Int {

        guard n > 0,
              n <= lines.count else { return 0 }

        return lines[n - 1].utf8.prefix { $0 == 32 || $0 == 9 }.count

    }

    func stripped(_ n: Int) -> String {

        guard n > 0,
              n <= lines.count else { return "" }

        return lines[n - 1].trimmingCharacters(in: .whitespaces)

    }

    func blank(_ n: Int) -> Bool {
        n > 0 && n <= lines.count && lines[n - 1].allSatisfy(\.isWhitespace)
    }

    func firstOnLine(_ node: some SyntaxProtocol) -> Bool {

        let loc = start(node)
        return loc.column == indent(loc.line) + 1

    }

    func gap(_ a: some SyntaxProtocol,
             _ b: some SyntaxProtocol) -> String {

        let from = a.endPositionBeforeTrailingTrivia.utf8Offset
        let to = b.positionAfterSkippingLeadingTrivia.utf8Offset

        guard to >= from else { return "" }

        return String(
            decoding: bytes[from..<to],
            as: UTF8.self
        )

    }

    func observe(_ id: Int) {
        encountered.insert(id)
    }

    func emit(_ id: Int,
              _ n: Int,
              _ column: Int,
              _ message: String,
              through: Int? = nil,
              review: Bool = false,
              sites: [FindingSite] = []) {

        observe(id)

        let item = Finding(
            rule: id,
            severity: review ? "review" : "error",
            path: path,
            line: n,
            column: column,
            endLine: max(n, through ?? n),
            message: message,
            occurrences: max(1, sites.count),
            sites: sites.isEmpty ? nil : sites
        )

        if seen.insert(item).inserted {
            findings.append(item)
        }

    }

    func flag(_ id: Int,
              _ node: some SyntaxProtocol,
              _ message: String,
              through: Int? = nil,
              review: Bool = false,
              sites: [FindingSite] = []) {

        let loc = start(node)

        emit(
            id,
            loc.line,
            loc.column,
            message,
            through: through ?? end(node),
            review: review,
            sites: sites
        )

    }

    // Count one diagnostic per boundary. Rule 69 handles runs of excess empty
    // lines globally. A non-whitespace boundary can contain an attached comment.
    func spacing(_ id: Int,
                 _ a: some SyntaxProtocol,
                 _ b: some SyntaxProtocol,
                 blank wanted: Bool,
                 _ description: String) {

        observe(id)
        let first = end(a), last = line(b)

        let between = gap(
            a,
            b
        )

        if !between.allSatisfy(\.isWhitespace) {

            if between.contains("//") || between.contains("/*") {

                observe(65)

                if wanted && last > first && !(first + 1..<last).contains(where: blank) {

                    emit(
                        65,
                        last,
                        start(b).column,
                        "Check where the comment belongs. Leave a blank line \(description) outside the comment group.",
                        review: true
                    )

                }

            }

            return

        }

        if wanted ? last < first + 2 : last != first + 1 {

            let action = wanted ? "Leave one blank line" : (last == first ? "Start a new line" : "Remove the blank line")
            let loc = start(b)

            emit(
                id,
                loc.line,
                loc.column,
                "\(action) \(description).",
                through: loc.line
            )

            if !wanted && last > first + 2 {
                handledBlankRuns.insert(first + 1)
            }

        }

    }

    func aligned(_ node: some SyntaxProtocol,
                 _ expected: Int,
                 _ role: String,
                 rule: Int = 95) {

        observe(rule)
        let loc = start(node)

        guard firstOnLine(node),
              indent(loc.line) != expected,
              !lines[loc.line - 1].prefix(while: \.isWhitespace).contains("\t") else { return }

        emit(
            rule,
            loc.line,
            loc.column,
            "Indent \(role) with \(expected) spaces (found \(indent(loc.line)))."
        )

    }

    func join(_ id: Int,
              _ left: some SyntaxProtocol,
              _ right: some SyntaxProtocol,
              _ separator: String,
              _ message: String) {

        observe(id)

        let between = gap(
            left,
            right
        )

        if between != separator && between.allSatisfy(\.isWhitespace) {

            let loc = start(right)

            emit(
                id,
                loc.line,
                loc.column,
                message
            )

        }

    }

    func empty(_ left: TokenSyntax,
               _ right: TokenSyntax) {

        observe(64)

        let space = gap(
            left,
            right
        )

        if !space.isEmpty && space.allSatisfy(\.isWhitespace) {

            flag(
                64,
                left,
                "Use {} for an empty body.",
                through: line(right)
            )

        } else if !space.isEmpty {
            observe(65)
        }

    }

    func opening(_ brace: TokenSyntax,
                 rule: Int = 103) {

        guard let prev = brace.previousToken(viewMode: .sourceAccurate) else { return }

        join(
            rule,
            prev,
            brace,
            " ",
            "Attach the opening brace to the header with one space."
        )

    }

}
