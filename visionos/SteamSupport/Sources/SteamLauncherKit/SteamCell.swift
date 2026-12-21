import Foundation

public struct SteamCell: Decodable, Identifiable, Sendable {
    public let id: UInt32
    public let name, region, countrycode: String
    public let lat, lon: Double?

    public static func load() throws -> [SteamCell] {
        guard let url = Bundle.module.url(forResource: "cells", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode([SteamCell].self, from: Data(contentsOf: url))
    }
}
