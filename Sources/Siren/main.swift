import Foundation
import SwiftDiagnostics
import SwiftParser
import SwiftParserDiagnostics
import SwiftSyntax

// The scanner parses source as data. It never loads or builds a target.
func scan(_ path: String) throws -> FileReport {

    let source = try String(
        contentsOfFile: path,
        encoding: .utf8
    )

    let tree = Parser.parse(source: source)

    let scanner = Scanner(
        path,
        source,
        tree
    )

    if tree.hasError {

        let problems = ParseDiagnosticsGenerator.diagnostics(for: tree).filter {
            $0.diagMessage.severity == .error
        }

        let details = problems.prefix(5).map {

            let loc = scanner.locations.location(for: $0.position)
            return "\(path):\(loc.line):\(loc.column): \($0.message)"

        }.joined(separator: "\n")

        throw NSError(
            domain: "SwiftParser",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Could not parse \(path). Scan incomplete.\n\(details)"]
        )

    }

    scanner.walk(tree)
    scanner.reportDisconnectedCalls()
    scanner.fileLayout(tree)

    return FileReport(
        path: path,
        encountered: scanner.encountered.sorted(),
        findings: scanner.findings,
        lines: scanner.lines.count - (scanner.lines.last?.isEmpty == true ? 1 : 0)
    )

}

// SwiftPM packages the CLI scripts and data alongside this executable. The CLI
// calls back into the same binary with paths on stdin so large trees fit.
func runCLI() throws -> Int32 {

    guard let script = Bundle.module.url(
        forResource: "lint",
        withExtension: "py",
        subdirectory: "Resources"
    ),
          let executable = Bundle.main.executableURL else {

        throw NSError(
            domain: "Siren",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate Siren's CLI resources."]
        )

    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["python3", "-E", "-s", "-B", script.path, executable.path] + CommandLine.arguments.dropFirst()

    try process.run()
    process.waitUntilExit()

    return process.terminationStatus

}

do {

    if CommandLine.arguments.dropFirst().first == "--siren-scan" {

        let input = FileHandle.standardInput.readDataToEndOfFile()

        let paths = try JSONDecoder().decode([String].self, from: input)

        let reports = try paths.map(scan)
        FileHandle.standardOutput.write(try JSONEncoder().encode(reports))

    } else {
        exit(try runCLI())
    }

} catch {

    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(2)

}
