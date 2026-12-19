import SwiftSyntax

extension Scanner {

    func directGetterGuard(_ guardNode: GuardStmtSyntax) -> Bool {

        let block = guardNode.parent?.parent?.parent

        return block?.is(AccessorBlockSyntax.self) == true ||
            block?.parent?.as(AccessorDeclSyntax.self)?.accessorSpecifier.text == "get"

    }

    // A bare use of the freshly declared name establishes the relationship.
    // No type inference, matching by prefix or exception for cancellation checks.
    func pairedGuard(_ before: CodeBlockItemSyntax,
                     _ after: CodeBlockItemSyntax) -> Bool {

        guard let decl = before.item.as(VariableDeclSyntax.self),
              decl.bindingSpecifier.text == "let",
              decl.bindings.count == 1,
              let binding = decl.bindings.first,
              binding.initializer != nil,
              let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text,
              let g = after.item.as(GuardStmtSyntax.self),
              g.conditions.count == 1,
              let first = g.conditions.first,
              case .expression(let condition) = first.condition,
              condition.as(DeclReferenceExprSyntax.self)?.baseName.text == name else { return false }

        return true

    }

    // A single physical line may already require a multiline layout. Respect
    // compact configuration exceptions, literal contents and opaque macros.
    func requiresExpansion(_ node: Syntax) -> Bool {

        if node.is(TokenSyntax.self) || node.is(StringLiteralExprSyntax.self) ||
            node.is(RegexLiteralExprSyntax.self) || node.is(MacroExpansionExprSyntax.self) ||
            node.is(MacroExpansionDeclSyntax.self) || node.is(ExpressionPatternSyntax.self) {

            return false

        }

        if let conditions = node.as(ConditionElementListSyntax.self),
           conditions.count > 1 {

            return true

        }

        if let branch = node.as(IfExprSyntax.self),
           !branch.body.statements.isEmpty {

            return true

        }

        if let body = node.as(CodeBlockSyntax.self),
           !body.statements.isEmpty,
           let p = body.parent,
           p.is(WhileStmtSyntax.self) || p.is(RepeatStmtSyntax.self) ||
               p.is(ForStmtSyntax.self) || p.is(IfExprSyntax.self) {

            return true

        }

        if let c = node.as(FunctionCallExprSyntax.self) {

            switch layout(c) {
            case .vertical: return true
            case .ordinary where c.arguments.count > 1: return true

            case .singleLine,
                    .uncertain:

                return c.trailingClosure.map { requiresExpansion(Syntax($0)) } == true ||
                    c.additionalTrailingClosures.contains { requiresExpansion(Syntax($0.closure)) }

            default: break
            }

        }

        return node.children(viewMode: .sourceAccurate).contains { requiresExpansion($0) }

    }

    // Project only mandatory layout changes. Never guess an agent's decision
    // about wrapping a ternary, extracting a computation or moving a comment.
    func willWrap(_ item: CodeBlockItemSyntax) -> Bool {

        if let g = item.item.as(GuardStmtSyntax.self) {

            guard g.body.statements.count == 1,
                  let exit = g.body.statements.first,
                  simpleExit(exit),
                  !spans(exit),
                  !g.body.hasLayoutComment else { return true }

            if directGetterGuard(g) && spans(g.body) {
                return true
            }

            return end(g.conditions) > line(g.guardKeyword) || requiresExpansion(Syntax(g.conditions))

        }

        return spans(item) || requiresExpansion(Syntax(item))

    }

}
