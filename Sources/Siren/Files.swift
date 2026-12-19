import Foundation
import SwiftSyntax

extension Scanner {

    func token(_ n: TokenSyntax) {

        if n.leadingTrivia.contains(where: \.isComment) {

            comments(
                n.leadingTrivia,
                n.position
            )

        }

        if n.trailingTrivia.contains(where: \.isComment) {

            comments(
                n.trailingTrivia,
                n.endPositionBeforeTrailingTrivia
            )

        }

        switch n.tokenKind {
        case .semicolon:

            observe(102)
            let next = n.nextToken(viewMode: .sourceAccurate)

            if let next,
               line(n) == line(next) && next.text != "}" && !next.text.isEmpty {

                flag(
                    102,
                    n,
                    "Remove the semicolon and move the next statement to a separate line."
                )

            }

        case .equal,
                .arrow,
                .binaryOperator:

            if case .binaryOperator = n.tokenKind,
               n.parent?.is(BinaryOperatorExprSyntax.self) != true {

                break

            }

            let ranges = ["...", "..<"].contains(n.text)

            if !ranges && !["=", "->", "+", "-", "*", "/", "%", "<", ">", "==", "!=", "<=", ">=", "===", "!==", "+=", "-=", "*=", "/=", "%="].contains(n.text) {
                break
            }

            guard let prev = n.previousToken(viewMode: .sourceAccurate),
                  let next = n.nextToken(viewMode: .sourceAccurate) else { break }

            observe(100)

            let a = gap(
                prev,
                n
            ), b = gap(
                n,
                next
            )

            if ranges {

                let simple = [prev, next].allSatisfy { word in

                    switch word.tokenKind {
                    case .identifier,
                            .integerLiteral:

                        return true

                    default: return false
                    }

                }

                if simple && line(prev) == line(next) && (!a.isEmpty || !b.isEmpty) && (a + b).allSatisfy(\.isWhitespace) {

                    flag(
                        100,
                        n,
                        "Keep this simple range compact, with no spaces around \(n.text)."
                    )

                }

            } else if a.isEmpty || b.isEmpty {

                flag(
                    100,
                    n,
                    "Put spaces on both sides of \(n.text)."
                )

            }

        case .leftParen,
                .leftSquare,
                .leftAngle:

            if n.text == "[" && n.parent?.is(SubscriptCallExprSyntax.self) != true {
                return
            }

            if let next = n.nextToken(viewMode: .sourceAccurate),
               line(n) == line(next) {

                join(
                    101,
                    n,
                    next,
                    "",
                    "Remove padding just inside \(n.text)."
                )

            }

        case .rightParen,
                .rightSquare,
                .rightAngle:

            if n.text == "]" && n.parent?.is(SubscriptCallExprSyntax.self) != true {
                return
            }

            if let prev = n.previousToken(viewMode: .sourceAccurate),
               line(n) == line(prev),
               !["(", "[", "<"].contains(prev.text) {

                join(
                    101,
                    prev,
                    n,
                    "",
                    "Remove padding before \(n.text)."
                )

            }

        default: break
        }

    }

    func comments(_ trivia: Trivia,
                  _ position: AbsolutePosition) {

        var offset = position.utf8Offset

        for piece in trivia {

            let size = piece.sourceLength.utf8Length

            defer {
                offset += size
            }

            switch piece {
            case .blockComment,
                    .docBlockComment:

                let first = locations.location(for: AbsolutePosition(utf8Offset: offset)).line
                let last = locations.location(for: AbsolutePosition(utf8Offset: offset + size)).line
                blockComments.formUnion(first...last)

            default: break
            }

        }

    }

    func directives(_ n: IfConfigDeclSyntax) {

        observe(98)
        let expected = start(n).column

        for clause in n.clauses {

            if start(clause.poundKeyword).column != expected {

                flag(
                    98,
                    clause.poundKeyword,
                    "Check the alignment of the conditional compilation directives.",
                    review: true
                )

            }

            if let statements = clause.elements?.as(CodeBlockItemListSyntax.self) {
                adjacent(Array(statements))
            }

        }

        if start(n.poundEndif).column != expected {

            flag(
                98,
                n.poundEndif,
                "Align #endif with its matching #if.",
                review: true
            )

        }

    }

    func macro(_ n: MacroExpansionExprSyntax) {

        if n.macroName.text == "Preview" {
            observe(94)
        } else {
            observe(98)
        }

    }

    func macroDecl(_ n: MacroExpansionDeclSyntax) {

        if n.macroName.text == "Preview" {
            observe(94)
        } else {
            observe(98)
        }

    }

