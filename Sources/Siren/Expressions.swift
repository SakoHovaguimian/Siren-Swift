import SwiftSyntax

// SwiftSyntax is intentionally type-free. Only recognized view chains get
// mandatory modifier breaks. Unknown chains retain their choice of wrap point.
private let viewModifiers: Set<String> = [
    "frame",
    "padding",
    "animation",
    "transition",
    "fixedSize",
    "focused",
    "scrollPosition",
    "matchedGeometryEffect",
    "glassEffect",
    "glassEffectID",
    "glassEffectUnion",
    "stroke",
    "strokeBorder",
    "safeAreaInset",
    "safeAreaPadding",
    "withMockServices",
    "withDevSettingsOverlay",
    "navigationBarBackButtonHidden",
    "foregroundStyle",
    "foregroundColor",
    "scaledToFit",
    "scaledToFill",
    "fill",
    "onChange",
    "background",
    "opacity",
    "multilineTextAlignment",
    "grBorder",
    "overlay",
    "onFirstAppear",
    "task",
    "scaleEffect",
    "aspectRatio",
    "keyboardType",
    "ignoresSafeArea",
    "font",
    "contentTransition",
    "clipShape",
    "scrollBounceBehavior",
    "resizable",
    "onAppear",
    "contentShape",
    "toolbarVisibility",
    "toolbarBackgroundVisibility",
    "tag",
    "tabFlowContentSpacing",
    "preferredColorScheme",
    "onSubmit",
    "id",
    "grTextFieldStyle",
    "fontWeight",
    "disabled",
    "asAnyView",
    "allowsHitTesting",
    "tint",
    "textInputAutocapitalization",
    "textContentType",
    "appPrefersColorScheme",
    "lineLimit",
    "compositingGroup",
    "submitLabel",
    "scrollIndicators",
    "onTapGesture",
    "onDisappear",
    "grBlurReplace",
    "geometryGroup",
    "fullScreenCover",
    "formStyle",
    "environmentObject",
    "emptyStateOverlay",
    "clipped",
    "autocorrectionDisabled",
    "accessibilityElement",
    "accessibilityAddTraits",
    "zIndex",
    "navigationTitle",
    "sheet",
    "toolbar",
    "bold",
    "italic",
    "shadow",
    "cornerRadius",
    "onReceive",
    "mask",
    "alignmentGuide",
    "onLongPressGesture",
    "overlayPreferenceValue",
    "buttonStyle",
    "accessibilityLabel",
    "position",
    "rotationEffect",
    "blur",
    "gesture",
    "scrollContentBackground",
    "scrollDisabled",
    "colorScheme",
    "environment",
    "offset",
    "onOpenURL",
    "onGeometryChange",
    "onSceneActiveInstall",
    "modifier",
    "customSafeAreaPadding",
    "datePickerStyle",
    "simultaneousGesture",
    "scrollTargetLayout",
    "scrollTargetBehavior",
    "restrictCapture",
    "monospacedDigit",
    "keyframeAnimator",
    "frameInfinity",
    "fontDesign",
    "disableAutocorrection",
    "containerRelativeFrame",
    "border",
    "accessibilityHidden",
    "if",
    "minimumScaleFactor",
    "textSelection",
    "withSheetDestination",
    "withNavigationDestination",
    "withFullScreenCover",
    "underline"
]

private func isModifierName(_ name: String) -> Bool {
    viewModifiers.contains(name) || name.hasPrefix("rune")
}

// Recognize explicit section headings. An ordinary comment can belong to
// the following modifier and must not be detached by a spacing error.
private let modifierHeadings: Set<String> = [
    "// Lifecycle",
    "// OnChange",
    "// Deeplinks",
    "// Tap",
    "// Full Screen Cover",
    "// Animation",
    "// Animations",
    "// Done Button",
    "// Window Overlays"
]

extension Scanner {

    private func isViewModifier(_ member: MemberAccessExprSyntax) -> Bool {

        let name = member.declName.baseName.text

        guard hasSwiftUI,
              isModifierName(name),
              member.parent?.as(FunctionCallExprSyntax.self)?.calledExpression.id == member.id,
              let base = member.base,
              let token = base.lastToken(viewMode: .sourceAccurate),
              !["style", "theme", "shared", "palette", "self", "super"].contains(token.text) else { return false }

        return !(["opacity", "scaleEffect", "animation", "offset", "stroke", "fill"].contains(name)
            && base.firstToken(viewMode: .sourceAccurate)?.text == ".")

    }

