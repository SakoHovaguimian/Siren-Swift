import SwiftSyntax

private let wrappers: Set<String> = [
    "Published",
    "State",
    "StateObject",
    "Binding",
    "Environment",
    "AppStorage",
    "ObservedObject",
    "FocusState",
    "Namespace",
    "EnvironmentObject",
    "LazyInjected",
    "Bindable",
    "UIApplicationDelegateAdaptor",
    "SceneStorage",
    "ScaledMetric",
    "GestureState",
    "Query"
]

extension Scanner {

    private func wrapper(_ decl: DeclSyntax) -> String? {

        guard let variable = decl.as(VariableDeclSyntax.self) else { return nil }

        for attribute in variable.attributes {

            if let name = attribute.as(AttributeSyntax.self)?.attributeName.trimmedDescription,
               wrappers.contains(name) {

                return name

            }

        }

        return nil

    }

    // Ordinary storage and protocol requirements have no forced internal grouping.
    private func separate(_ decl: DeclSyntax) -> Bool {

        if let v = decl.as(VariableDeclSyntax.self) {

            return v.bindings.contains { binding in

                guard let block = binding.accessorBlock else { return false }

                if block.accessors.is(CodeBlockItemListSyntax.self) {
                    return true
                }

                return block.accessors.as(AccessorDeclListSyntax.self)?.contains { $0.body != nil } == true

            }

        }

        if let f = decl.as(FunctionDeclSyntax.self) {
            return f.body != nil
        }

        if let i = decl.as(InitializerDeclSyntax.self) {
            return i.body != nil
        }

        return decl.is(DeinitializerDeclSyntax.self) || decl.is(StructDeclSyntax.self) ||
            decl.is(ClassDeclSyntax.self) || decl.is(EnumDeclSyntax.self) || decl.is(ActorDeclSyntax.self) ||
            decl.is(ProtocolDeclSyntax.self) || decl.is(ExtensionDeclSyntax.self) || decl.is(SubscriptDeclSyntax.self)

    }

    private func singleLineStub(_ decl: DeclSyntax) -> Bool {

        guard let function = decl.as(FunctionDeclSyntax.self),
              let body = function.body else { return false }

        return !spans(function) && body.statements.isEmpty && !body.hasLayoutComment

    }

    private func propertyName(_ decl: DeclSyntax) -> String? {

        guard let property = decl.as(VariableDeclSyntax.self),
              property.bindingSpecifier.text == "var",
              property.bindings.count == 1 else { return nil }

        return property.bindings.first?.pattern.as(IdentifierPatternSyntax.self)?.identifier.text

    }

    func members(_ n: MemberBlockSyntax) {

        opening(n.leftBrace)

        guard let first = n.members.first,
              let last = n.members.last else {

            empty(
                n.leftBrace,
                n.rightBrace
            )

            return

        }

        let base = n.parent.map { indent(line($0)) } ?? indent(line(n.leftBrace))

        spacing(
            67,
            n.leftBrace,
            first,
            blank: true,
            "after the type or extension opens"
        )

        spacing(
            67,
            last,
            n.rightBrace,
            blank: true,
            "before the type or extension closes"
        )

        aligned(
            n.rightBrace,
            base,
            "the type's closing brace",
            rule: 103
        )

        for item in n.members where !item.decl.is(IfConfigDeclSyntax.self) {

            if firstOnLine(item) && indent(line(item)) != base + 4 {
                ownerIndent[line(item)] = base + 4
            }

            aligned(
                item,
                base + 4,
                "this member"
            )

        }

        for (a, b) in zip(
            n.members,
            n.members.dropFirst()
        ) {

            if a.decl.is(IfConfigDeclSyntax.self) || b.decl.is(IfConfigDeclSyntax.self) {
                continue
            }

            let left = wrapper(a.decl), right = wrapper(b.decl)

            if left != nil || right != nil {

                observe(74)

                if left == "Published",
                   right == nil,
                   let name = propertyName(a.decl),
                   propertyName(b.decl) == name + "Publisher" {

                    spacing(
                        74,
                        a,
                        b,
                        blank: false,
                        "between @Published \(name) and \(name)Publisher"
                    )

                } else if spans(a) || spans(b) {

                    spacing(
                        74,
                        a,
                        b,
                        blank: true,
                        "beside a multiline member"
                    )

                } else if let left,
                          let right,
                          Set([left, right]) == Set(["State", "StateObject"]) {

                    continue

                } else if let name = left,
                          name == right {

                    spacing(
                        74,
                        a,
                        b,
                        blank: false,
                        "between consecutive @\(name) declarations"
                    )

                } else {

                    spacing(
                        74,
                        a,
                        b,
                        blank: true,
                        "between wrapper groups or member sections"
                    )

                }

            } else if separate(a.decl) || separate(b.decl) {

                if singleLineStub(a.decl) && singleLineStub(b.decl) {
                    continue
                }

                spacing(
                    68,
                    a,
                    b,
                    blank: true,
                    "between distinct member blocks"
                )

            }

        }

    }

