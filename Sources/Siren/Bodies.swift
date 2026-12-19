import SwiftSyntax

extension Scanner {

    // Specialized boundaries own the diagnostic even when the general rule agrees.
    func adjacent(_ items: [CodeBlockItemSyntax],
                  allowGuardPair: Bool = false,
                  inCatch: Bool = false) {

        guard items.count > 1 else { return }

        observe(102)
        let wrapped = items.map(willWrap)

        for (i, before) in items.dropLast().enumerated() {

            let after = items[i + 1]

            if before.item.is(IfConfigDeclSyntax.self) || after.item.is(IfConfigDeclSyntax.self) {
                continue
            }

            let previousGuard = before.item.is(GuardStmtSyntax.self)
            let nextGuard = after.item.is(GuardStmtSyntax.self)
            let wraps = wrapped[i] || wrapped[i + 1]

            if end(before) == line(after) && before.semicolon != nil {
                continue
            }

            if after.item.is(ReturnStmtSyntax.self) {

                spacing(
                    2,
                    before,
                    after,
                    blank: wraps || items.count > 2,
                    "before return"
                )

            } else if nextGuard {

                if !wraps && pairedGuard(
                    before,
                    after
                ) {

                    observe(5)
                    continue

                }

                spacing(
                    5,
                    before,
                    after,
                    blank: !previousGuard || wraps,
                    previousGuard && !wraps ? "between consecutive single-line guards" : "before this guard"
                )

            } else if previousGuard {

                let action = after.item.is(ExprSyntax.self) || after.item.is(ThrowStmtSyntax.self)
                let pair = items.count == 2 && !wraps && (inCatch || (allowGuardPair && action))

                spacing(
                    pair && inCatch ? 11 : 4,
                    before,
                    after,
                    blank: !pair,
                    pair ? "between the inline guard and the only single-line action" : "after the guard group"
                )

            } else if wraps {

                spacing(
                    3,
                    before,
                    after,
                    blank: true,
                    "between statements when one spans several lines"
                )

            } else if end(before) == line(after) {

                flag(
                    102,
                    after,
                    "Put independent statements on separate lines."
                )

            }

        }

    }

    func body(_ head: TokenSyntax,
              _ list: CodeBlockItemListSyntax,
              _ tail: TokenSyntax,
              owner: Int,
              rule: Int = 1,
              forced: Bool = false,
              required: Int? = nil,
              inCatch: Bool = false,
              closure: Bool = false,
              method: Bool = false) {

        let items = Array(list)

        guard let first = items.first,
              let last = items.last else {

            empty(
                head,
                tail
            )

            return

        }

        let expanded = forced || items.count > 1 || willWrap(first)
        let singleLine = line(head) == line(tail)

        if singleLine && !expanded && required == nil {
            return
        }

        if !expanded,
           let id = required,
           line(first) == line(head) || end(last) == line(tail) {

            flag(
                id,
                head,
                "Put the body on its own indented line between the braces.",
                through: line(tail)
            )

        } else if expanded || !singleLine {

            let edgeID = expanded ? rule : required ?? rule

            spacing(
                edgeID,
                head,
                first,
                blank: expanded,
                "after the body opens"
            )

            spacing(
                edgeID,
                last,
                tail,
                blank: expanded,
                "before the body closes"
            )

        }

        for item in items where !item.item.is(IfConfigDeclSyntax.self) {

            if firstOnLine(item) && indent(line(item)) != owner + 4 {
                ownerIndent[line(item)] = owner + 4
            }

            aligned(
                item,
                owner + 4,
                closure ? "the closure body" : "this statement",
                rule: closure ? 76 : 95
            )

        }

        aligned(
            tail,
            owner,
            "the closing brace",
            rule: 103
        )

        adjacent(
            items,
            allowGuardPair: closure || method,
            inCatch: inCatch
        )

    }