    // Only the original view sets the indentation. Unwrap the receiver chain
    // without descending into modifier arguments, closures or nested views.
    private func modifierIndent(for receiver: ExprSyntax) -> Int {

        var view = receiver

        while let previous = view.as(FunctionCallExprSyntax.self)?.memberName,
              isViewModifier(previous),
              let base = previous.base {
            view = base
        }

        if spans(view),
           let last = view.lastToken(viewMode: .sourceAccurate),
           last.tokenKind == .rightParen || last.tokenKind == .rightBrace {

            return indent(line(last))

        }

        return indent(line(view)) + 4

    }

    func member(_ n: MemberAccessExprSyntax) {

        let dot = n.period
        let name = n.declName.baseName.text

        join(
            101,
            dot,
            n.declName,
            "",
            "Attach the member name \(name) to its dot."
        )

        guard let base = n.base,
              let token = base.lastToken(viewMode: .sourceAccurate) else { return }

        let wrapped = end(base) < line(dot)
        let optional = base.is(OptionalChainingExprSyntax.self)

        if isViewModifier(n),
           let c = n.parent?.as(FunctionCallExprSyntax.self) {

            if coveredByParent(c) {
                return
            }

            if !wrapped {

                let nextMember = c.parent?.as(MemberAccessExprSyntax.self)
                let nextModifier = nextMember.map { isModifierName($0.declName.baseName.text) } ?? false
                let prevMember = base.as(FunctionCallExprSyntax.self)?.memberName
                let previousModifier = prevMember.map { isModifierName($0.declName.baseName.text) } ?? false

                // A single short expression may stay inline. A second modifier
                // makes the chain explicit. Exclude configuration and color values.
                if !nextModifier && !previousModifier && !spans(base) && !spans(c) {
                    return
                }

            }

            let expected = modifierIndent(for: base)
            observe(80)
            observe(106)

            if !wrapped {

                if gap(
                    token,
                    dot
                ).allSatisfy(\.isWhitespace) {

                    flag(
                        80,
                        dot,
                        "Start .\(name) on its own line with \(expected) leading spaces to match the chain."
                    )

                }

            } else {

                aligned(
                    dot,
                    expected,
                    "the modifier .\(name)",
                    rule: 80
                )

                modifierSpacing(
                    token,
                    dot
                )

            }

        } else if wrapped {

            let id = optional ? 81 : 80
            observe(id)

            if optional {

                aligned(
                    dot,
                    indent(line(base)) + 4,
                    "this optional-chain continuation",
                    rule: id
                )

            } else if let prior = base.as(FunctionCallExprSyntax.self)?.memberName ?? base.as(MemberAccessExprSyntax.self),
                      let receiver = prior.base,
                      end(receiver) < line(prior.period) {

                aligned(
                    dot,
                    indent(line(prior.period)),
                    "the continuation dot",
                    rule: id
                )

            }

        }

    }

    func modifierSpacing(_ prior: TokenSyntax,
                         _ dot: TokenSyntax) {

        let a = end(prior), b = line(dot)

        guard b > a + 1 else { return }

        let content = (a + 1..<b).filter { !blank($0) }

        if content.isEmpty {

            flag(
                106,
                dot,
                "Remove the blank line before this modifier. Only a section heading separates modifiers."
            )

            handledBlankRuns.insert(a + 1)

        } else if let first = content.first,
                  content.count == 1,
                  modifierHeadings.contains(stripped(first)) || stripped(first).hasPrefix("// MARK:") {

            if first != a + 2 || first != b - 2 {

                emit(
                    106,
                    first,
                    indent(first) + 1,
                    "Leave one blank line above and below this modifier heading.",
                    through: b
                )

                if first > a + 2 {
                    handledBlankRuns.insert(a + 1)
                }

                if first < b - 2 {
                    handledBlankRuns.insert(first + 1)
                }

            }

        } else if content.first != a + 2 || content.last != b - 2 {

            flag(
                65,
                dot,
                "Check whether this comment marks a modifier section or describes one modifier.",
                review: true
            )

        }

    }

    func optionalChain(_ n: OptionalChainingExprSyntax) {

        join(
            81,
            n.expression,
            n.questionMark,
            "",
            "Attach the optional-chain question mark to its receiver."
        )

    }

    func conditions(_ n: ConditionElementListSyntax) {

        guard n.count > 1,
              let first = n.first else { return }

        observe(83)
        var checkAlignment = true

        if let branch = n.parent?.as(IfExprSyntax.self),
           let prior = branch.parent?.as(IfExprSyntax.self),
           let keyword = prior.elseKeyword,
           gap(
               prior.body.rightBrace,
               keyword
           ).allSatisfy(\.isWhitespace),
           gap(
               keyword,
               branch.ifKeyword
           ).allSatisfy(\.isWhitespace),
           (gap(
               prior.body.rightBrace,
               keyword
           ) != " " || gap(
               keyword,
               branch.ifKeyword
           ) != " ") {

            // Rule 08 gives the target position after the join.
            checkAlignment = false

        }

        for (prev, cond) in zip(
            n,
            n.dropFirst()
        ) {

            if line(cond) == end(prev) {

                flag(
                    83,
                    cond,
                    "Start this condition on a new line aligned under the first condition."
                )

            } else if checkAlignment && start(cond).column != start(first).column {

                flag(
                    83,
                    cond,
                    "Align the wrapped condition under the first at column \(start(first).column)."
                )

            }

        }

    }

