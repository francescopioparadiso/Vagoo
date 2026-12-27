import Foundation

/// The ticket code of a Wallet pass, drawn again as an image. A pass is a zip file with
/// what it shows in "pass.json".
enum WalletPassCode {
    static func image(from pass: Data) -> Data? {
        guard let json = file(named: "pass.json", in: [UInt8](pass)),
              let content = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let barcode = (content["barcodes"] as? [[String: Any]])?.first ?? content["barcode"] as? [String: Any],
              let message = barcode["message"] as? String, message.allSatisfy(\.isASCII) else { return nil }
        switch barcode["format"] as? String {
        case "PKBarcodeFormatQR": return QRCodePayload.image(from: message, symbology: .qr)
        case "PKBarcodeFormatAztec": return QRCodePayload.image(from: message, symbology: .aztec)
        default: return nil
        }
    }

    /// One file out of a zip, found through the list at the end of it.
    static func file(named name: String, in zip: [UInt8]) -> Data? {
        // little-endian numbers, 0 past the end
        func number(_ offset: Int, _ size: Int) -> Int {
            guard offset >= 0, offset + size <= zip.count else { return 0 }
            return (0..<size).reduce(0) { $0 | Int(zip[offset + $1]) << (8 * $1) }
        }

        // the end record: how many files there are and where their list starts
        guard zip.count > 22, let end = stride(from: zip.count - 22, through: 0, by: -1).first(where: { number($0, 4) == 0x06054b50 }) else { return nil }
        var entry = number(end + 16, 4)
        for _ in 0..<number(end + 10, 2) {
            guard number(entry, 4) == 0x02014b50 else { return nil }
            let method = number(entry + 10, 2), size = number(entry + 20, 4)
            let nameLength = number(entry + 28, 2), header = number(entry + 42, 4)
            guard entry + 46 + nameLength <= zip.count else { return nil }
            if String(decoding: zip[(entry + 46)..<(entry + 46 + nameLength)], as: UTF8.self) == name {
                let start = header + 30 + number(header + 26, 2) + number(header + 28, 2)
                guard start + size <= zip.count else { return nil }
                let content = Data(zip[start..<(start + size)])
                // 0 is stored as it is, 8 is compressed
                return method == 0 ? content : try? (content as NSData).decompressed(using: .zlib) as Data
            }
            entry += 46 + nameLength + number(entry + 30, 2) + number(entry + 32, 2)
        }
        return nil
    }
}
