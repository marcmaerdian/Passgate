//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Testing
@testable import PassgateWire

/// Unique codes are already enforced by the compiler (`enum … : Int32`). These tests cover
/// what it cannot see: the table from the plan and the messages.
struct PassgateExitTests {
    /// The codes are a contract with the outside world (sudo, scripts) and must not shift.
    @Test
    func codesMatchTheTable() {
        #expect(PassgateExit.success.rawValue == 0)
        #expect(PassgateExit.cancelled.rawValue == 1)
        #expect(PassgateExit.timedOut.rawValue == 2)
        #expect(PassgateExit.noSession.rawValue == 3)
        #expect(PassgateExit.internalError.rawValue == 4)
        #expect(PassgateExit.protocolMismatch.rawValue == 5)
    }

    /// Only success may be 0, otherwise sudo would read an empty password after a failure.
    @Test
    func onlySuccessIsZero() {
        let zeroCases = PassgateExit.allCases.filter { $0.rawValue == 0 }
        #expect(zeroCases == [.success])
    }

    @Test(arguments: PassgateExit.allCases)
    func everyCaseHasAMessage(_ exit: PassgateExit) {
        #expect(!exit.message.isEmpty)
    }
}
