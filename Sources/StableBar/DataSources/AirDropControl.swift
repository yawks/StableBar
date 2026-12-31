import Observation

@MainActor @Observable
final class AirDropControl {
    @ObservationIgnored private(set) var state: AirDropStateMachine
    private(set) var display: AirDropStateMachine.Display
    @ObservationIgnored private let read: () async -> AirDropMode?
    @ObservationIgnored private let write: (AirDropMode) -> Bool
    @ObservationIgnored private let release: () -> Void
    @ObservationIgnored private let acts: Bool
    @ObservationIgnored private var writeTask: Task<Void, Never>?

    init(read: @escaping () async -> AirDropMode? = { await PrivateAPI.airDropMode() },
         write: @escaping (AirDropMode) -> Bool = { PrivateAPI.setAirDropMode($0) },
         release: @escaping () -> Void = { PrivateAPI.releaseAirDrop() }) {
        let initial = AirDropStateMachine()
        state = initial
        display = initial.display
        self.read = read
        self.write = write
        self.release = release
        acts = true
    }

    init(sample: AirDropMode?) {
        var initial = AirDropStateMachine(sample: sample)
        if sample == nil { _ = initial.handle(.observed(nil)) }
        state = initial
        display = initial.display
        read = { nil }
        write = { _ in false }
        release = {}
        acts = false
    }

    func follow() async {
        guard acts else { return }
        send(.opened)
        defer { send(.closed) }
        while !Task.isCancelled {
            if !state.isChanging { await refresh() }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    func refresh() async {
        let mode = await read()
        if !Task.isCancelled { send(.observed(mode)) }
    }

    func setOn(_ on: Bool) {
        guard acts else { return }
        send(.setOn(on))
    }

    private func send(_ event: AirDropStateMachine.Event) {
        var next = state
        let effects = next.handle(event)
        if next != state { state = next }
        if next.display != display { display = next.display }
        for effect in effects {
            switch effect {
            case .release: release()
            case let .write(mode):
                guard write(mode) else {
                    send(.writeUnavailable)
                    continue
                }
                writeTask = Task { [weak self] in
                    for _ in 0..<20 {
                        try? await Task.sleep(for: .milliseconds(200))
                        guard let self, !Task.isCancelled, self.state.isChanging else { return }
                        await self.refresh()
                    }
                }
            }
        }
    }
}
