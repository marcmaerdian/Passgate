//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// The byte format on the socket. Deliberately small, without Foundation, so the same code runs
/// on the Mac and in the static Linux helper.
///
/// A frame is an 8 byte header followed by the payload:
///
/// | Bytes | Content |
/// |---|---|
/// | 2 | magic `P` `G` |
/// | 1 | protocol version, currently 1 |
/// | 1 | kind: 1 request, 2 password, 3 declined |
/// | 4 | payload length, big endian |
/// | n | payload: fields |
///
/// A field is `tag` (1 byte), `length` (2 bytes, big endian), then `length` bytes. Unknown tags
/// are skipped, so later versions can add fields without breaking older readers. A whole frame
/// is never larger than `maxFrameSize` (64 KiB); a reader checks the length in the header
/// before it reads or allocates anything.
public enum WireFormat {
    public static let magic: [UInt8] = [0x50, 0x47]  // "PG"
    public static let version: UInt8 = 1
    public static let headerSize = 8
    public static let maxFrameSize = 64 * 1024
    public static var maxPayloadSize: Int { maxFrameSize - headerSize }

    enum Kind: UInt8 {
        case request = 1
        case password = 2
        case declined = 3
    }

    /// Field tags. Request and replies each have their own set, so numbers repeat.
    enum Tag {
        static let prompt: UInt8 = 1
        static let user: UInt8 = 2
        static let command: UInt8 = 3
        static let attempt: UInt8 = 4
        static let serverName: UInt8 = 5

        static let password: UInt8 = 1
        static let exitCode: UInt8 = 1
    }

    // MARK: - Encoding

    /// The complete frame for `message`, header included.
    public static func encode(_ message: WireMessage) throws(WireError) -> [UInt8] {
        var payload: [UInt8] = []
        let kind: Kind
        switch message {
        case .request(let request):
            kind = .request
            appendText(request.prompt, tag: Tag.prompt, to: &payload)
            appendText(request.user, tag: Tag.user, to: &payload)
            appendText(request.command, tag: Tag.command, to: &payload)
            appendText(request.serverName, tag: Tag.serverName, to: &payload)
            appendField(Tag.attempt, bigEndian(UInt16(request.attempt)), to: &payload)
        case .password(let bytes):
            kind = .password
            guard bytes.count <= Int(UInt16.max) else { throw .tooLarge(bytes.count) }
            appendField(Tag.password, bytes, to: &payload)
        case .declined(let exit):
            kind = .declined
            guard exit != .success else { throw .malformedField(Tag.exitCode) }
            appendField(Tag.exitCode, [UInt8(truncatingIfNeeded: exit.rawValue)], to: &payload)
        }
        guard payload.count <= maxPayloadSize else { throw .tooLarge(payload.count) }

        var frame = magic
        frame.append(version)
        frame.append(kind.rawValue)
        frame.append(contentsOf: bigEndian(UInt32(payload.count)))
        frame.append(contentsOf: payload)
        // The payload may hold the password: wipe this copy, only `frame` lives on.
        wipe(&payload)
        return frame
    }

    // MARK: - Decoding

    /// Checks a header and returns how many payload bytes follow.
    ///
    /// Call this with the first `headerSize` bytes from the socket, before reading further.
    /// - Throws: `.unsupportedVersion` for a different protocol version, so the caller can
    ///   answer with `.declined(.protocolMismatch)`.
    public static func payloadLength(header: [UInt8]) throws(WireError) -> Int {
        guard header.count == headerSize else { throw .truncated }
        guard Array(header[0..<2]) == magic else { throw .badMagic }
        guard header[2] == version else { throw .unsupportedVersion(header[2]) }
        guard Kind(rawValue: header[3]) != nil else { throw .unknownKind(header[3]) }
        let length = Int(readUInt32(header, at: 4))
        guard length <= maxPayloadSize else { throw .tooLarge(length) }
        return length
    }

