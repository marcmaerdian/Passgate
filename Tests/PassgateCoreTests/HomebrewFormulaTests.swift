//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation
import Testing

/// Keeps the formula template and the README in step, and the template fillable.
struct HomebrewFormulaTests {
    private let root = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func read(_ path: String) throws -> String {
        try String(contentsOf: root.appending(path: path), encoding: .utf8)
    }

    /// The lines between `<<~EOS` and `EOS`, without the heredoc's indentation.
    private func formulaCaveats() throws -> [String] {
        let lines = try read("Support/homebrew/passgate.rb").components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.hasSuffix("<<~EOS") })
        let stop = try #require(lines[start...].firstIndex { $0.trimmingCharacters(in: .whitespaces) == "EOS" })
        return lines[(start + 1)..<stop]
            .map { $0.hasPrefix("      ") ? String($0.dropFirst(6)) : $0 }
            // The README shows what brew prints on Apple silicon.
            .map { $0.replacingOccurrences(of: "#{HOMEBREW_PREFIX}", with: "/opt/homebrew") }
    }

    /// The README's lines, trimmed and without trailing `# comments`.
    private func readmeLines() throws -> Set<String> {
        let lines = try read("README.md").components(separatedBy: "\n").map { line in
            let code = line.range(of: "  #").map { String(line[..<$0.lowerBound]) } ?? line
            return code.trimmingCharacters(in: .whitespaces)
        }
        return Set(lines)
    }

    /// Every command the caveats print is in the README too, so both stay in step.
    @Test
    func caveatCommandsAreInTheReadme() throws {
        let commands = try formulaCaveats().filter { $0.hasPrefix("  ") }.map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(commands.count == 5)
        let readme = try readmeLines()
        for command in commands {
            #expect(readme.contains(command), "missing in README.md: \(command)")
        }
    }

    @Test
    func caveatsEndWithTheReadmeLink() throws {
        let last = try #require(try formulaCaveats().last { !$0.isEmpty })
        #expect(last.hasSuffix("https://github.com/marcmaerdian/Passgate#readme"))
    }

    @Test
    func templateHasExactlyTheFourPlaceholders() throws {
        let text = try read("Support/homebrew/passgate.rb")
        let placeholders = Set(text.matches(of: /__[A-Z0-9_]+__/).map { String($0.output) })
        #expect(placeholders == ["__VERSION__", "__MACOS_SHA256__", "__X86_64_SHA256__", "__AARCH64_SHA256__"])
    }

    @Test
    func helperNamesMatchTheBuildScript() throws {
        let script = try read("Scripts/build-remote.sh")
        let formula = try read("Support/homebrew/passgate.rb")
        #expect(script.contains("dist/passgate-remote-linux-$arch"))
        #expect(formula.contains("name = \"passgate-remote-linux-#{arch}\""))
        let macScript = try read("Scripts/build-macos.sh")
        #expect(macScript.contains("dist/passgate-macos-universal.tar.gz"))
        #expect(formula.contains("/passgate-macos-universal.tar.gz\""))
    }
}
