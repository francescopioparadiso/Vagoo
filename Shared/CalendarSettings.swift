import CoreData

nonisolated struct CalendarSettings: Codable, Identifiable, Sendable {
    var id: UUID = UUID()
    var autoSyncToCalendar: Bool = true
    var calendarIdentifier: String = ""
    var titleFormat: String = "Train {number}"
    var travelTime: Double = 0

    init(
        id: UUID = UUID(),
        autoSyncToCalendar: Bool = true,
        calendarIdentifier: String = "",
        titleFormat: String = "Train {number}",
        travelTime: Double = 0
    ) {
        self.id = id
        self.autoSyncToCalendar = autoSyncToCalendar
        self.calendarIdentifier = calendarIdentifier
        self.titleFormat = titleFormat
        self.travelTime = travelTime
    }

    private enum CodingKeys: String, CodingKey {
        case id, autoSyncToCalendar, calendarIdentifier, titleFormat, travelTime
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        autoSyncToCalendar = try container.decodeIfPresent(Bool.self, forKey: .autoSyncToCalendar) ?? true
        calendarIdentifier = try container.decodeIfPresent(String.self, forKey: .calendarIdentifier) ?? ""
        titleFormat = try container.decodeIfPresent(String.self, forKey: .titleFormat) ?? "Train {number}"
        travelTime = try container.decodeIfPresent(Double.self, forKey: .travelTime) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(autoSyncToCalendar, forKey: .autoSyncToCalendar)
        try container.encode(calendarIdentifier, forKey: .calendarIdentifier)
        try container.encode(titleFormat, forKey: .titleFormat)
        try container.encode(travelTime, forKey: .travelTime)
    }
}

// MARK: - Storage

nonisolated extension CalendarSettings {
    static var attribute: NSAttributeDescription {
        let fields = [
            SharedStore.attribute("id", .uuid),
            SharedStore.attribute("autoSyncToCalendar", .boolean),
            SharedStore.attribute("calendarIdentifier", .string),
            SharedStore.attribute("titleFormat", .string),
            SharedStore.attribute("travelTime", .double)
        ]
        fields.forEach { $0.isOptional = false }
        return SharedStore.group("calendarSettings", fields, default: CalendarSettings().stored)
    }

    var stored: [String: Any] {
        [
            "id": id,
            "autoSyncToCalendar": autoSyncToCalendar,
            "calendarIdentifier": calendarIdentifier,
            "titleFormat": titleFormat,
            "travelTime": travelTime
        ]
    }

    init(stored: [String: Any]) {
        self.init(
            id: stored["id"] as? UUID ?? UUID(),
            autoSyncToCalendar: stored["autoSyncToCalendar"] as? Bool ?? true,
            calendarIdentifier: stored["calendarIdentifier"] as? String ?? "",
            titleFormat: stored["titleFormat"] as? String ?? "Train {number}",
            travelTime: stored["travelTime"] as? Double ?? 0
        )
    }
}
