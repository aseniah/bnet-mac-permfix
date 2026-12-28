import Foundation

public struct Install: Equatable {
    public let product: String
    public let path: String
    public init(product: String, path: String) { self.product = product; self.path = path }
}

/// Reads which games are installed, and where, from Battle.net's product.db (a protobuf file).
public enum Installs {
    public static let database = "/Users/Shared/Battle.net/Agent/product.db"

    public static func parse(_ data: Data) -> [Install] {
        fields(data).filter { $0.number == 1 }.compactMap { entry in
            let install = fields(entry.bytes)
            guard let product = install.first(where: { $0.number == 1 })?.text,
                  let settings = install.first(where: { $0.number == 3 })?.bytes,
                  let path = fields(settings).first(where: { $0.number == 1 })?.text,
                  path.hasPrefix("/") else { return nil }
            return Install(product: product, path: path)
        }
    }

    struct Field {
        let number: UInt64
        let bytes: Data
        var text: String? { String(data: bytes, encoding: .utf8) }
    }

    /// The length-delimited fields of a protobuf message. Stops at anything it doesn't understand.
    static func fields(_ data: Data) -> [Field] {
        let bytes = [UInt8](data)
        var at = 0, found: [Field] = []
        func varint() -> UInt64? {
            var value: UInt64 = 0
            for shift in stride(from: UInt64(0), to: 64, by: 7) {
                guard at < bytes.count else { return nil }
                let byte = bytes[at]; at += 1
                value |= UInt64(byte & 0x7f) << shift
                if byte & 0x80 == 0 { return value }
            }
            return nil
        }
        while at < bytes.count {
            guard let key = varint() else { break }
            switch key & 7 {
            case 0: guard varint() != nil else { return found }
            case 1: at += 8
            case 5: at += 4
            case 2:
                guard let length = varint(), length <= UInt64(bytes.count - at) else { return found }
                found.append(Field(number: key >> 3, bytes: Data(bytes[at..<at + Int(length)])))
                at += Int(length)
            default: return found
            }
        }
        return found
    }
}
