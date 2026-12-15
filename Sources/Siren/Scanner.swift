import Foundation
import SwiftSyntax

final class Scanner: SyntaxVisitor {

    let path: String
    let bytes: [UInt8]
    let lines: [Substring]
    let locations: SourceLocationConverter
    var findings = [Finding]()
    var seen = Set<Finding>()
    var encountered = Set<Int>()
    var handledBlankRuns = Set<Int>()
    var protectedLines = Set<Int>()
    var blockComments = Set<Int>()
    var inlineParents = Set<SyntaxIdentifier>()
    var dateParents = Set<SyntaxIdentifier>()
    var disconnected = [SyntaxIdentifier: [FunctionCallExprSyntax]]()
    var ownerIndent = [Int: Int]()
    var hasSwiftUI = false

    init(_ path: String,
         _ source: String,
         _ tree: SourceFileSyntax) {

        self.path = path

        self.lines = source.split(
            omittingEmptySubsequences: false,
            whereSeparator: \.isNewline
        )

        self.bytes = Array(source.utf8)

        self.locations = SourceLocationConverter(
            fileName: path,
            tree: tree
        )

        self.hasSwiftUI = tree.statements.contains { $0.item.as(ImportDeclSyntax.self)?.path.trimmedDescription == "SwiftUI" }
        super.init(viewMode: .sourceAccurate)

    }

    private func protect(_ node: some SyntaxProtocol) {

        observe(99)

        if spans(node) {
            protectedLines.formUnion(line(node) ..< end(node))
        }

    }

    override func visit(_ n: StringLiteralExprSyntax) -> SyntaxVisitorContinueKind {

        protect(n)

        if n.segments.contains(where: { $0.is(ExpressionSegmentSyntax.self) }) && n.openingQuote.text == "\"" {
            observe(59)
        }

        return .skipChildren

    }

    override func visit(_ n: SimpleStringLiteralExprSyntax) -> SyntaxVisitorContinueKind {

        protect(n)
        return .skipChildren

    }

    override func visit(_ n: RegexLiteralExprSyntax) -> SyntaxVisitorContinueKind {

        protect(n)
        return .skipChildren

    }

    override func visit(_ n: ExpressionPatternSyntax) -> SyntaxVisitorContinueKind {

        observe(58)
        return .skipChildren

    }

    override func visit(_ n: CodeBlockSyntax) -> SyntaxVisitorContinueKind {

        block(n)
        return .visitChildren

    }

    override func visit(_ n: ClosureExprSyntax) -> SyntaxVisitorContinueKind {

        closure(n)
        return .visitChildren

    }

    override func visit(_ n: AccessorBlockSyntax) -> SyntaxVisitorContinueKind {

        accessor(n)
        return .visitChildren

    }

    override func visit(_ n: MemberBlockSyntax) -> SyntaxVisitorContinueKind {

        members(n)
        return .visitChildren

    }

    override func visit(_ n: GuardStmtSyntax) -> SyntaxVisitorContinueKind {

        guardStatement(n)
        return .visitChildren

    }

    override func visit(_ n: IfExprSyntax) -> SyntaxVisitorContinueKind {

        branches(n)
        return .visitChildren

    }

    override func visit(_ n: CatchClauseSyntax) -> SyntaxVisitorContinueKind {

        catchClause(n)
        return .visitChildren

    }

    override func visit(_ n: RepeatStmtSyntax) -> SyntaxVisitorContinueKind {

        repeatLoop(n)
        return .visitChildren

    }

    override func visit(_ n: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {

        call(n)
        return .visitChildren

    }

    override func visit(_ n: FunctionParameterClauseSyntax) -> SyntaxVisitorContinueKind {

        parameters(n)
        return .visitChildren

    }

    override func visit(_ n: EnumCaseParameterClauseSyntax) -> SyntaxVisitorContinueKind {

        payload(n)
        return .visitChildren

    }

    override func visit(_ n: FunctionTypeSyntax) -> SyntaxVisitorContinueKind {

        functionType(n)
        return .visitChildren

    }

    override func visit(_ n: AttributeSyntax) -> SyntaxVisitorContinueKind {

        builder(n)
        return .visitChildren

    }

    override func visit(_ n: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {

        member(n)
        return .visitChildren

    }

    override func visit(_ n: OptionalChainingExprSyntax) -> SyntaxVisitorContinueKind {

        optionalChain(n)
        return .visitChildren

    }

    override func visit(_ n: SwitchExprSyntax) -> SyntaxVisitorContinueKind {

        switchLayout(n)
        return .visitChildren

    }

    override func visit(_ n: ConditionElementListSyntax) -> SyntaxVisitorContinueKind {

        conditions(n)
        return .visitChildren

    }

    override func visit(_ n: SequenceExprSyntax) -> SyntaxVisitorContinueKind {

        operators(n)
        return .visitChildren

    }

    override func visit(_ n: ArrayExprSyntax) -> SyntaxVisitorContinueKind {

        array(n)
        return .visitChildren

    }

    override func visit(_ n: DictionaryExprSyntax) -> SyntaxVisitorContinueKind {

        dictionary(n)
        return .visitChildren

    }

    override func visit(_ n: TupleExprSyntax) -> SyntaxVisitorContinueKind {

        tuple(n)
        return .visitChildren

    }

    override func visit(_ n: IfConfigDeclSyntax) -> SyntaxVisitorContinueKind {

        directives(n)
        return .visitChildren

    }

    override func visit(_ n: GenericWhereClauseSyntax) -> SyntaxVisitorContinueKind {

        constraints(n)
        return .visitChildren

    }

    override func visit(_ n: InheritanceClauseSyntax) -> SyntaxVisitorContinueKind {

        conformances(n)
        return .visitChildren

    }

    override func visit(_ n: TypeAliasDeclSyntax) -> SyntaxVisitorContinueKind {

        alias(n)
        return .visitChildren

    }

    override func visit(_ n: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {

        macro(n)

        if n.macroName.text != "Preview" {

            protect(n)
            return .skipChildren

        }

        return .visitChildren

    }

    override func visit(_ n: MacroExpansionDeclSyntax) -> SyntaxVisitorContinueKind {

        macroDecl(n)

        if n.macroName.text != "Preview" {

            protect(n)
            return .skipChildren

        }

        return .visitChildren

    }

    override func visit(_ n: TokenSyntax) -> SyntaxVisitorContinueKind {

        token(n)
        return .visitChildren

    }

}
