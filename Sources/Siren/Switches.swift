import SwiftSyntax

private enum CaseStyle {

    case compact, expanded, grouped, uncertain, interpolation, errorConstruction

}

private let clearActions: Set<String> = [
    "fatalError",
    "preconditionFailure",
    "assertionFailure",
    "print",
    "debugPrint",
    "dismiss",
    "append",
    "removeAll",
    "send",
    "present",
    "track",
    "pop",
    "push",
    "cancel",
    "presentError",
    "presentSignInError"
]

extension Scanner {

    private func hasComplexInterpolation(_ node: Syntax,
                                         inside: Bool = false) -> Bool {

        let inSegment = inside || node.is(ExpressionSegmentSyntax.self)

        if inSegment && (node.is(FunctionCallExprSyntax.self) || node.is(SequenceExprSyntax.self) ||
            node.is(ClosureExprSyntax.self) || node.is(SubscriptCallExprSyntax.self)) {

            return true

        }

        return node.children(viewMode: .sourceAccurate).contains {

            hasComplexInterpolation(
                $0,
                inside: inSegment
            )

        }

    }

    private func plainError(_ expr: ExprSyntax) -> Bool {

        if expr.is(DeclReferenceExprSyntax.self) {
            return true
        }

        guard let member = expr.as(MemberAccessExprSyntax.self) else { return false }

        return member.base.map(plainError) ?? true

    }

    private func resultStyle(_ expr: ExprSyntax) -> CaseStyle {

        if spans(expr) {
            return .expanded
        }

        if let sequence = expr.as(SequenceExprSyntax.self) {

            let parts = Array(sequence.elements)

            if parts.count == 3 && parts[1].is(AssignmentExprSyntax.self) {
                return resultStyle(parts[2])
            }

            return .expanded

        }

        if let call = expr.as(FunctionCallExprSyntax.self) {

            if call.trailingClosure != nil || clearActions.contains(call.shortName) {
                return .expanded
            }

            if call.memberName != nil && call.memberName?.base == nil ||
                call.shortName.first?.isUppercase == true ||
                (["min", "max"].contains(call.shortName) && (call.memberName == nil || call.receiver == "Swift")) {

                return .compact

            }

            return .uncertain

        }

        if expr.is(IfExprSyntax.self) || expr.is(SwitchExprSyntax.self) || expr.is(AwaitExprSyntax.self) ||
            expr.is(TryExprSyntax.self) || expr.is(ClosureExprSyntax.self) {

            return .expanded

        }

        return .compact

    }

    private func style(_ n: SwitchCaseSyntax) -> CaseStyle {

        if let label = n.label.as(SwitchCaseLabelSyntax.self),
           label.caseItems.count > 1 {

            return .grouped

        }

        // A body below its label uses expanded spacing even for a single value.
        guard n.statements.count == 1,
              let item = n.statements.first,
              line(item) == end(n.label),
              !spans(item) else { return .expanded }

        if item.tokens(viewMode: .sourceAccurate).contains(where: {
            $0.tokenKind == .keyword(.try) || $0.tokenKind == .keyword(.await)
        }) {

            return .expanded

        }

        if let statement = item.item.as(ThrowStmtSyntax.self) {
            return plainError(statement.expression) ? .compact : .errorConstruction
        }

        if hasComplexInterpolation(Syntax(item)) {
            return .interpolation
        }

        if let statement = item.item.as(ReturnStmtSyntax.self) {

            guard let expression = statement.expression else { return .compact }
            return resultStyle(expression)

        }

        if let expression = item.item.as(ExprSyntax.self) {
            return resultStyle(expression)
        }

        if item.item.is(BreakStmtSyntax.self) || item.item.is(ContinueStmtSyntax.self) || item.item.is(FallThroughStmtSyntax.self) {
            return .compact
        }

        return .expanded

    }

    func switchLayout(_ n: SwitchExprSyntax) {

        opening(n.leftBrace)

        guard let first = n.cases.first,
              let last = n.cases.last else { return }

        let base = indent(line(n.switchKeyword))

        spacing(
            86,
            n.leftBrace,
            first,
            blank: false,
            "before the first switch label"
        )

        spacing(
            86,
            last,
            n.rightBrace,
            blank: false,
            "before the switch closes"
        )

        aligned(
            n.rightBrace,
            base,
            "the switch closing brace",
            rule: 86
        )

        var previous: (item: SwitchCaseSyntax, kind: CaseStyle)?

        for element in n.cases {

            guard let item = element.as(SwitchCaseSyntax.self) else {

                previous = nil
                continue

            }

            let kind = style(item)
            let mark = item.label

            aligned(
                item,
                base,
                "this switch label",
                rule: 86
            )

            guard let body = item.statements.first else { continue }

            adjacent(Array(item.statements))

            for stmt in item.statements {

                aligned(
                    stmt,
                    base + 4,
                    "this switch case body"
                )

            }

            if let previous {

                if previous.kind == .grouped || kind == .grouped {

                    spacing(
                        89,
                        previous.item,
                        item,
                        blank: true,
                        "beside a shared-pattern case"
                    )

                } else if previous.kind == .expanded || kind == .expanded {

                    spacing(
                        88,
                        previous.item,
                        item,
                        blank: true,
                        "beside an expanded switch case"
                    )

                }

            }

            previous = (item, kind)

            switch kind {
            case .grouped:

                if let label = mark.as(SwitchCaseLabelSyntax.self),
                   let first = label.caseItems.first,
                   let last = label.caseItems.last {

                    join(
                        89,
                        label.caseKeyword,
                        first,
                        " ",
                        "Keep the first pattern after case on the same line."
                    )

                    for (prior, next) in zip(
                        label.caseItems,
                        label.caseItems.dropFirst()
                    ) {

                        if line(next) <= end(prior) || start(next).column != base + 9 {

                            flag(
                                89,
                                next,
                                "Place this additional pattern on its own line, indented \(base + 8) spaces."
                            )

                        }

                    }

                    join(
                        89,
                        last,
                        label.colon,
                        "",
                        "Attach the colon to the final pattern."
                    )

                }

                spacing(
                    89,
                    mark,
                    body,
                    blank: true,
                    "after the shared case label"
                )

            case .compact:

                observe(87)

            case .expanded:

                spacing(
                    88,
                    mark,
                    body,
                    blank: true,
                    "after this expanded case label"
                )

            case .uncertain:

                flag(
                    87,
                    body,
                    "Check whether this call is a simple factory result or an action requiring an expanded case.",
                    review: true
                )

            case .interpolation:

                flag(
                    87,
                    body,
                    "Check whether the work inside this string interpolation warrants an expanded case.",
                    review: true
                )

            case .errorConstruction:

                flag(
                    88,
                    body,
                    "Check whether constructing this error warrants an expanded case.",
                    review: true
                )
            }

        }

    }

}
