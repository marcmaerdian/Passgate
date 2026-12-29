//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Testing
@testable import PassgateWire

struct WireFormatTests {
    private let request = WireRequest(
        prompt: "[sudo] password for jane: ",
        user: "jane",
        command: "sudo -A systemctl restart nginx",
        serverName: "web01",
        attempt: 2
    )

    // MARK: - Round trips

    @Test
    func requestRoundTrip() throws {
        let frame = try WireFormat.encode(.request(request))
        #expect(try WireFormat.decode(frame: frame) == .request(request))
    }

    @Test
    func requestWithoutOptionalFieldsRoundTrip() throws {
        let bare = WireRequest(prompt: nil, user: nil, command: nil, serverName: nil, attempt: 1)
        let frame = try WireFormat.encode(.request(bare))
        #expect(try WireFormat.decode(frame: frame) == .request(bare))
    }

    @Test
    func passwordRoundTripKeepsEveryByte() throws {
        // Spaces, quotes, umlauts and a byte that is not valid UTF-8: all must survive.
        let password: [UInt8] = Array("pa ss\"wörd'".utf8) + [0xFF]
        let frame = try WireFormat.encode(.password(password))
        #expect(try WireFormat.decode(frame: frame) == .password(password))
    }

    @Test(arguments: [PassgateExit.cancelled, .timedOut, .noSession, .internalError, .protocolMismatch])
    func declinedRoundTrip(_ exit: PassgateExit) throws {
        let frame = try WireFormat.encode(.declined(exit))
        #expect(try WireFormat.decode(frame: frame) == .declined(exit))
    }

    @Test
    func successCannotBeSentAsDecline() {
        // A decline with code 0 would make the helper exit 0 without a password,
        // and sudo would try an empty password.
        #expect(throws: WireError.malformedField(1)) { try WireFormat.encode(.declined(.success)) }
    }

    // MARK: - Header

    @Test
    func headerLayout() throws {
        let frame = try WireFormat.encode(.declined(.cancelled))
        #expect(Array(frame[0..<4]) == [0x50, 0x47, 1, 3])
        // Payload: tag 1, length 1, code 1.
        #expect(Array(frame[4..<8]) == [0, 0, 0, 4])
        #expect(Array(frame[8...]) == [1, 0, 1, 1])
    }

    @Test
    func payloadLengthFromHeader() throws {
        let frame = try WireFormat.encode(.request(request))
        let length = try WireFormat.payloadLength(header: Array(frame[0..<WireFormat.headerSize]))
        #expect(length == frame.count - WireFormat.headerSize)
    }