    /// Decodes one complete frame, header included.
    public static func decode(frame: [UInt8]) throws(WireError) -> WireMessage {
        guard frame.count >= headerSize else { throw .truncated }
        let length = try payloadLength(header: Array(frame[0..<headerSize]))
        guard frame.count == headerSize + length else {
            throw frame.count < headerSize + length ? .truncated : .trailingBytes
        }
        let fields = try readFields(Array(frame[headerSize...]))
        // `payloadLength` already checked the kind.
        switch Kind(rawValue: frame[3])! {
        case .request:
            return .request(try decodeRequest(fields))
        case .password:
            guard let password = fields[Tag.password] else { throw .missingField(Tag.password) }
            return .password(password)
        case .declined:
            guard let code = fields[Tag.exitCode] else { throw .missingField(Tag.exitCode) }
            guard code.count == 1,
                  let exit = PassgateExit(rawValue: Int32(code[0])), exit != .success
            else { throw .malformedField(Tag.exitCode) }
            return .declined(exit)
        }
    }

    private static func decodeRequest(_ fields: [UInt8: [UInt8]]) throws(WireError) -> WireRequest {
        guard let attemptBytes = fields[Tag.attempt] else { throw .missingField(Tag.attempt) }
        guard attemptBytes.count == 2 else { throw .malformedField(Tag.attempt) }
        let attempt = Int(UInt16(attemptBytes[0]) << 8 | UInt16(attemptBytes[1]))
        return WireRequest(
            prompt: try text(fields, Tag.prompt),
            user: try text(fields, Tag.user),
            command: try text(fields, Tag.command),
            serverName: try text(fields, Tag.serverName),
            attempt: attempt
        )
    }

    /// Splits a payload into its fields. Unknown tags are kept but ignored by the callers.
    static func readFields(_ payload: [UInt8]) throws(WireError) -> [UInt8: [UInt8]] {
        var fields: [UInt8: [UInt8]] = [:]
        var index = 0
        while index < payload.count {
            guard index + 3 <= payload.count else { throw .truncated }
            let tag = payload[index]
            let length = Int(UInt16(payload[index + 1]) << 8 | UInt16(payload[index + 2]))
            index += 3
            guard index + length <= payload.count else { throw .truncated }
            guard fields[tag] == nil else { throw .duplicateField(tag) }
            fields[tag] = Array(payload[index..<index + length])
            index += length
        }
        return fields
    }

    private static func text(_ fields: [UInt8: [UInt8]], _ tag: UInt8) throws(WireError) -> String? {
        guard let bytes = fields[tag] else { return nil }
        guard let text = String(validating: bytes, as: UTF8.self) else { throw .invalidUTF8(tag) }
        return text
    }

    // MARK: - Bytes

    private static func appendText(_ text: String?, tag: UInt8, to payload: inout [UInt8]) {
        guard let text else { return }
        appendField(tag, Array(text.utf8), to: &payload)
    }

    private static func appendField(_ tag: UInt8, _ value: [UInt8], to payload: inout [UInt8]) {
        payload.append(tag)
        payload.append(contentsOf: bigEndian(UInt16(value.count)))
        payload.append(contentsOf: value)
    }

    private static func bigEndian(_ value: UInt16) -> [UInt8] {
        [UInt8(value >> 8), UInt8(value & 0xFF)]
    }

    private static func bigEndian(_ value: UInt32) -> [UInt8] {
        [UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
    }

    private static func readUInt32(_ bytes: [UInt8], at index: Int) -> UInt32 {
        UInt32(bytes[index]) << 24 | UInt32(bytes[index + 1]) << 16
            | UInt32(bytes[index + 2]) << 8 | UInt32(bytes[index + 3])
    }

    /// Overwrites `bytes` with zeros and empties it. Used for every buffer that held a password.
    ///
    /// Best effort: Swift may have copied the array before (copy on write), and the compiler
    /// could in theory drop stores to memory that is freed right after. The volatile-style
    /// write through the pointer keeps the latter unlikely without needing libc.
    public static func wipe(_ bytes: inout [UInt8]) {
        bytes.withUnsafeMutableBufferPointer { buffer in
            for index in buffer.indices {
                buffer[index] = 0
            }
        }
        bytes.removeAll()
    }
}

/// Why a frame could not be encoded or decoded.
public enum WireError: Error, Equatable, Sendable {
    case badMagic
    case unsupportedVersion(UInt8)
    case unknownKind(UInt8)
    case tooLarge(Int)
    case truncated
    case trailingBytes
    case duplicateField(UInt8)
    case missingField(UInt8)
    case malformedField(UInt8)
    case invalidUTF8(UInt8)
}
