import CoreData

nonisolated final class Seat: StoredObject {
    var trainID: UUID { get { read("trainID") ?? UUID() } set { write("trainID", newValue) } }
    
    var name: String { get { read("name") ?? "" } set { write("name", newValue) } }
    
    var carriage: String { get { read("carriage") ?? "" } set { write("carriage", newValue) } }
    var number: String { get { read("number") ?? "" } set { write("number", newValue) } }
    
    var image: Data? { get { read("image") } set { write("image", newValue) } }
    
    convenience init(id: UUID, trainID: UUID, name: String, carriage: String, number: String, image: Data? = nil) {
        self.init(entity: Self.entity(), insertInto: nil)
        self.id = id
        self.trainID = trainID
        self.name = name
        self.carriage = carriage
        self.number = number
        self.image = image
    }
}
