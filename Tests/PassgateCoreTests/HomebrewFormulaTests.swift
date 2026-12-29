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
        return lines[(start + 1)..<stop].map { $0.hasPrefix("      ") ? String($0.dropFirst(6)) : $0 }
    }

    /// The code block in the README that starts with the caveats' first line.
    private func readmeCaveats() throws -> [String] {
        let lines = try read("README.md").components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.hasPrefix("To answer sudo on this Mac with Passgate") })
        let stop = try #require(lines[start...].firstIndex { $0 == "```" })
        return Array(lines[start..<stop])
    }

    @Test
    func caveatsMatchTheReadme() throws {
        #expect(try formulaCaveats() == readmeCaveats())
    }

    @Test
    func templateHasExactlyTheFourPlaceholders() throws {
        let text = try read("Support/homebrew/passgate.rb")
        let placeholders = Set(text.matches(of: /__[A-Z0-9_]+__/).map { String($0.output) })
        #expect(placeholders == ["__VERSION__", "__SOURCE_SHA256__", "__X86_64_SHA256__", "__AARCH64_SHA256__"])
    }

    @Test
    func helperNamesMatchTheBuildScript() throws {
        let script = try read("Scripts/build-remote.sh")
        let formula = try read("Support/homebrew/passgate.rb")
        #expect(script.contains("dist/passgate-remote-linux-$arch"))
        #expect(formula.contains("name = \"passgate-remote-linux-#{arch}\""))
    }
}
