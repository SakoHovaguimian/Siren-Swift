import SwiftSyntax

extension Scanner {

    func trailingComma(_ comma: TokenSyntax?) {

        observe(107)

        if let comma {

            flag(
                107,
                comma,
                "Remove the final comma. Keep commas separating other items."
            )

        }

    }

    func call(_ c: FunctionCallExprSyntax) {

        guard let left = c.leftParen,
              let right = c.rightParen else { return }

        let name = c.shortName.isEmpty ? "this call" : c.shortName
        let args = Array(c.arguments)
        trailingComma(args.last?.trailingComma)
        var multilineLiteral = false
        var badLabels: [(name: String, colon: TokenSyntax)] = []

        for arg in args {

            if arg.expression.is(ClosureExprSyntax.self) {
                observe(60)
            }

            if (arg.expression.is(StringLiteralExprSyntax.self) || arg.expression.is(RegexLiteralExprSyntax.self)) && spans(arg.expression) {

                observe(61)
                multilineLiteral = true

            }

            if let label = arg.label,
               let colon = arg.colon {

                observe(108)

                let before = gap(
                    label,
                    colon
                ), after = gap(
                    colon,
                    arg.expression
                )

                if (before != "" && before.allSatisfy(\.isWhitespace)) ||
                    (line(colon) == line(arg.expression) && after != " " && after.allSatisfy(\.isWhitespace)) {

                    badLabels.append((label.text, colon))

                }

            }

        }

        if let first = badLabels.first,
           let last = badLabels.last {

            let sites = badLabels.map { bad in

                let loc = start(bad.colon)

                return FindingSite(
                    line: loc.line,
                    column: loc.column,
                    name: bad.name
                )

            }

            let labels = sites.map { "\($0.name) (L\($0.line))" }.joined(separator: ", ")

            flag(
                108,
                first.colon,
                "In \(name), use no space before the colon and one space after it for \(labels).",
                through: line(last.colon),
                sites: sites
            )

        }

        if coveredByParent(c) {
            return
        }

        let policy = layout(c)

        let comments = args.contains { $0.hasLayoutComment } || left.trailingTrivia.contains(where: \.isComment)
            || right.leadingTrivia.contains(where: \.isComment)

        switch policy {
        case .singleLine(let id):

            observe(id)
            inlineParents.insert(c.arguments.id)

            if id == 54 {
                dateParents.insert(c.arguments.id)
            }

            if line(left) != line(right) {

                let manual = comments || multilineLiteral

                flag(
                    id,
                    left,
                    manual
                        ? "Review \(name) for inline layout while preserving comments and literal contents."
                        : "Keep \(name) and its arguments on one line. Extract complex expressions only if evaluation stays the same.",
                    through: line(right),
                    review: manual
                )

            }

        case .connected(let id):

            observe(id)

            if !connected(
                left,
                args,
                right
            ) {

                flag(
                    id,
                    left,
                    "Keep the outer arguments of \(name) together. Connect parentheses and allow nested calls to expand in place.",
                    through: line(right),
                    review: comments || multilineLiteral
                )

            }

        case .vertical(let id):

            vertical(
                id,
                name,
                left,
                args,
                right
            )

        case .uncertain(let id):

            observe(id)

            if id != 54 && id != 56 || line(left) != line(right) {

                flag(
                    id,
                    left,
                    "Check the type or expression context before applying this compact exception to \(name).",
                    through: line(right),
                    review: true
                )

            }

        case .ordinary:

            if args.count > 1 {

                vertical(
                    12,
                    name,
                    left,
                    args,
                    right
                )

            } else if let arg = args.first {

                observe(57)

                if line(left) == line(right) {
                    return
                }

                if multilineLiteral {

                    if line(arg) > line(left) && firstOnLine(arg) {

                        aligned(
                            arg,
                            indent(line(left)) + 4,
                            "the literal argument",
                            rule: 61
                        )

                    }

                    if line(right) > end(arg) {

                        aligned(
                            right,
                            indent(line(left)),
                            "the call's closing parenthesis",
                            rule: 61
                        )

                    }

                } else if !connected(
                    left,
                    args,
                    right
                ) && !comments {

                    if independentChain(arg.expression) {

                        // A chain can have its own lines. Keep its intentional indentation.
                        if line(arg) > line(left) && line(right) > end(arg) &&
                            (line(arg) > line(left) + 1 || line(right) > end(arg) + 1) {

                            flag(
                                57,
                                left,
                                "Keep the wrapped chain inside \(name) without blank lines just inside the parentheses.",
                                through: line(right)
                            )

                        }

                        return

                    }

                    let nested = arg.expression.is(FunctionCallExprSyntax.self) || arg.expression.is(MemberAccessExprSyntax.self)

                    let simple = !spans(arg.expression) && (arg.expression.is(DeclReferenceExprSyntax.self) ||
                        arg.expression.is(IntegerLiteralExprSyntax.self) || arg.expression.is(BooleanLiteralExprSyntax.self) ||
                        arg.expression.is(NilLiteralExprSyntax.self) || arg.expression.is(FloatLiteralExprSyntax.self))

                    let review = !(simple || nested || arg.expression.is(ClosureExprSyntax.self))

                    if review {

                        flag(
                            57,
                            left,
                            "Check whether the single argument to \(name) can stay inline.",
                            through: line(right),
                            review: true
                        )

                    } else {
                        recordDisconnectedCall(c)
                    }

                }

            }
        }

    }

    func connected(_ left: TokenSyntax,
                   _ args: [LabeledExprSyntax],
                   _ right: TokenSyntax) -> Bool {

        var previous = line(left)

        for arg in args {

            if line(arg) != previous || line(arg.expression) != line(arg) {
                return false
            }

            if let comma = arg.trailingComma,
               line(comma) != end(arg.expression) {

                return false

            }

            previous = end(arg)

        }

        return previous == line(right)

    }

    func vertical(_ id: Int,
                  _ name: String,
                  _ left: TokenSyntax,
                  _ args: [LabeledExprSyntax],
                  _ right: TokenSyntax) {

        observe(id)
        let base = indent(line(left))
        var previous = line(left)
        var correct = true

        for arg in args {

            if line(arg) <= previous || start(arg).column != base + 5 {
                correct = false
            }

            previous = end(arg)

        }

        if line(right) <= previous || start(right).column != base + 1 {
            correct = false
        }

        if !correct {

            let label = id == 104 ? "This Rune inset contains a call. " : ""
            var advice = "Put all \(args.count) arguments of \(name) on separate lines at \(base + 4) spaces. Align ) at \(base) spaces."

            if let expression = left.ancestor(SequenceExprSyntax.self),
               expression.elements.contains(where: { $0.is(UnresolvedTernaryExprSyntax.self) }) {

                advice = "Expand \(name) one argument per line. If wrapping the ternary, align leading ? and : one level in, then indent the arguments one further level. Keep the nested closing parentheses connected."

            } else if let call = left.parent?.as(FunctionCallExprSyntax.self),
                      call.trailingClosure != nil {

                advice += " Attach the trailing closure to ) and space its body independently."

            }

            flag(
                id,
                left,
                label + advice,
                through: line(right)
            )

        }

    }

}
