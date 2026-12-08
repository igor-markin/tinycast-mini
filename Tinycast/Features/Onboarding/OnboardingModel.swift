import Foundation
import Observation

@MainActor
@Observable
final class OnboardingModel {
    enum Step: Int, CaseIterable {
        case welcome, accessibility, ready
    }

    var step: Step = .welcome {
        didSet { movesForward = step.rawValue > oldValue.rawValue }
    }

    @ObservationIgnored private(set) var movesForward = true
    let shortcut: OnboardingShortcutSession

    init(shortcut: OnboardingShortcutSession) {
        self.shortcut = shortcut
    }
}
