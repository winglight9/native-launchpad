import Foundation

public enum PinyinHelper {
    public static func pinyinData(for text: String) -> (full: String, initials: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ("", "")
        }

        let mutable = NSMutableString(string: trimmed) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)

        let latin = (mutable as String).lowercased()
        let tokens = latin
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        let full = tokens.joined()
        let initials = String(tokens.compactMap { $0.first })
        return (full, initials)
    }

    public static func matches(query: String, app: AppItem) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }

        if app.name.lowercased().contains(q) {
            return true
        }
        if app.englishName.lowercased().contains(q) {
            return true
        }
        if let bundleID = app.bundleIdentifier?.lowercased(), bundleID.contains(q) {
            return true
        }
        let compactQuery = q.replacingOccurrences(of: " ", with: "")
        if !compactQuery.isEmpty {
            if app.pinyinFull.contains(compactQuery) {
                return true
            }
            if app.pinyinInitials.contains(compactQuery) {
                return true
            }
        }
        return false
    }
}
