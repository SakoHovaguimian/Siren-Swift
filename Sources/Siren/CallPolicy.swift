import SwiftSyntax

extension FunctionCallExprSyntax {

    var memberName: MemberAccessExprSyntax? {
        calledExpression.as(MemberAccessExprSyntax.self)
    }

    var shortName: String {

        calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
            ?? memberName?.declName.baseName.text
            ?? calledExpression.as(GenericSpecializationExprSyntax.self)?.expression.trimmedDescription
            ?? ""

    }

    var receiver: String? {

        guard let base = memberName?.base,
              base.is(DeclReferenceExprSyntax.self) || base.is(MemberAccessExprSyntax.self) else { return nil }

        return base.as(DeclReferenceExprSyntax.self)?.baseName.text ?? base.as(MemberAccessExprSyntax.self)?.declName.baseName.text

    }

    var labels: [String] {
        arguments.map { $0.label?.text ?? "_" }
    }

    var enclosingArgument: LabeledExprSyntax? {
        parent?.as(LabeledExprSyntax.self)
    }

    var contextType: String? {

        if let name = receiver {
            return name
        }

        if let binding = parent?.as(InitializerClauseSyntax.self)?.parent?.as(PatternBindingSyntax.self) {
            return binding.typeAnnotation?.type.trimmedDescription
        }

        if let call = enclosingArgument?.parent?.parent?.as(FunctionCallExprSyntax.self) {

            switch (call.shortName, enclosingArgument?.label?.text) {
            case ("CGRect", "size"): return "CGSize"
            case ("CGRect", "origin"): return "CGPoint"
            case (_, "offset") where labels == ["width", "height"]: return "CGSize"
            case ("NSRange", "range"): return "NSRange"
            case ("font", _): return "Font"
            default: break
            }

        }

        let direct = parent?.is(ReturnStmtSyntax.self) == true ? parent?.parent : parent

        if let list = direct?.parent?.as(CodeBlockItemListSyntax.self),
           list.count == 1 || parent?.is(ReturnStmtSyntax.self) == true {

            if let property = list.parent?.as(AccessorBlockSyntax.self)?.parent?.as(PatternBindingSyntax.self) {
                return property.typeAnnotation?.type.trimmedDescription
            }

            if let function = list.parent?.as(CodeBlockSyntax.self)?.parent?.as(FunctionDeclSyntax.self) {
                return function.signature.returnClause?.type.trimmedDescription
            }

        }

        return nil

    }

    var geometryRule: Int? {

        guard arguments.count > 1 else { return nil }

        switch shortName == "init" ? contextType : shortName {
        case "CGSize": return 47
        case "CGPoint": return 48
        case "CGRect": return 49
        case "CGVector": return 50
        default: return nil
        }

    }

}

enum Layout {

    case singleLine(Int)
    case connected(Int)
    case vertical(Int)
    case uncertain(Int)
    case ordinary

}

// Match the known call form as well as the spelling. A selector on an unrelated
// receiver and a shorthand initializer with unknown semantics aren't equivalent.
private let inlineModifiers = [
    "frame": 13,
    "padding": 14,
    "runePadding": 15,
    "animation": 16,
    "fixedSize": 19,
    "focused": 20,
    "scrollPosition": 21
]
private let nestedModifiers = [
    "glassEffect": 23,
    "glassEffectID": 24,
    "glassEffectUnion": 25,
    "stroke": 26,
    "strokeBorder": 27,
    "safeAreaInset": 28
]
private let coding = [
    "encode": 32,
    "decode": 33,
    "encodeIfPresent": 34,
    "decodeIfPresent": 35,
    "encodeNil": 36,
    "decodeNil": 37,
    "encodeConditional": 38
]
private let compactValues: [String: (Int, [String])] = [
    "EdgeInsets": (51, ["top", "leading", "bottom", "trailing"]),
    "UIEdgeInsets": (52, ["top", "left", "bottom", "right"]),
    "NSRange": (53, ["location", "length"])
]

extension Scanner {

    func layout(_ c: FunctionCallExprSyntax) -> Layout {

        if let id = c.geometryRule {
            return .vertical(id)
        }

        let policy = callPolicy(c)

        // Keep compact outer arguments connected without flattening a nested point, size, rect or vector.
        if case .singleLine(let id) = policy,
           containsGeometry(c.arguments) {

            return .connected(id)

        }

        return policy

    }

    private func containsGeometry(_ node: some SyntaxProtocol) -> Bool {

        if node.is(ClosureExprSyntax.self) || node.is(StringLiteralExprSyntax.self) ||
            node.is(RegexLiteralExprSyntax.self) || node.is(MacroExpansionExprSyntax.self) {

            return false

        }

        if node.as(FunctionCallExprSyntax.self)?.geometryRule != nil {
            return true
        }

        return node.children(viewMode: .sourceAccurate).contains { containsGeometry($0) }

    }

