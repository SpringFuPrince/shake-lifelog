import Foundation

/// Inclusive civil dates refer to the day saved in each record's capture time zone.
public struct RecordSearch: Equatable {
    public let keyword: String
    public let category: Category?
    public let from: String?
    public let through: String?

    public init(keyword: String = "", category: Category? = nil, from: String? = nil, through: String? = nil) {
        self.keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        self.category = category
        self.from = from
        self.through = through
    }

    public func matches(_ record: LifeRecord) -> Bool {
        if let category, category != record.category { return false }
        if from != nil || through != nil {
            let day = record.captureDay
            if let from, day < from { return false }
            if let through, day > through { return false }
        }
        guard !keyword.isEmpty else { return true }
        let payload = record.payload
        let fields = [payload.title, payload.content, payload.note, payload.activity].compactMap { $0 }
        return (fields + (payload.tags ?? [])).contains { $0.localizedCaseInsensitiveContains(keyword) }
    }
}
