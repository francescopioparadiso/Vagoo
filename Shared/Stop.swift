import CoreData

nonisolated final class Stop: StoredObject {
    // MARK: - Properties

    var name: String { get { read("name") ?? "" } set { write("name", newValue) } }
    var platform: String { get { read("platform") ?? "" } set { write("platform", newValue) } }
    var weather: String { get { read("weather") ?? "" } set { write("weather", newValue) } }

    var is_selected: Bool { get { read("is_selected") ?? false } set { write("is_selected", newValue) } }
    var status: Int { get { read("status") ?? 0 } set { write("status", newValue) } }
    var is_completed: Bool { get { read("is_completed") ?? false } set { write("is_completed", newValue) } }
    var is_in_station: Bool { get { read("is_in_station") ?? false } set { write("is_in_station", newValue) } }

    var dep_delay: Int { get { read("dep_delay") ?? 0 } set { write("dep_delay", newValue) } }
    var arr_delay: Int { get { read("arr_delay") ?? 0 } set { write("arr_delay", newValue) } }

    var dep_time_id: Date { get { read("dep_time_id") ?? .distantPast } set { write("dep_time_id", newValue) } }
    var arr_time_id: Date { get { read("arr_time_id") ?? .distantPast } set { write("arr_time_id", newValue) } }
    var dep_time_eff: Date { get { read("dep_time_eff") ?? .distantPast } set { write("dep_time_eff", newValue) } }
    var arr_time_eff: Date { get { read("arr_time_eff") ?? .distantPast } set { write("arr_time_eff", newValue) } }
    var ref_time: Date { get { read("ref_time") ?? .distantPast } set { write("ref_time", newValue) } }

    convenience init(
        id: UUID,
        name: String,
        platform: String,
        weather: String,
        is_selected: Bool,
        status: Int,
        is_completed: Bool,
        is_in_station: Bool,
        dep_delay: Int,
        arr_delay: Int,
        dep_time_id: Date,
        arr_time_id: Date,
        dep_time_eff: Date,
        arr_time_eff: Date,
        ref_time: Date
    ) {
        self.init(entity: Self.entity(), insertInto: nil)
        self.id = id
        self.name = name
        self.platform = platform
        self.weather = weather
        self.is_selected = is_selected
        self.status = status
        self.is_completed = is_completed
        self.is_in_station = is_in_station
        self.dep_delay = dep_delay
        self.arr_delay = arr_delay
        self.dep_time_id = dep_time_id
        self.arr_time_id = arr_time_id
        self.dep_time_eff = dep_time_eff
        self.arr_time_eff = arr_time_eff
        self.ref_time = ref_time
    }

    // MARK: - Methods

    static func placeholder() -> Stop {
        Stop(
            id: UUID(),
            name: "N/A",
            platform: "N/A",
            weather: "N/A",
            is_selected: false,
            status: 0,
            is_completed: false,
            is_in_station: false,
            dep_delay: 0,
            arr_delay: 0,
            dep_time_id: .distantPast,
            arr_time_id: .distantPast,
            dep_time_eff: .distantPast,
            arr_time_eff: .distantPast,
            ref_time: .distantPast
        )
    }
}