    @Test
    func rejectsWrongMagic() {
        #expect(throws: WireError.badMagic) {
            try WireFormat.payloadLength(header: [0x50, 0x48, 1, 1, 0, 0, 0, 0])
        }
    }

    @Test
    func rejectsOtherVersion() {
        #expect(throws: WireError.unsupportedVersion(2)) {
            try WireFormat.payloadLength(header: [0x50, 0x47, 2, 1, 0, 0, 0, 0])
        }
    }

    @Test
    func rejectsUnknownKind() {
        #expect(throws: WireError.unknownKind(9)) {
            try WireFormat.payloadLength(header: [0x50, 0x47, 1, 9, 0, 0, 0, 0])
        }
    }

    @Test
    func rejectsLengthAboveLimitBeforeReadingIt() {
        // 64 KiB of payload plus the header is over the limit.
        #expect(throws: WireError.tooLarge(65_536)) {
            try WireFormat.payloadLength(header: [0x50, 0x47, 1, 1, 0, 1, 0, 0])
        }
        #expect(throws: WireError.tooLarge(Int(UInt32.max))) {
            try WireFormat.payloadLength(header: [0x50, 0x47, 1, 1, 0xFF, 0xFF, 0xFF, 0xFF])
        }
    }

    @Test
    func rejectsShortHeader() {
        #expect(throws: WireError.truncated) { try WireFormat.payloadLength(header: [0x50, 0x47, 1]) }
    }

    // MARK: - Payload

    @Test
    func rejectsTruncatedFrame() throws {
        let frame = try WireFormat.encode(.request(request))
        #expect(throws: WireError.truncated) { try WireFormat.decode(frame: Array(frame.dropLast())) }
    }

    @Test
    func rejectsTrailingBytes() throws {
        let frame = try WireFormat.encode(.request(request))
        #expect(throws: WireError.trailingBytes) { try WireFormat.decode(frame: frame + [0]) }
    }

    @Test
    func rejectsFieldRunningPastPayload() {
        // Field claims 5 bytes, only 1 follows.
        let frame: [UInt8] = [0x50, 0x47, 1, 2, 0, 0, 0, 4, 1, 0, 5, 0x61]
        #expect(throws: WireError.truncated) { try WireFormat.decode(frame: frame) }
    }

    @Test
    func rejectsDuplicateField() {
        let frame: [UInt8] = [0x50, 0x47, 1, 2, 0, 0, 0, 8, 1, 0, 1, 0x61, 1, 0, 1, 0x62]
        #expect(throws: WireError.duplicateField(1)) { try WireFormat.decode(frame: frame) }
    }

    @Test
    func requestNeedsAttempt() {
        let frame: [UInt8] = [0x50, 0x47, 1, 1, 0, 0, 0, 0]
        #expect(throws: WireError.missingField(4)) { try WireFormat.decode(frame: frame) }
    }

    @Test
    func rejectsInvalidUTF8InText() {
        // Prompt field with a lone continuation byte, then the attempt.
        let frame: [UInt8] = [0x50, 0x47, 1, 1, 0, 0, 0, 9, 1, 0, 1, 0x80, 4, 0, 2, 0, 1]
        #expect(throws: WireError.invalidUTF8(1)) { try WireFormat.decode(frame: frame) }
    }

    @Test
    func skipsUnknownFields() throws {
        // A newer helper may send tag 99; this version ignores it.
        let frame: [UInt8] = [0x50, 0x47, 1, 1, 0, 0, 0, 10, 99, 0, 2, 0x61, 0x62, 4, 0, 2, 0, 3]
        let decoded = try WireFormat.decode(frame: frame)
        #expect(decoded == .request(WireRequest(prompt: nil, user: nil, command: nil, serverName: nil, attempt: 3)))
    }

    @Test
    func rejectsUnknownExitCodeInDecline() {
        let frame: [UInt8] = [0x50, 0x47, 1, 3, 0, 0, 0, 4, 1, 0, 1, 42]
        #expect(throws: WireError.malformedField(1)) { try WireFormat.decode(frame: frame) }
    }

    // MARK: - Limits

    @Test
    func longTextIsClampedSoTheFrameStaysSmall() throws {
        let huge = String(repeating: "x", count: 100_000)
        let big = WireRequest(prompt: huge, user: huge, command: huge, serverName: huge, attempt: 1)
        #expect(big.command?.utf8.count == WireRequest.maxTextBytes)
        let frame = try WireFormat.encode(.request(big))
        #expect(frame.count <= WireFormat.maxFrameSize)
    }

    @Test
    func clampNeverSplitsACharacter() {
        // "ä" is two bytes; 4097 bytes of them must not end in half a character.
        let text = String(repeating: "ä", count: 3000)
        let clamped = WireRequest.clamp(text)
        #expect(clamped.utf8.count <= WireRequest.maxTextBytes)
        #expect(clamped.allSatisfy { $0 == "ä" })
    }

    @Test
    func attemptIsAtLeastOne() {
        #expect(WireRequest(prompt: nil, user: nil, command: nil, serverName: nil, attempt: 0).attempt == 1)
    }

    @Test
    func wipeZeroesAndEmpties() {
        var bytes: [UInt8] = [1, 2, 3]
        WireFormat.wipe(&bytes)
        #expect(bytes.isEmpty)
    }
}
