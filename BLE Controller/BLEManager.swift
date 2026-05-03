import Foundation
import CoreBluetooth
import Combine

// Nordic UART Service
let NUS_SERVICE_UUID        = CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E")
let NUS_RX_CHARACTERISTIC   = CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E") // phone writes here
let NUS_TX_CHARACTERISTIC   = CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E") // phone subscribes here

enum ConnectionState {
    case disconnected, connecting, connected, discovering, ready
}

@MainActor
class BLEManager: NSObject, ObservableObject {
    @Published var centralState: CBManagerState = .unknown
    @Published var isScanning = false
    @Published var discoveredPeripherals: [DiscoveredPeripheral] = []
    @Published var connectedPeripheral: DiscoveredPeripheral?
    @Published var connectionState: ConnectionState = .disconnected
    @Published var messages: [TerminalMessage] = []
    @Published var connectionError: String?

    private var central: CBCentralManager!
    private var activePeripheral: CBPeripheral?
    private var rxCharacteristic: CBCharacteristic?
    private var txCharacteristic: CBCharacteristic?

    // Accumulates partial packets until newline
    private var receiveBuffer = ""

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    // MARK: - Scanning

    func startScan() {
        guard central.state == .poweredOn else { return }
        discoveredPeripherals.removeAll()
        isScanning = true
        // Scan for all devices — NUS devices may not advertise the service UUID
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    func stopScan() {
        central.stopScan()
        isScanning = false
    }

    // MARK: - Connection

    func connect(_ discovered: DiscoveredPeripheral) {
        stopScan()
        activePeripheral = discovered.peripheral
        activePeripheral?.delegate = self
        connectedPeripheral = discovered
        connectionState = .connecting
        connectionError = nil
        central.connect(discovered.peripheral, options: nil)
    }

    func disconnect() {
        guard let p = activePeripheral else { return }
        central.cancelPeripheralConnection(p)
    }

    // MARK: - Send

    func send(_ text: String) {
        guard let p = activePeripheral,
              let rx = rxCharacteristic,
              connectionState == .ready else { return }

        let line = text.hasSuffix("\n") ? text : text + "\n"
        guard let data = line.data(using: .utf8) else { return }

        // CoreBluetooth max write-without-response is negotiated MTU (~182–512 bytes)
        // For larger payloads, chunk here; most UART commands are short so single write is fine
        let writeType: CBCharacteristicWriteType = rx.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        p.writeValue(data, for: rx, type: writeType)

        messages.append(TerminalMessage(text: text, direction: .sent, timestamp: Date()))
    }

    // MARK: - Private helpers

    private func resetConnection() {
        rxCharacteristic = nil
        txCharacteristic = nil
        receiveBuffer = ""
        activePeripheral = nil
        connectedPeripheral = nil
        connectionState = .disconnected
    }

    private func appendReceived(_ text: String) {
        receiveBuffer += text
        // Flush complete lines; keep the remainder buffered
        let lines = receiveBuffer.components(separatedBy: "\n")
        for line in lines.dropLast() where !line.isEmpty {
            messages.append(TerminalMessage(text: line, direction: .received, timestamp: Date()))
        }
        receiveBuffer = lines.last ?? ""
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            self.centralState = central.state
            if central.state != .poweredOn {
                self.isScanning = false
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any],
                                    rssi RSSI: NSNumber) {
        let rssiValue = RSSI.intValue
        guard rssiValue > -90 else { return } // filter very weak signals

        let advertisedUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let isNUS = advertisedUUIDs.contains(NUS_SERVICE_UUID)

        Task { @MainActor in
            if let existing = self.discoveredPeripherals.first(where: { $0.id == peripheral.identifier }) {
                existing.rssi = rssiValue
                if peripheral.name != nil { existing.name = peripheral.name! }
            } else {
                let dp = DiscoveredPeripheral(peripheral: peripheral, rssi: rssiValue, advertisedNUS: isNUS)
                self.discoveredPeripherals.append(dp)
                // Keep NUS devices at top, then sort by RSSI descending
                self.discoveredPeripherals.sort {
                    if $0.isNUS != $1.isNUS { return $0.isNUS }
                    return $0.rssi > $1.rssi
                }
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            self.connectionState = .discovering
            peripheral.discoverServices([NUS_SERVICE_UUID])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didFailToConnect peripheral: CBPeripheral,
                                    error: Error?) {
        Task { @MainActor in
            self.connectionError = error?.localizedDescription ?? "Failed to connect"
            self.resetConnection()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDisconnectPeripheral peripheral: CBPeripheral,
                                    error: Error?) {
        Task { @MainActor in
            if let error {
                self.connectionError = "Disconnected: \(error.localizedDescription)"
            }
            self.resetConnection()
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BLEManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else { return }
        guard let service = peripheral.services?.first(where: { $0.uuid == NUS_SERVICE_UUID }) else {
            // Device connected but no NUS — still discover all services for raw browsing
            peripheral.services?.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
            return
        }
        peripheral.discoverCharacteristics([NUS_RX_CHARACTERISTIC, NUS_TX_CHARACTERISTIC], for: service)
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didDiscoverCharacteristicsFor service: CBService,
                                error: Error?) {
        guard error == nil else { return }
        var foundRX = false
        var foundTX = false

        service.characteristics?.forEach { char in
            if char.uuid == NUS_RX_CHARACTERISTIC {
                Task { @MainActor in self.rxCharacteristic = char }
                foundRX = true
            }
            if char.uuid == NUS_TX_CHARACTERISTIC {
                peripheral.setNotifyValue(true, for: char)
                Task { @MainActor in self.txCharacteristic = char }
                foundTX = true
            }
        }

        if foundRX && foundTX {
            Task { @MainActor in self.connectionState = .ready }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didUpdateValueFor characteristic: CBCharacteristic,
                                error: Error?) {
        guard error == nil,
              characteristic.uuid == NUS_TX_CHARACTERISTIC,
              let data = characteristic.value,
              let text = String(data: data, encoding: .utf8) else { return }
        Task { @MainActor in self.appendReceived(text) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didWriteValueFor characteristic: CBCharacteristic,
                                error: Error?) {
        if let error {
            Task { @MainActor in
                self.connectionError = "Write error: \(error.localizedDescription)"
            }
        }
    }
}
