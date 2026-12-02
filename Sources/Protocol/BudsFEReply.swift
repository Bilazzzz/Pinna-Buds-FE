import Foundation

enum BudsFEReply: Equatable {
    case version
    case equalizerAcknowledged(Int)
    case equalizerStatus(Int)
}

/// Reassembles standard Samsung frames received on the known vendor characteristic.
struct BudsFEReplyStream {
    private var pending: [UInt8] = []

    mutating func receive(_ bytes: Data) -> [BudsFEReply] {
        pending.append(contentsOf: bytes)
        var replies: [BudsFEReply] = []
        while let marker = pending.firstIndex(of: FrameCodec.som) {
            pending.removeFirst(marker)
            guard pending.count >= 3 else { return replies }
            let size = Int(pending[1]) | (Int(pending[2] & 0x03) << 8)
            guard size >= 3 else { pending.removeFirst(); continue }
            let length = size + 4
            guard pending.count >= length else { return replies }
            guard pending[length - 1] == FrameCodec.eom else { pending.removeFirst(); continue }
            guard let frame = FrameCodec.decode(Data(pending.prefix(length))) else {
                pending.removeFirst()
                continue
            }
            pending.removeFirst(length)
            if let reply = Self.decode(frame) { replies.append(reply) }
        }
        pending.removeAll()
        return replies
    }

    private static func decode(_ frame: BudsFrame) -> BudsFEReply? {
        let payload = [UInt8](frame.payload)
        switch frame.id {
        case 0x63 where payload.count >= 10:
            return .version
        case 0x42 where payload.count >= 2 && payload[0] == BudsCommand.ID.equalizer && payload[1] < 6:
            return .equalizerAcknowledged(Int(payload[1]))
        case 0x61 where payload.count >= 18 && payload[9] < 6:
            // Extended status also carries the two model/color IDs.
            let left = Int(payload[14]) | (Int(payload[15]) << 8)
            let right = Int(payload[16]) | (Int(payload[17]) << 8)
            guard [left, right].contains(where: { $0 == 330 || $0 == 331 }) else { return nil }
            return .equalizerStatus(Int(payload[9]))
        default:
            return nil
        }
    }
}
