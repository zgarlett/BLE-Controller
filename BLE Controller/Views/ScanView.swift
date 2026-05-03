import SwiftUI
import CoreBluetooth

struct ScanView: View {
    @StateObject private var ble = BLEManager()
    @State private var selectedDevice: DiscoveredPeripheral?
    @State private var showTerminal = false

    var body: some View {
        NavigationStack {
            Group {
                if ble.centralState == .poweredOn {
                    deviceList
                } else {
                    bluetoothUnavailableView
                }
            }
            .navigationTitle("BLE Scanner")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    scanButton
                }
            }
            .navigationDestination(isPresented: $showTerminal) {
                if let device = selectedDevice {
                    TerminalView(device: device, ble: ble)
                }
            }
        }
        .onAppear {
            if ble.centralState == .poweredOn { ble.startScan() }
        }
        .onChange(of: ble.centralState) { _, state in
            if state == .poweredOn { ble.startScan() }
        }
    }

    private var deviceList: some View {
        List {
            if ble.discoveredPeripherals.isEmpty {
                ContentUnavailableView(
                    "Scanning...",
                    systemImage: "antenna.radiowaves.left.and.right",
                    description: Text("Looking for nearby BLE devices")
                )
            } else {
                let nusDevices = ble.discoveredPeripherals.filter { $0.isNUS }
                let otherDevices = ble.discoveredPeripherals.filter { !$0.isNUS }

                if !nusDevices.isEmpty {
                    Section("Nordic UART (NUS)") {
                        ForEach(nusDevices) { device in
                            deviceRow(device)
                        }
                    }
                }

                if !otherDevices.isEmpty {
                    Section("Other Devices") {
                        ForEach(otherDevices) { device in
                            deviceRow(device)
                        }
                    }
                }
            }
        }
        .animation(.default, value: ble.discoveredPeripherals.map { $0.id })
    }

    private func deviceRow(_ device: DiscoveredPeripheral) -> some View {
        Button {
            selectedDevice = device
            ble.connect(device)
            showTerminal = true
        } label: {
            DeviceRowView(device: device)
        }
        .buttonStyle(.plain)
    }

    private var scanButton: some View {
        Button {
            ble.isScanning ? ble.stopScan() : ble.startScan()
        } label: {
            Label(
                ble.isScanning ? "Stop" : "Scan",
                systemImage: ble.isScanning ? "stop.circle" : "arrow.clockwise"
            )
        }
    }

    private var bluetoothUnavailableView: some View {
        ContentUnavailableView(
            stateTitle,
            systemImage: "bluetooth",
            description: Text(stateDescription)
        )
    }

    private var stateTitle: String {
        switch ble.centralState {
        case .poweredOff:     return "Bluetooth Off"
        case .unauthorized:   return "Bluetooth Unauthorized"
        case .unsupported:    return "Bluetooth Unsupported"
        case .resetting:      return "Bluetooth Resetting"
        default:              return "Bluetooth Unavailable"
        }
    }

    private var stateDescription: String {
        switch ble.centralState {
        case .poweredOff:     return "Turn on Bluetooth in Settings to scan for devices."
        case .unauthorized:   return "Allow Bluetooth access in Settings > Privacy > Bluetooth."
        case .unsupported:    return "This device does not support Bluetooth LE."
        default:              return "Please wait or restart the app."
        }
    }
}
