struct SystemPanelStateMachine: Equatable {
    enum Mode: Equatable {
        case idle, opening
        case failed(String)
    }

    enum Event { case open, opened, cancelled, failed(String) }
    enum Effect: Equatable { case open }
    private(set) var mode: Mode = .idle

    mutating func handle(_ event: Event) -> Effect? {
        switch event {
        case .open:
            guard mode != .opening else { return nil }
            mode = .opening
            return .open
        case .opened, .cancelled: mode = .idle
        case let .failed(message): mode = .failed(message)
        }
        return nil
    }
}