    func operators(_ n: SequenceExprSyntax) {

        let entries = Array(n.elements)
        var logicalColumn: Int?

        for (i, expr) in entries.enumerated() where i > 0 && i + 1 < entries.count {

            if let ternary = expr.as(UnresolvedTernaryExprSyntax.self) {

                observe(82)
                let q = ternary.questionMark, colon = ternary.colon

                if line(q) != end(entries[i - 1]) || line(q) != line(colon) || line(colon) != line(entries[i + 1]) {

                    let nested = entries[..<i].contains { $0.is(UnresolvedTernaryExprSyntax.self) } ||
                        n.ancestor(UnresolvedTernaryExprSyntax.self) != nil ||
                        n.ancestor(SequenceExprSyntax.self)?.elements.contains { $0.is(UnresolvedTernaryExprSyntax.self) } == true

                    let aligned = firstOnLine(q) && firstOnLine(colon) && start(q).column == start(colon).column
                    let expected = indent(line(n)) + 4

                    if (!aligned || (!nested && indent(line(q)) != expected)) && !n.hasLayoutComment {

                        let target = nested ? "in the same column" : "in column \(expected + 1)"

                        flag(
                            82,
                            q,
                            "Start the two branch lines with ? and : \(target). A simple ternary may stay inline.",
                            through: line(colon)
                        )

                    } else if n.hasLayoutComment || (!nested && !spans(ternary.thenExpression) && !spans(entries[i + 1])) {

                        flag(
                            82,
                            q,
                            "Consider an inline ternary for simple branches. Keep complex alternatives and comments readable.",
                            through: line(colon),
                            review: true
                        )

                    }

                }

            }

            guard let op = expr.as(BinaryOperatorExprSyntax.self)?.operator else { continue }

            let before = entries[i - 1], after = entries[i + 1]
            let wrapped = line(op) > end(before) || line(after) > line(op)

            if op.text == "??" {

                observe(85)

                if wrapped && (!firstOnLine(op) || line(after) != line(op) || indent(line(op)) != indent(line(n)) + 4) {

                    flag(
                        85,
                        op,
                        "Lead the continuation with ?? one level in and place the fallback beside it."
                    )

                }

            } else if op.text == "&&" || op.text == "||" {

                observe(84)

                if wrapped {

                    if !firstOnLine(op) || line(after) != line(op) || (logicalColumn != nil && logicalColumn != start(op).column) {

                        flag(
                            84,
                            op,
                            "Review the alignment of this wrapped Boolean expression.",
                            review: true
                        )

                    }

                    logicalColumn = start(op).column

                }

            }

        }

    }

    func array(_ n: ArrayExprSyntax) {

        trailingComma(n.elements.last?.trailingComma)

        collection(
            n.leftSquare,
            n.elements.map { Syntax($0) },
            n.rightSquare
        )

    }

    func dictionary(_ n: DictionaryExprSyntax) {

        guard let elements = n.content.as(DictionaryElementListSyntax.self) else { return }

        trailingComma(elements.last?.trailingComma)

        collection(
            n.leftSquare,
            elements.map { Syntax($0) },
            n.rightSquare
        )

    }

    func collection(_ left: TokenSyntax,
                    _ entries: [Syntax],
                    _ right: TokenSyntax) {

        observe(90)

        guard !entries.isEmpty && line(left) != line(right) else { return }

        var last = line(left)
        let base = indent(last)

        for item in entries {

            if line(item) <= last || start(item).column != base + 5 {

                flag(
                    90,
                    left,
                    "Put each item on its own line at \(base + 4) spaces. Align ] at \(base) spaces.",
                    through: end(right)
                )

                return

            }

            last = end(item)

        }

        if line(right) <= last || start(right).column != base + 1 {

            flag(
                90,
                right,
                "Close the collection on a separate line at \(base) spaces."
            )

        }

    }

    func tuple(_ n: TupleExprSyntax) {

        guard n.elements.count > 1 else { return }

        observe(91)

        if spans(n) {

            let columns = Set(n.elements.map { start($0).column })

            if columns.count > 1 || start(n.rightParen).column != indent(line(n)) + 1 {

                flag(
                    91,
                    n,
                    "Review the tuple indentation and closing delimiter. Tuple arity alone does not force a wrap.",
                    review: true
                )

            }

        }

    }

}