    func inputs(_ id: Int,
                _ left: TokenSyntax,
                _ params: [Syntax],
                _ right: TokenSyntax) {

        observe(id)

        guard let first = params.first,
              let last = params.last else { return }

        if params.count >= 3 || line(left) != line(right) {

            let column = start(left).column + 1
            var valid = line(first) == line(left)

            for (prior, current) in zip(
                params,
                params.dropFirst()
            ) {

                if line(current) <= end(prior) || start(current).column != column {
                    valid = false
                }

            }

            if !valid && !left.trailingTrivia.contains(where: \.isComment) {

                flag(
                    id,
                    left,
                    "Keep the first parameter beside ( and align each later parameter on a new line at column \(column).",
                    through: line(right)
                )

            }

        }

        observe(id == 78 ? 78 : 71)

        if line(right) != end(last) && gap(
            last,
            right
        ).allSatisfy(\.isWhitespace) {

            flag(
                id == 78 ? 78 : 71,
                right,
                "Close the declaration on the last parameter line."
            )

        }

    }

    func parameters(_ n: FunctionParameterClauseSyntax) {

        inputs(
            70,
            n.leftParen,
            n.parameters.map { Syntax($0) },
            n.rightParen
        )

        let last: Syntax?

        if let signature = n.parent?.as(FunctionSignatureSyntax.self) {
            last = Syntax(signature)
        } else if let sub = n.parent?.as(SubscriptDeclSyntax.self) {
            last = Syntax(sub.returnClause)
        } else {
            last = nil
        }

        if let last,
           end(last) != line(n.rightParen),
           let tail = last.lastToken(viewMode: .sourceAccurate),
           !gap(
               n.rightParen,
               tail
           ).contains("//") && !gap(
               n.rightParen,
               tail
           ).contains("/*") {

            flag(
                71,
                n.rightParen,
                "Keep effects and the result type on the final parameter line.",
                through: end(last)
            )

        }

    }

    func payload(_ n: EnumCaseParameterClauseSyntax) {

        inputs(
            78,
            n.leftParen,
            n.parameters.map { Syntax($0) },
            n.rightParen
        )

    }

    func functionType(_ n: FunctionTypeSyntax) {

        if !n.parameters.isEmpty {
            return
        }

        observe(73)

        if n.returnClause.type.as(TupleTypeSyntax.self)?.elements.isEmpty == true {

            flag(
                73,
                n.returnClause.type,
                "Spell the empty result of this no-argument closure as Void. Keep its attributes and effects."
            )

        }

    }

    func builder(_ n: AttributeSyntax) {

        let name = n.attributeName.trimmedDescription.split(separator: ".").last

        if name == "ViewBuilder" {

            flag(
                75,
                n,
                "Use @ContentBuilder for the project builder convention."
            )

        } else if name == "ContentBuilder",
                  let next = n.lastToken(viewMode: .sourceAccurate)?.nextToken(viewMode: .sourceAccurate) {

            observe(75)

            if n.parent?.parent?.is(FunctionParameterSyntax.self) == true {

                if line(next) != end(n) {

                    flag(
                        75,
                        n,
                        "Place @ContentBuilder with its parameter."
                    )

                }

            } else if line(next) == end(n) {

                flag(
                    75,
                    n,
                    "Put @ContentBuilder on its own line above the helper."
                )

            }

        }

    }

    func constraints(_ n: GenericWhereClauseSyntax) {

        observe(72)

        if spans(n) {

            flag(
                72,
                n,
                "Review wrapping and alignment of the where constraints.",
                review: true
            )

        }

    }

    func conformances(_ n: InheritanceClauseSyntax) {

        observe(79)

        let types = n.inheritedTypes

        guard types.count > 1,
              let first = types.first,
              let header = n.colon.previousToken(viewMode: .sourceAccurate) else { return }

        join(
            79,
            header,
            n.colon,
            "",
            "Attach the inheritance colon to the declaration."
        )

        join(
            79,
            n.colon,
            first,
            " ",
            "Keep the first inherited type on the declaration line with one space after the colon."
        )

        let column = start(first).column

        for (previous, current) in zip(
            types,
            types.dropFirst()
        ) {

            guard line(current) <= end(previous) || start(current).column != column else { continue }

            flag(
                79,
                n,
                "Keep the first inherited type beside the declaration and align each later type on a new line under the first. Preserve the order."
            )

            break

        }

    }

    func alias(_ n: TypeAliasDeclSyntax) {

        observe(79)

        if spans(n.initializer) {

            flag(
                79,
                n,
                "Review whether the alias can fit together or needs aligned continuations.",
                review: true
            )

        }

    }

}
