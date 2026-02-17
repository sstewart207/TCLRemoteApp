import Foundation

struct TVDevice: Identifiable, Decodable, Hashable {
    let name: String
    let host: String
    let uuid: String?

    var id: String { uuid ?? host }
}

struct TVStatus: Decodable, Hashable {
    let name: String?
    let host: String?
    let volumeLevel: Double?
    let volumeMuted: Bool?
    let appDisplayName: String?
}

