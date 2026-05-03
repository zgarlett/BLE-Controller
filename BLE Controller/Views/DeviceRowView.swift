import SwiftUI
import CoreBluetooth

struct DeviceRowView: View {
    @ObservedObject var device: DiscoveredPeripheral

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: device.isNUS ? "antenna.radiowaves.left.and.right" : "cpu")
                .font(.title2)
                .foregroundStyle(device.isNUS ? .blue : .secondary)
                .frame(width: 36)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(device.name)
                        .font(.headline)
                    if device.isNUS {
                        Text("NUS")
                            .font(.caption2.bold())
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.blue.opacity(0.15))
                            .foregroundStyle(.blue)
                            .clipShape(Capsule())
                    }
                }
                Text(device.peripheral.identifier.uuidString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            RSSIIndicator(rssi: device.rssi)
        }
        .padding(.vertical, 4)
    }
}

struct RSSIIndicator: View {
    let rssi: Int

    private var bars: Int {
        switch rssi {
        case (-60)...: return 4
        case (-70)...: return 3
        case (-80)...: return 2
        default:     return 1
        }
    }

    private var color: Color {
        switch bars {
        case 4: return .green
        case 3: return .yellow
        case 2: return .orange
        default: return .red
        }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(1...4, id: \.self) { bar in
                RoundedRectangle(cornerRadius: 2)
                    .frame(width: 4, height: CGFloat(bar) * 5)
                    .foregroundStyle(bar <= bars ? color : Color.secondary.opacity(0.3))
            }
        }
        .overlay(alignment: .bottom) {
            Text("\(rssi)")
                .font(.system(size: 7))
                .foregroundStyle(.secondary)
                .offset(y: 12)
        }
        .padding(.bottom, 12)
    }
}
