import CoreData

nonisolated final class Favorite: StoredObject {
    var index: Int { get { read("index") ?? 0 } set { write("index", newValue) } }
    
    var identifier: String { get { read("identifier") ?? "" } set { write("identifier", newValue) } }
    var provider: String { get { read("provider") ?? "" } set { write("provider", newValue) } }
    var logo: String { get { read("logo") ?? "" } set { write("logo", newValue) } }
    var number: String { get { read("number") ?? "" } set { write("number", newValue) } }
    
    var stop_names: [String] { get { read("stop_names") ?? [] } set { write("stop_names", newValue) } }
    var stop_ref_times: [Date] { get { read("stop_ref_times") ?? [] } set { write("stop_ref_times", newValue) } }
    
    convenience init(id: UUID, index: Int, identifier: String, provider: String, logo: String, number: String, stop_names: [String], stop_ref_times: [Date]) {
        self.init(entity: Self.entity(), insertInto: nil)
        self.id = id
        self.index = index
        self.identifier = identifier
        self.provider = provider
        self.logo = logo
        self.number = number
        self.stop_names = stop_names
        self.stop_ref_times = stop_ref_times
    }
}
