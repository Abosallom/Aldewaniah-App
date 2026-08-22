//  Persist.swift
//  Tiny Codable-in-UserDefaults helper, replacing the web app's localStorage.

import Foundation

enum Persist {
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    static func load<T: Decodable>(_ key: String, _ type: T.Type, default def: T) -> T {
        guard let data = UserDefaults.standard.data(forKey: key),
              let value = try? decoder.decode(T.self, from: data) else { return def }
        return value
    }
    static func save<T: Encodable>(_ key: String, _ value: T) {
        if let data = try? encoder.encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
