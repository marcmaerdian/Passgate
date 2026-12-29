//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Testing
@testable import PassgateCore

struct SSHInvocationTests {
    private func parse(_ line: String) -> SSHInvocation? {
        SSHInvocation.parse(arguments: line.split(separator: " ").map(String.init))
    }

    @Test
    func plainAlias() {
        #expect(parse("ssh web") == SSHInvocation(destination: "web", resolveOptions: []))
    }

    @Test
    func userAtHost() {
        #expect(parse("ssh jane@web.example.com")?.destination == "jane@web.example.com")
    }

    @Test
    func remoteCommandIsNotTheDestination() {
        #expect(parse("ssh web uptime -p")?.destination == "web")
    }

    @Test
    func flagsWithoutValueAreSkipped() {
        #expect(parse("ssh -A -t -v web")?.destination == "web")
    }

    @Test
    func groupedFlags() {
        #expect(parse("ssh -tAv web")?.destination == "web")
    }

    @Test
    func valueInNextArgument() {
        let invocation = parse("ssh -p 2222 -i key web")
        #expect(invocation?.destination == "web")
        // -i does not change the host, -p does.
        #expect(invocation?.resolveOptions == ["-p", "2222"])
    }

    @Test
    func valueAttachedToFlag() {
        let invocation = parse("ssh -p2222 -ljane web")
        #expect(invocation?.resolveOptions == ["-p", "2222", "-l", "jane"])
        #expect(invocation?.destination == "web")
    }

    @Test
    func groupedFlagsEndingInValue() {
        let invocation = parse("ssh -tp 2222 web")
        #expect(invocation?.resolveOptions == ["-p", "2222"])
        #expect(invocation?.destination == "web")
    }

    @Test
    func optionsThatChangeResolutionAreKeptInOrder() {
        let invocation = parse("ssh -F /tmp/cfg -o User=root -J bastion -L 8080:localhost:80 web")
        #expect(invocation?.resolveOptions == ["-F", "/tmp/cfg", "-o", "User=root", "-J", "bastion"])
        #expect(invocation?.destination == "web")
    }

    @Test
    func doubleDashEndsOptions() {
        #expect(parse("ssh -v -- web")?.destination == "web")
    }

    @Test
    func sshURI() {
        #expect(parse("ssh ssh://jane@web:2222")?.destination == "ssh://jane@web:2222")
    }

    @Test
    func noDestination() {
        #expect(parse("ssh -V") == nil)
        #expect(parse("ssh") == nil)
    }

    @Test
    func missingValueAtTheEnd() {
        #expect(parse("ssh -p") == nil)
    }

    @Test
    func configDumpArgumentsEndWithDestination() {
        let invocation = SSHInvocation(destination: "-oProxyCommand=evil", resolveOptions: ["-p", "22"])
        // `--` keeps a destination that looks like an option from being read as one.
        #expect(invocation.configDumpArguments == ["-G", "-p", "22", "--", "-oProxyCommand=evil"])
    }
}