    private func callPolicy(_ c: FunctionCallExprSyntax) -> Layout {

        let name = c.shortName, count = c.arguments.count, member = c.memberName != nil

        if member {

            if let id = inlineModifiers[name] {

                if name == "fixedSize" && count > 0 && c.labels != ["horizontal", "vertical"] {
                    return .ordinary
                }

                if name == "focused" && count > 1 && c.labels != ["_", "equals"] {
                    return .ordinary
                }

                if name == "scrollPosition" && count > 1 && c.labels.last != "anchor" {
                    return .ordinary
                }

                return .singleLine(id)

            }

            if let id = nestedModifiers[name] {

                if (id == 26 || id == 27) && count > 2 {
                    return .vertical(12)
                }

                return .connected(id)

            }

            if name == "transition" {
                return count > 1 ? .vertical(12) : .connected(18)
            }

            if name == "matchedGeometryEffect" && c.labels == ["id", "in"] {
                return .singleLine(22)
            }

            if let id = coding[name] {

                let receiver = (c.receiver ?? c.memberName?.base?.as(FunctionCallExprSyntax.self)?.shortName ?? "").lowercased()

                if c.labels.last == "forKey" || (name == "decode" && c.labels == ["_", "from"])
                    || (count <= 1 && ["container", "encoder", "decoder"].contains(where: { receiver.contains($0) })) {

                    return .singleLine(id)

                }

            }

            if name == "systemFont" && c.labels.first == "ofSize" {
                return .singleLine(39)
            }

            if name == "sfDisplay" && c.labels == ["size", "weight"] {
                return .singleLine(40)
            }

            if name == "grimoireSerif" && c.labels == ["size", "weight"] {
                return .singleLine(41)
            }

            if name == "rounded",
               c.labels == ["size", "weight"],
               let custom = c.ancestor(FunctionCallExprSyntax.self),
               custom.shortName == "custom",
               custom.ancestor(FunctionCallExprSyntax.self)?.shortName == "runeFont" {

                return .singleLine(42)

            }

            if name == "system" || name == "custom" {

                let type = c.contextType

                let font = type == "Font" || type == "SwiftUI.Font" || (c.memberName?.base == nil &&
                    c.enclosingArgument?.label?.text == "font")

                if name == "system" && font {
                    return .singleLine(45)
                }

                if name == "custom" && font && (c.labels.contains("size") || c.labels.contains("fixedSize")) {
                    return .singleLine(46)
                }

            }

        }

        if name == "withAnimation" && (!member || c.receiver == "SwiftUI") {
            return .singleLine(17)
        }

        if name == "ForEach" && (!member || c.receiver == "SwiftUI") {
            return .connected(29)
        }

        if ["min", "max"].contains(name) && (!member || c.receiver == "Swift") && count == 2 {
            return .connected(name == "min" ? 30 : 31)
        }

        if name == "Text" {

            let words = Set(c.arguments.tokens(viewMode: .sourceAccurate).map(\.text))
            let date = !words.isDisjoint(with: ["Date", "date", "dateTime", "relative", "dateByAdding", "relativeDateStringWithOverride", "calendarDayRelativeString", "dateStyle", "timeStyle"])
            let number = c.labels == ["_", "format"] && !words.isDisjoint(with: ["number", "currency", "percent"])

            if date || number {

                if !words.isDisjoint(with: ["?", "if", "switch", "\"\"\"", "{"]) {
                    return .uncertain(date ? 54 : 56)
                }

                return .singleLine(date ? 54 : 56)

            }

        }

        let type = name == "init" ? c.contextType : name

        if type == "UIFont" {

            if c.labels == ["name", "size"] {
                return .singleLine(43)
            }

            if c.labels == ["descriptor", "size"] {
                return .singleLine(44)
            }

        }

        if type == "RNContentInset" || (name == "init" && ["backgroundCardInset", "contentCardInset"].contains(c.enclosingArgument?.label?.text ?? "")) {

            if c.labels == ["top", "left", "bottom", "right"] {
                return c.arguments.contains(where: { containsCall($0.expression) }) ? .vertical(104) : .singleLine(104)
            }

        }

        if let type,
           let (id, labels) = compactValues[type],
           c.labels == labels {

            return .singleLine(id)

        }

        if name == "init" && type == nil && count >= 2,
           let id = compactValues.values.first(where: { $0.1 == c.labels })?.0 {

            return .uncertain(id)

        }

        return .ordinary

    }

    func containsCall(_ node: some SyntaxProtocol) -> Bool {

        if node.is(FunctionCallExprSyntax.self) {
            return true
        }

        if node.is(StringLiteralExprSyntax.self) {
            return false
        }

        return node.children(viewMode: .sourceAccurate).contains { containsCall($0) }

    }

    // Stop at a closure. Inline animation configuration doesn't affect code in its action.
    func coveredByParent(_ c: FunctionCallExprSyntax) -> Bool {

        var parent = c.parent

        while let p = parent {

            if p.is(ClosureExprSyntax.self) || p.is(CodeBlockItemSyntax.self) {
                break
            }

            if inlineParents.contains(p.id) {

                if dateParents.contains(p.id) && c.shortName == "dateByAdding" {

                    observe(55)

                    if let l = c.leftParen,
                       let r = c.rightParen,
                       line(l) != line(r),
                       !c.arguments.hasLayoutComment {

                        flag(
                            55,
                            l,
                            "Keep this date addition inline inside the date label.",
                            through: end(r)
                        )

                    }

                }

                return true

            }

            parent = p.parent

        }

        return false

    }

}