    func block(_ n: CodeBlockSyntax) {

        guard let p = n.parent else { return }

        let brace = n.leftBrace
        var owner = ownerIndent[line(p)] ?? indent(line(p))
        var rule = 1, required: Int?
        var forced = false
        let isDeclaration = p.is(FunctionDeclSyntax.self) || p.is(InitializerDeclSyntax.self)

        if !p.is(GuardStmtSyntax.self) {

            let constraints = p.children(viewMode: .sourceAccurate).contains { $0.is(GenericWhereClauseSyntax.self) }

            opening(
                brace,
                rule: isDeclaration && !constraints ? 71 : 103
            )

        }

        if let g = p.as(GuardStmtSyntax.self) {

            observe(6)

            if g.body.statements.count == 1,
               let only = g.body.statements.first,
               simpleExit(only),
               !spans(only) {

                let inGetter = directGetterGuard(g)
                let inline = line(brace) == line(n.rightBrace)

                if !inline && inGetter {
                    required = 105
                } else if gap(
                    brace,
                    only
                ).allSatisfy(\.isWhitespace) && gap(
                    only,
                    n.rightBrace
                ).allSatisfy(\.isWhitespace) {

                    if needsGuardJoin(g) || !inline || gap(
                        brace,
                        only
                    ) != " " || gap(
                        only,
                        n.rightBrace
                    ) != " " {

                        let prefix = needsGuardJoin(g) ? "Attach else to the preceding ) with one space. " : ""

                        flag(
                            6,
                            brace,
                            prefix + "Keep the simple guard exit on the else line with one space inside each brace.",
                            through: end(n)
                        )

                    }

                    return

                }

            } else {

                rule = 6
                required = 6

            }

            if needsGuardJoin(g) {

                flag(
                    6,
                    g.elseKeyword,
                    "Attach else to the final condition as ) else {."
                )

            }

        } else if let branch = p.as(IfExprSyntax.self) {

            required = 7
            observe(7)

            if branch.body.id == n.id && (end(branch.conditions) > line(branch.ifKeyword) ||
                requiresExpansion(Syntax(branch.conditions))) {

                forced = true
                rule = 8

            }

        } else if p.is(ForStmtSyntax.self) || p.is(WhileStmtSyntax.self) || p.is(RepeatStmtSyntax.self) {

            required = 63
            rule = 63

        } else if p.is(DeferStmtSyntax.self) {
            rule = 62
        } else if p.is(InitializerDeclSyntax.self) && n.statements.allSatisfy({
            $0.item.as(SequenceExprSyntax.self)?.elements.contains(where: { $0.is(AssignmentExprSyntax.self) }) == true
        }) {

            rule = 66

        } else if p.is(CatchClauseSyntax.self) {
            owner = indent(line(p))
        }

        body(
            brace,
            n.statements,
            n.rightBrace,
            owner: owner,
            rule: rule,
            forced: forced,
            required: required,
            inCatch: p.is(CatchClauseSyntax.self),
            method: isDeclaration
        )

    }

    func simpleExit(_ item: CodeBlockItemSyntax) -> Bool {

        if item.item.is(ContinueStmtSyntax.self) || item.item.is(BreakStmtSyntax.self) {
            return true
        }

        guard item.item.is(ReturnStmtSyntax.self) || item.item.is(ThrowStmtSyntax.self) else { return false }
        guard let expr = item.item.as(ReturnStmtSyntax.self)?.expression ?? item.item.as(ThrowStmtSyntax.self)?.expression else { return true }

        if let call = expr.as(FunctionCallExprSyntax.self) {
            return call.arguments.isEmpty && call.trailingClosure == nil && !call.calledExpression.is(FunctionCallExprSyntax.self)
        }

        return !expr.is(TryExprSyntax.self) && !expr.is(AwaitExprSyntax.self)
            && !expr.is(SequenceExprSyntax.self) && !expr.is(IfExprSyntax.self)
            && !expr.is(SwitchExprSyntax.self) && !expr.is(ClosureExprSyntax.self)
            && !expr.tokens(viewMode: .sourceAccurate).contains { $0.text == "(" }

    }

    private func needsGuardJoin(_ n: GuardStmtSyntax) -> Bool {

        guard let last = n.conditions.lastToken(viewMode: .sourceAccurate),
              last.tokenKind == .rightParen,
              line(last) > line(n.guardKeyword) else { return false }

        let space = gap(
            last,
            n.elseKeyword
        )

        return space != " " && space.allSatisfy(\.isWhitespace)

    }

    func guardStatement(_ n: GuardStmtSyntax) {

        observe(6)

        join(
            6,
            n.elseKeyword,
            n.body.leftBrace,
            " ",
            "Attach the opening brace to the guard's else with one space."
        )

    }

    func branches(_ n: IfExprSyntax) {

        guard let keyword = n.elseKeyword,
              let other = n.elseBody else { return }

        let wrapped = other.as(IfExprSyntax.self).map {
            spans($0.conditions) || requiresExpansion(Syntax($0.conditions))
        } == true

        let advice = wrapped
            ? "Join as } else if and realign continuation lines under the first condition."
            : "Join this branch to the preceding brace as } else."

        join(
            8,
            n.body.rightBrace,
            keyword,
            " ",
            advice
        )

        if let branch = other.as(IfExprSyntax.self) {

            join(
                8,
                keyword,
                branch.ifKeyword,
                " ",
                wrapped ? advice : "Keep else if together."
            )

        }

    }

