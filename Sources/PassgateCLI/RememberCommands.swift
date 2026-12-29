//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import ArgumentParser
import Foundation
import PassgateCore

/// `passgate remembered`: which servers have a saved password.
struct RememberedCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "remembered",
        abstract: "List the servers whose sudo password is saved on this Mac."
    )

    func run() throws {
        let records = RememberCommands.store.all()
        print(RememberedTable.render(records, isProduction: RememberCommands.isProduction))
    }
}

/// `passgate forget <host>` or `--all`.
struct ForgetCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "forget",
        abstract: "Delete saved sudo passwords."
    )

    @Argument(help: "The server, as `passgate remembered` lists it.")
    var host: String?

    @Flag(help: "Delete every saved password.")
    var all = false

    @Flag(name: .shortAndLong, help: "Do not ask.")
    var yes = false

    func validate() throws {
        if all == (host != nil) {
            throw ValidationError("Name one server, or pass --all.")
        }
    }

    func run() throws {
        let store = RememberCommands.store
        let records = store.all()
        let chosen = all ? records : records.filter { RememberedTable.matches($0, host ?? "") }
        guard !chosen.isEmpty else {
            print(all ? "No saved passwords." : "No saved password for \(host ?? "").")
            return
        }
        let names = chosen.map(\.alias).joined(separator: ", ")
        if !yes {
            print("Delete the saved password for \(names)? [y/N] ", terminator: "")
            fflush(stdout)
            guard ChangePlan.isYes(readLine()) else {
                print("Nothing was deleted.")
                throw ExitCode.failure
            }
        }
        for record in chosen { store.delete(record.key) }
        print("✓ forgot \(names)")
    }
}

enum RememberCommands {
    static var store: RememberStore {
        RememberStore(
            directory: RememberStore.defaultDirectory(environment: ProcessInfo.processInfo.environment),
            sealer: SecureEnclaveSealer()
        )
    }

    /// The same production rules the panel uses, from `~/.config/passgate/hosts`.
    static func isProduction(_ record: RememberedPassword) -> Bool {
        let home = SetupFiles.home(environment: ProcessInfo.processInfo.environment)
        let text = (try? String(contentsOf: home.appending(path: HostPolicy.relativePath), encoding: .utf8)) ?? ""
        let host = SSHHost(destination: record.alias, hostname: record.key.hostname, user: record.key.user, port: record.key.port)
        return HostPolicy.parse(text).isProduction(host)
    }
}