    func fileLayout(_ tree: SourceFileSyntax) {

        let items = tree.statements

        if let first = items.first,
           first.item.is(ImportDeclSyntax.self),
           line(first) > 1 {

            let header = (1..<line(first)).contains { stripped($0).hasPrefix("//") }

            if header {

                observe(92)

                if !(1..<line(first)).contains(where: blank) && stripped(line(first) - 1).hasPrefix("//") {

                    flag(
                        92,
                        first,
                        "Leave a blank line between the file header and the first import."
                    )

                }

            }

        }

        for item in items {

            if !item.item.is(IfConfigDeclSyntax.self) {

                aligned(
                    item,
                    0,
                    "this top-level declaration"
                )

            }

            if item.item.is(ImportDeclSyntax.self) {
                observe(93)
            }

        }

        for (a, b) in zip(
            items,
            items.dropFirst()
        ) {

            if a.item.is(IfConfigDeclSyntax.self) || b.item.is(IfConfigDeclSyntax.self) {
                continue
            }

            let isPreview = b.item.as(MacroExpansionExprSyntax.self)?.macroName.text == "Preview"
                || b.item.as(MacroExpansionDeclSyntax.self)?.macroName.text == "Preview"

            if isPreview {

                spacing(
                    94,
                    a,
                    b,
                    blank: true,
                    "before #Preview"
                )

            } else if a.item.is(ImportDeclSyntax.self) {

                if b.item.is(ImportDeclSyntax.self) {

                    if a.semicolon == nil {

                        spacing(
                            93,
                            a,
                            b,
                            blank: false,
                            "between consecutive imports"
                        )

                    }

                } else {

                    spacing(
                        93,
                        a,
                        b,
                        blank: true,
                        "between imports and declarations"
                    )

                }

            } else if a.item.is(DeclSyntax.self) && b.item.is(DeclSyntax.self) &&
                !(a.item.is(VariableDeclSyntax.self) && b.item.is(VariableDeclSyntax.self)) {

                spacing(
                    68,
                    a,
                    b,
                    blank: true,
                    "between top-level declarations"
                )

            }

        }

        observe(95)
        observe(96)
        observe(69)
        let last = lines.lastIndex(where: { !$0.allSatisfy(\.isWhitespace) }).map { $0 + 1 } ?? 0
        var run = 0

        for (index, text) in lines.enumerated() {

            let n = index + 1

            if protectedLines.contains(n) || blockComments.contains(n) {

                run = 0
                continue

            }

            let count = text.utf8.reversed().prefix { $0 == 32 || $0 == 9 }.count

            if count > 0 {

                emit(
                    96,
                    n,
                    text.utf8.count - count + 1,
                    count == text.utf8.count
                        ? "Clear whitespace from this blank line."
                        : "Remove trailing spaces or tabs."
                )

            }

            if blank(n) {

                if run == 0 {
                    run = n
                }

                continue

            }

            if run > 0 && n - run > 1 && !handledBlankRuns.contains(run) {

                emit(
                    69,
                    run + 1,
                    1,
                    "Reduce this run of \(n - run) blank lines to one.",
                    through: n - 1
                )

            }

            run = 0

            if text.prefix(while: \.isWhitespace).contains("\t") {

                emit(
                    95,
                    n,
                    1,
                    "Use four spaces per indentation level instead of tabs."
                )

            }

            if stripped(n).hasPrefix("//") {

                commentLine(
                    n,
                    last
                )

            }

        }

        if last == 0 || lines.count != last + 1 || lines.last?.isEmpty != true {

            emit(
                96,
                max(1, last),
                last > 0 ? lines[last - 1].utf8.count + 1 : 1,
                "End the file with exactly one newline."
            )

        }

    }

    private func commentLine(_ n: Int,
                             _ last: Int) {

        let t = stripped(n)

        if t.hasPrefix("// MARK:") || t.hasPrefix("//MARK:") {

            observe(92)

            if !t.hasPrefix("// MARK: - ") || (n > 1 && !blank(n - 1)) || (n < last && !blank(n + 1)) {

                emit(
                    92,
                    n,
                    indent(n) + 1,
                    "Use // MARK: - Section with a blank line above and below."
                )

            }

            return

        }

        guard n < last,
              !stripped(n + 1).hasPrefix("//"),
              !t.hasPrefix("// swift"),
              !t.hasPrefix("//swift"),
              !t.hasPrefix("// #") else { return }

        observe(97)

        if t.hasPrefix("///") && blank(n + 1) && !t.contains("DEV-NOTE") && n + 2 <= last && !stripped(n + 2).hasPrefix("//") {

            emit(
                97,
                n,
                indent(n) + 1,
                "Attach the doc comment to the declaration below it."
            )

        } else if !blank(n + 1) && !stripped(n + 1).hasPrefix("}") && !stripped(n + 1).hasPrefix("#")
            && indent(n) != indent(n + 1) {

            emit(
                97,
                n,
                indent(n) + 1,
                "Check the comment's alignment with the following code. Preserve examples.",
                review: true
            )

        }

    }

}