    func catchClause(_ n: CatchClauseSyntax) {

        if let prev = n.catchKeyword.previousToken(viewMode: .sourceAccurate) {

            join(
                9,
                prev,
                n.catchKeyword,
                " ",
                "Join catch to the preceding closing brace with one space."
            )

        }

        observe(10)
        let words = n.catchItems.tokens(viewMode: .sourceAccurate).map(\.text)

        if words.count == 4 && words[0] == "(" && words[1] == "let" && words[3] == ")" {

            flag(
                10,
                n.catchKeyword,
                "Use catch let \(words[2]) without the outer parentheses."
            )

        }

    }

    func repeatLoop(_ n: RepeatStmtSyntax) {

        join(
            63,
            n.body.rightBrace,
            n.whileKeyword,
            " ",
            "Keep the final while on the closing brace line."
        )

    }

    func accessor(_ n: AccessorBlockSyntax) {

        if let getter = n.accessors.as(CodeBlockItemListSyntax.self) {

            observe(105)

            opening(
                n.leftBrace,
                rule: n.parent?.is(SubscriptDeclSyntax.self) == true ? 71 : 103
            )

            let owner = n.parent.map { indent(line($0)) } ?? indent(line(n.leftBrace))

            body(
                n.leftBrace,
                getter,
                n.rightBrace,
                owner: owner,
                required: 105
            )

        } else if let accessors = n.accessors.as(AccessorDeclListSyntax.self),
                  accessors.contains(where: { $0.body != nil }) {

            opening(n.leftBrace)

            for a in accessors {

                aligned(
                    a,
                    indent(line(n.leftBrace)) + 4,
                    "this accessor"
                )

            }

            aligned(
                n.rightBrace,
                indent(line(n.leftBrace)),
                "the closing brace",
                rule: 103
            )

        }

    }

    func closure(_ n: ClosureExprSyntax) {

        var id = 1
        var owner = indent(line(n.leftBrace))

        if let call = n.parent?.as(FunctionCallExprSyntax.self),
           call.trailingClosure?.id == n.id {

            let name = call.shortName

            if let binding = call.ancestor(PatternBindingSyntax.self),
               let annotation = binding.typeAnnotation,
               spans(annotation),
               end(annotation) == line(n.leftBrace) {

                owner = indent(line(binding))

            }

            if name == "Task" || name == "task" || (name == "run" && call.receiver == "MainActor") {
                id = 62
            }

            if let last = call.rightParen ?? call.calledExpression.lastToken(viewMode: .sourceAccurate) {

                let special = ["withAnimation": 17, "safeAreaInset": 28, "ForEach": 29][name] ?? 60

                join(
                    special,
                    last,
                    n.leftBrace,
                    " ",
                    "Keep the trailing closure's opening brace on the call line with one space."
                )

            }

        } else if let extra = n.parent?.as(MultipleTrailingClosureElementSyntax.self) {

            if let prev = extra.label.previousToken(viewMode: .sourceAccurate) {

                join(
                    77,
                    prev,
                    extra.label,
                    " ",
                    "Connect the next closure as } \(extra.label.text): {."
                )

            }

            join(
                77,
                extra.label,
                extra.colon,
                "",
                "Attach the colon to the closure label."
            )

            join(
                77,
                extra.colon,
                n.leftBrace,
                " ",
                "Place one space between the closure colon and brace."
            )

        } else if let macro = n.parent?.as(MacroExpansionExprSyntax.self),
                  macro.macroName.text == "Preview" {

            id = 94
            opening(n.leftBrace)

        } else if let macro = n.parent?.as(MacroExpansionDeclSyntax.self),
                  macro.macroName.text == "Preview" {

            id = 94
            opening(n.leftBrace)

        } else if let arg = n.parent?.as(LabeledExprSyntax.self) {

            owner = indent(line(arg))
            observe(60)

        }

        if let signature = n.signature {

            observe(76)
            let isEach = n.parent?.as(FunctionCallExprSyntax.self)?.shortName == "ForEach"

            if line(n.leftBrace) != line(signature.inKeyword) && !signature.hasLayoutComment {

                flag(
                    isEach ? 29 : 76,
                    signature.inKeyword,
                    "Keep the capture list and parameters together through in when the signature is simple.",
                    review: !isEach
                )

            }

        }

        if n.statements.isEmpty,
           let signature = n.signature {

            join(
                64,
                signature.inKeyword,
                n.rightBrace,
                " ",
                "Close this empty signed closure after in."
            )

            return

        }

        body(
            n.signature?.inKeyword ?? n.leftBrace,
            n.statements,
            n.rightBrace,
            owner: owner,
            rule: id,
            closure: true
        )

    }

}
