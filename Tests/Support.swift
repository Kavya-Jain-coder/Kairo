import Foundation

// The settings and request builders can be tested without starting either AI client.
enum Brain { static let modelName = "Test model" }
enum Remote {
    struct Failure: Error { let text: String; init(_ message: String) { text = message } }
    static func reason(_ data: Data, _ status: Int, _ service: Service) -> String {
        fatalError("The offline suite must not contact an AI service.")
    }
}
