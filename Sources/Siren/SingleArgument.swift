import SwiftSyntax

extension Scanner {

    // Walk only the receiver. A multiline call inside an argument does not by
    // itself make the enclosing expression an independently wrapped chain.
    func independentChain(_ expression: ExprSyntax) -> Bool {

        var receiver = expression

        while true {

            if let call = receiver.as(FunctionCallExprSyntax.self) {
                receiver = call.calledExpression
            } else if let member = receiver.as(MemberAccessExprSyntax.self),
                      let base = member.base {

                if line(member.period) > end(base) {
                    return true
                }

                receiver = base

            } else if let optional = receiver.as(OptionalChainingExprSyntax.self) {
                receiver = optional.expression
            } else {
                return false
            }

        }

    }

    func recordDisconnectedCall(_ call: FunctionCallExprSyntax) {

        var root = call

        while let argument = root.enclosingArgument,
              let parent = argument.parent?.parent?.as(FunctionCallExprSyntax.self),
              parent.arguments.count == 1,
              !argument.hasLayoutComment,
              !independentChain(argument.expression),
              case .ordinary = layout(parent) {
            root = parent
        }

        disconnected[root.id, default: []].append(call)

    }

    func reportDisconnectedCalls() {

        // The visitor sees the outermost call first. Separate arguments of a
        // multi-argument call remain separate, even on the same source line.
        let groups = disconnected.values.sorted {
            $0[0].position.utf8Offset < $1[0].position.utf8Offset
        }

        for group in groups {

            guard let outer = group.first,
                  let left = outer.leftParen,
                  let right = outer.rightParen else { continue }

            let sites = group.map { call in

                let location = start(call.leftParen ?? left)

                return FindingSite(
                    line: location.line,
                    column: location.column,
                    name: call.shortName
                )

            }

            let names = sites.map { $0.name }.joined(separator: ", ")

            flag(
                57,
                left,
                "Connect each single argument to its parentheses in \(names). Preserve expanded inner argument lists.",
                through: line(right),
                sites: sites
            )

        }

    }

}
