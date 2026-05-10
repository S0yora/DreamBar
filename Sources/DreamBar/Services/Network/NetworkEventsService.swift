import Foundation

final class NetworkEventsService: ObservableObject {

    struct NetworkEvent: Identifiable {
        let id: UUID
        let type: String
        let detail: String
        let timestamp: Date
        let isGood: Bool
    }

    @Published var events: [NetworkEvent] = []

    private var lastEventType: String? = nil
    private let maxEvents = 50

    init() {}

    func recordSignal(rssi: Int) {
        let isGood: Bool
        let type: String

        if rssi > -75 {
            type   = "Strong Signal"
            isGood = true
        } else {
            type   = "Weak Signal"
            isGood = false
        }

        // Append only when the signal type changes from the previous event
        guard type != lastEventType else { return }
        lastEventType = type

        let event = NetworkEvent(
            id:        UUID(),
            type:      type,
            detail:    "\(rssi) dBm",
            timestamp: Date(),
            isGood:    isGood
        )

        DispatchQueue.main.async {
            self.events.append(event)
            if self.events.count > self.maxEvents {
                self.events.removeFirst(self.events.count - self.maxEvents)
            }
        }
    }

    func clear() {
        DispatchQueue.main.async {
            self.events.removeAll()
            self.lastEventType = nil
        }
    }
}
