<p align="center">
  <img src="Assets/Siren.png" width="168" alt="A gold alarm beacon with a siren’s profile and a wave cut into its silhouette">
</p>

<h1 align="center">Siren Swift</h1>

<p align="center">A read-only Swift linter for people and coding agents.</p>

For TypeScript and JavaScript, use [Siren TypeScript](https://github.com/SakoHovaguimian/Siren-TypeScript).

Run `siren` from a project root. Each violation names the file, line, rule and change to make. Fix the code and run the same command again. Reviews flag decisions that need a reader’s judgment and never fail the scan.

Siren parses source with SwiftSyntax. It checks [108 formatting rules](Sources/Siren/Resources/rules.json) without building your app or editing your files.

Open [the Swift rule guide](docs/index.html) in a browser to compare at least three examples per rule. Scroll through the snippets and diagnostics, or search for a specific case such as `wrapped predicate`. Each example has a direct link. The guide works offline without a scan.

## Two rules in one view

**Before**

```swift
List(self.viewModel.visibleHarbors) { harbor in

    LabeledContent(harbor.name, value: harbor.availability)

}
    .navigationTitle("Harbors")
```

**After**

```swift
List(self.viewModel.visibleHarbors) { harbor in

    LabeledContent(
        harbor.name,
        value: harbor.availability
    )

}
.navigationTitle("Harbors")
```

**Rule 12** gives each argument its own line, so the name and availability are easy to compare. A trailing closure doesn’t count as a parenthesized argument. The `List` still fits on one line.

**Rule 80** aligns the modifier with the closing brace. You can see which view owns the title even when the list spans a page. Modifiers on a single-line view move in one level. Compact exceptions such as `.frame` stay together.

```swift
Text(harbor.name)
    .font(.headline)
    .frame(maxWidth: .infinity, alignment: .leading)
```

Siren found both issues in the original view. The revised view passes.

![Terminal output with the two findings for LabeledContent and navigationTitle](Assets/Terminal.png)

## Multiple conditions

[Rule 83](docs/index.html#rule-83) requires one condition per line whenever an `if`, `else if`, `guard` or `while` has two or more comma-separated conditions. Align every continuation under the first condition, even when all the checks would fit on one line.

```swift
if let harbor,
   harbor.openSlips > 0 {

    reserve(harbor)

}
```

Rule 08 adds a blank line inside each brace of a wrapped `if` or `else if`. Rule 06 keeps a simple guard exit on the `else` line.

```swift
guard let harbor,
      harbor.openSlips > 0 else { return }
```

Commas inside a call or tuple belong to that expression. A single Boolean expression joined with `&&` or `||` falls under Rule 84.

## Geometry and conformances

In Siren Swift 1.0.3, [Rules 47–50](docs/index.html#rule-47) apply the standard multiline argument layout to `CGSize`, `CGPoint`, `CGRect` and `CGVector`. Expand nested initializers and shorthand calls the same way.

```swift
let bounds = CGRect(
    origin: .zero,
    size: CGSize(
        width: 80,
        height: 40
    )
)
```

[Rule 79](docs/index.html#rule-79) keeps the first inherited type on the declaration line. Align each additional type under the first, preserving order and attributes.

```swift
nonisolated public struct RNCreditCardExpirationFormatStyle: FormatStyle,
                                                             ParseableFormatStyle {
```

## Install the command

Use macOS 13 or later with Swift and Python 3.9 or later on your path. Siren Swift 1.0.3 was verified with Swift 6.4. The first build downloads SwiftSyntax. Subsequent scans run locally.

```sh
git clone --branch 1.0.3 https://github.com/SakoHovaguimian/Siren-Swift.git
cd Siren-Swift
swift build -c release --product siren
mkdir -p "$HOME/.local/bin"
ln -s "$PWD/.build/release/siren" "$HOME/.local/bin/siren"
export PATH="$HOME/.local/bin:$PATH"
siren --version
```

Keep the checkout and its build directory together. The executable loads a resource bundle next to it. If needed, add the `export` line to your shell profile.

### Pin the tool to a project

For an Xcode project, save this manifest as `Tools/Package.swift`. This keeps the linter separate from the app’s targets. An existing Swift package can also add the dependency to its own manifest.

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LintTools",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(
            url: "https://github.com/SakoHovaguimian/Siren-Swift.git",
            exact: "1.0.3"
        )
    ]
)
```

Run the pinned version from the project root, even on a machine without a global install.

```sh
swift run --package-path Tools -q -c release siren --root "$PWD"
```

Keep `Tools/Package.resolved` in version control to reproduce the same dependency versions. If the dependency is in your root manifest, use `swift run -q -c release siren`.

## Everyday commands

| Command | Result |
|---|---|
| `siren` | Scan the current directory and group review notes by rule |
| `siren --reviews` | Include the location and suggestion for each review |
| `siren --rule 12,80` | Focus on argument layout and modifier chains |
| `siren --file Sources/HarborBoard.swift` | Check one file or directory |
| `siren --scope tests` | Check test sources only |
| `siren --format summary` | Count findings by rule |
| `siren --all-rules` | Include rules with zero findings |
| `siren --format diagnostics` | Print file, line and column diagnostics |
| `siren --format json` | Export the complete scan to standard output |
| `siren --report` | Create a local, interactive report |
| `siren --root ../HarborGuide` | Scan another project |

Exit status **0** means the scan passed, **1** means there are violations, and **2** means the scan failed. Use `siren --help` for the full option list.

### The HTML report

Run `siren --report` and open `.build/siren/report/index.html`. Search the rules, switch between app and test files, and select a rule to read its decision and see matching source lines. The same folder contains Markdown, CSV and JSON exports.

The viewer works offline and embeds source excerpts. Keep generated reports private. Generate a full report first, then filter inside it. Filtered terminal scans leave the last report intact.

### Project settings

By default Siren scans Swift files below the current directory, skips Swift package manifests and ignores common dependency and build directories. Directories named `Test` or ending in `Tests` count as test sources.

An optional `.siren.json` in the project root can narrow the scan. Paths are relative to the root and name files or directories. For example, a SwiftUI project that uses `@ViewBuilder` can opt out of the custom builder convention in Rule 75.

```json
{
  "include": ["Sources", "Tests"],
  "exclude": ["Sources/Generated"],
  "disabledRules": [75]
}
```

## A complete SwiftUI example

The harbor board loads three fictional harbors, filters them by name and availability, and supports pull to refresh. The view model takes an async loader, so the sample can run without a server. It keeps the current results visible while refreshing and checks for cancellation before publishing new data.

Look at the two guards in `refresh()`. A blank line separates the successful fetch from the cancellation check and the assignment. In the `catch` block, the guard and its single action stay together. That distinction is covered by Rules 04, 05 and 11.

```swift
import SwiftUI

struct Harbor: Identifiable,
               Sendable {

    let id: String
    let name: String
    let openSlips: Int

    var availability: String {
        return self.openSlips == 0 ? "Full" : "\(self.openSlips) available"
    }

}

@MainActor
final class HarborBoardViewModel: ObservableObject {

    private let fetchHarbors: @Sendable () async throws -> [Harbor]

    @Published var query = ""
    @Published var availableOnly = false
    @Published private(set) var harbors: [Harbor] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    init(fetchHarbors: @escaping @Sendable () async throws -> [Harbor]) {
        self.fetchHarbors = fetchHarbors
    }

    var visibleHarbors: [Harbor] {

        let search = self.query.trimmingCharacters(in: .whitespacesAndNewlines)

        return self.harbors.filter { harbor in

            let matchesName = search.isEmpty || harbor.name.localizedCaseInsensitiveContains(search)
            let matchesAvailability = !self.availableOnly || harbor.openSlips > 0

            return matchesName && matchesAvailability

        }

    }

    func refresh() async {

        guard !self.isLoading else { return }

        self.isLoading = true
        self.errorMessage = nil

        defer {
            self.isLoading = false
        }

        do {

            let harbors = try await self.fetchHarbors()

            guard !Task.isCancelled else { return }

            self.harbors = harbors

        } catch {

            guard !Task.isCancelled else { return }
            self.errorMessage = "Couldn’t refresh the board. Try again."

        }

    }

    static func sample() -> HarborBoardViewModel {

        return HarborBoardViewModel {

            try await Task.sleep(for: .milliseconds(400))

            return [
                Harbor(
                    id: "cove",
                    name: "Lantern Cove",
                    openSlips: 4
                ),
                Harbor(
                    id: "pier",
                    name: "North Pier",
                    openSlips: 0
                ),
                Harbor(
                    id: "bay",
                    name: "Moonrise Bay",
                    openSlips: 2
                )
            ]

        }

    }

}

struct HarborBoard: View {

    @StateObject private var viewModel = HarborBoardViewModel.sample()

    var body: some View {

        NavigationStack {

            List {

                Toggle(
                    "Available only",
                    isOn: self.$viewModel.availableOnly
                )

                if let message = self.viewModel.errorMessage {

                    Text(message)
                        .foregroundStyle(.secondary)

                }

                ForEach(self.viewModel.visibleHarbors) { harbor in

                    LabeledContent(
                        harbor.name,
                        value: harbor.availability
                    )

                }

            }
            .navigationTitle("Harbors")
            .searchable(text: self.$viewModel.query)
            .overlay {

                if self.viewModel.isLoading {
                    ProgressView()
                }

            }
            .task {
                await self.viewModel.refresh()
            }
            .refreshable {
                await self.viewModel.refresh()
            }

        }

    }

}
```

## How it works

The [Swift scanner](Sources/Siren) walks syntax trees. SwiftPM bundles the [command](Sources/Siren/Resources/lint.py), [terminal output](Sources/Siren/Resources/terminal.py), [report generator](Sources/Siren/Resources/reporting.py), [HTML viewer](Sources/Siren/Resources/viewer.html) and [rule catalog](Sources/Siren/Resources/rules.json) with the executable. Python uses only the standard library.

## License

[MIT](LICENSE)
