//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Testing
@testable import PassgateCore

struct HostPolicyTests {
    private func host(_ alias: String, _ hostname: String) -> SSHHost {
        SSHHost(destination: alias, hostname: hostname, user: "jane", port: 22)
    }

    @Test
    func parsesProductionLinesAndSkipsComments() {
        let policy = HostPolicy.parse("""
            # my hosts
            production prod-* *.prod.example.com

            production db1
            something-else web
            """)
        #expect(policy.productionPatterns == ["prod-*", "*.prod.example.com", "db1"])
    }

    @Test
    func matchesAliasOrHostname() {
        let policy = HostPolicy(productionPatterns: ["prod-*", "*.prod.example.com"])
        #expect(policy.isProduction(host("prod-web", "10.0.0.1")))
        #expect(policy.isProduction(host("shop", "shop.prod.example.com")))
        #expect(!policy.isProduction(host("int-web", "int-web.example.com")))
    }

    @Test
    func matchesTitleWithoutUser() {
        let policy = HostPolicy(productionPatterns: ["prod-web"])
        #expect(policy.isProduction(host("root@prod-web", "10.0.0.1")))
    }

    @Test
    func emptyPolicyHasNoProduction() {
        #expect(!HostPolicy().isProduction(host("prod", "prod")))
    }

    @Test(arguments: [
        ("*", "anything", true),
        ("prod-*", "prod-", true),
        ("prod-*", "PROD-DB", true),
        ("db?", "db1", true),
        ("db?", "db12", false),
        ("*.example.com", "a.b.example.com", true),
        ("*.example.com", "example.com", false),
        ("a*b*c", "aXbYc", true),
        ("a*b*c", "aXbY", false),
        ("", "", true),
        ("", "x", false),
    ])
    func glob(_ pattern: String, _ text: String, _ expected: Bool) {
        #expect(HostPolicy.matches(pattern, text) == expected)
    }
}
