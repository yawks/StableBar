enum AirDropMode: String, Decodable, CaseIterable, Sendable {
    case off, contactsOnly, everyone

    var title: String {
        switch self {
        case .off: "Off"
        case .contactsOnly: "Contacts Only"
        case .everyone: "Everyone"
        }
    }

    init?(systemPreference: String?) {
        switch systemPreference {
        case "Off": self = .off
        case "Contacts Only": self = .contactsOnly
        case "Everyone": self = .everyone
        default: return nil
        }
    }
}

struct AirDropStateMachine: Equatable {
    enum Display: Equatable {
        case loading, unavailable
        case ready(AirDropMode), changing(AirDropMode)
        case failed(AirDropMode, String)

        var current: AirDropMode? {
            switch self {
            case let .ready(mode), let .changing(mode), let .failed(mode, _): mode
            case .loading, .unavailable: nil
            }
        }

        var isChanging: Bool {
            if case .changing = self { return true }
            return false
        }

        var error: String? {
            if case let .failed(_, message) = self { return message }
            return nil
        }
    }

    enum Mode: Equatable {
        case loading
        case unavailable
        case ready(AirDropMode)
        case changing(from: AirDropMode, to: AirDropMode, pollsLeft: Int)
        case failed(AirDropMode, String)
    }

    enum Event {
        case opened, closed
        case observed(AirDropMode?)
        case setOn(Bool)
        case writeUnavailable
    }

    enum Effect: Equatable {
        case write(AirDropMode)
        case release
    }

    private(set) var mode: Mode = .loading
    private(set) var readers = 0

    init(sample: AirDropMode? = nil) {
        if let sample { mode = .ready(sample) }
    }

    var display: Display {
        switch mode {
        case .loading: .loading
        case .unavailable: .unavailable
        case let .ready(mode): .ready(mode)
        case let .changing(_, target, _): .changing(target)
        case let .failed(mode, message): .failed(mode, message)
        }
    }

    var current: AirDropMode? {
        switch mode {
        case let .ready(value), let .failed(value, _): value
        case let .changing(_, value, _): value
        case .loading, .unavailable: nil
        }
    }

    var isChanging: Bool {
        if case .changing = mode { return true }
        return false
    }

    var error: String? {
        if case let .failed(_, message) = mode { return message }
        return nil
    }

    mutating func handle(_ event: Event) -> [Effect] {
        switch event {
        case .opened:
            readers += 1
        case .closed:
            readers = max(0, readers - 1)
            if readers == 0, !isChanging { return [.release] }
        case let .setOn(on):
            guard !isChanging, let current else { return [] }
            let target: AirDropMode = on ? .contactsOnly : .off
            guard target != current else { return [] }
            mode = .changing(from: current, to: target, pollsLeft: 20)
            return [.write(target)]
        case .writeUnavailable:
            mode = .unavailable
            if readers == 0 { return [.release] }
        case let .observed(value):
            if case let .changing(previous, target, polls) = mode {
                if value == target {
                    mode = .ready(target)
                } else if polls <= 1 {
                    mode = .failed(value ?? previous, "macOS didn’t change AirDrop. Check AirDrop settings and any device restrictions.")
                } else {
                    mode = .changing(from: previous, to: target, pollsLeft: polls - 1)
                }
                if !isChanging, readers == 0 { return [.release] }
            } else if let value {
                // Keep a failure visible until the person retries or the system actually changes mode.
                if case let .failed(previous, _) = mode, value == previous { return [] }
                mode = .ready(value)
            } else {
                mode = .unavailable
            }
        }
        return []
    }
}
