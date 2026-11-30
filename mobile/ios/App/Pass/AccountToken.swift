import Foundation

/// The UUID a purchase carries (StoreKit's appAccountToken), made from the byPhil account id, so that Apple's renewals and
/// refunds name the account. The same rule is on the server (byphilapi src/services/appleAccountToken.js); both test the
/// same example. a15bca5e-iiii-8iii-aiii-iiiiiiiiiiii, i = the 15-character id (a-z, 0-9) as 22 hex digits.
enum AccountToken {
    static func uuid(for id: String) -> UUID? {
        let digits = id.compactMap { c -> UInt8? in
            guard c.isASCII, c.isNumber || ("a"..."z").contains(c), let value = Int(String(c), radix: 36) else { return nil }
            return UInt8(value)
        }
        guard id.count == 15, digits.count == 15 else { return nil }
        // the id as one number, kept as 22 base-16 digits (it is under 2^78)
        var hex = [UInt32](repeating: 0, count: 22)
        for digit in digits {
            var carry = UInt32(digit)
            for i in stride(from: 21, through: 0, by: -1) {
                let value = hex[i] * 36 + carry
                hex[i] = value % 16
                carry = value / 16
            }
        }
        let h = hex.map { String($0, radix: 16) }.joined()
        func part(_ from: Int, _ count: Int) -> String { String(h.dropFirst(from).prefix(count)) }
        return UUID(uuidString: "a15bca5e-\(part(0, 4))-8\(part(4, 3))-a\(part(7, 3))-\(part(10, 12))")
    }
}
