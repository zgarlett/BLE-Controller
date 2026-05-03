import Foundation
import CoreBluetooth
import Combine

struct TerminalMessage: Identifiable {
    enum Direction { case sent, received }
    let id = UUID()
    let text: String
    let direction: Direction
    let timestamp: Date
}

class DiscoveredPeripheral: Identifiable, ObservableObject {
    let objectWillChange: ObservableObjectPublisher
    
    let id: UUID
    let peripheral: CBPeripheral
    @Published var name: String
    @Published var rssi: Int
    let isNUS: Bool

    init(peripheral: CBPeripheral, rssi: Int, advertisedNUS: Bool) {
        self.id = peripheral.identifier
        self.peripheral = peripheral
        self.name = peripheral.name ?? "Unknown"
        self.rssi = rssi
        self.isNUS = advertisedNUS
        self.objectWillChange = ObjectWillChangePublisher()
    }
}
