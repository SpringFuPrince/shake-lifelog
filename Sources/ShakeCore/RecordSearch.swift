import Foundation

/// Inclusive civil dates refer to the day saved in each record's capture time zone.
public struct RecordSearch: Equatable {
    public let keyword: String
    public let categories: Set<Category>
    public var category: Category? { categories.count == 1 ? categories.first : nil }
    public let from: String?
    public let through: String?
    public var hasFilters: Bool { !keyword.isEmpty || !categories.isEmpty || from != nil || through != nil }

    public init(keyword: String = "", category: Category? = nil, from: String? = nil, through: String? = nil) {
        self.init(keyword: keyword, categories: category.map { [$0] } ?? [], from: from, through: through)
    }

    public init(keyword: String = "", categories: Set<Category>, from: String? = nil, through: String? = nil) {
        self.keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        self.categories = categories
        self.from = from
        self.through = through
    }

    public func matches(_ record: LifeRecord) -> Bool {
        if !categories.isEmpty, !categories.contains(record.category) { return false }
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
