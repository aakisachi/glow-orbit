import Combine
import Foundation

enum GamePhase {
    case title
    case playing
    case dead
}

final class GameState: ObservableObject {
    @Published var phase: GamePhase = .title
    @Published var score = 0
    @Published var combo = 1
    @Published var best = UserDefaults.standard.integer(forKey: "bestScore")
    @Published var isNewRecord = false

    func saveBestIfNeeded() {
        if score > best {
            best = score
            isNewRecord = true
            UserDefaults.standard.set(best, forKey: "bestScore")
        }
    }
}
