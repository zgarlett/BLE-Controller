import SwiftUI
import CoreBluetooth

struct TerminalView: View {
    let device: DiscoveredPeripheral
    @ObservedObject var ble: BLEManager

    @State private var input = ""
    @State private var showClearConfirm = false
    @FocusState private var inputFocused: Bool
    @Namespace private var bottomID

    var body: some View {
        VStack(spacing: 0) {
            statusBar
            Divider()
            messageLog
            Divider()
            inputBar
        }
        .navigationTitle(device.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 16) {
                    Button { showClearConfirm = true } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(ble.messages.isEmpty)

                    Button {
                        ble.disconnect()
                    } label: {
                        Text("Disconnect")
                            .foregroundStyle(.red)
                    }
                    .disabled(ble.connectionState == .disconnected)
                }
            }
        }
        .confirmationDialog("Clear all messages?", isPresented: $showClearConfirm) {
            Button("Clear", role: .destructive) { ble.messages.removeAll() }
        }
        .alert("Connection Error", isPresented: .init(
            get: { ble.connectionError != nil },
            set: { if !$0 { ble.connectionError = nil } }
        )) {
            Button("OK", role: .cancel) { ble.connectionError = nil }
        } message: {
            Text(ble.connectionError ?? "")
        }
    }

    // MARK: - Status bar

    private var statusBar: some View {
        HStack(spacing: 8) {
            Circle()
                .frame(width: 8, height: 8)
                .foregroundStyle(stateColor)

            Text(stateLabel)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer()

            if ble.connectionState == .connecting || ble.connectionState == .discovering {
                ProgressView()
                    .scaleEffect(0.7)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - Message log

    private var messageLog: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(ble.messages) { msg in
                        MessageBubble(message: msg)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(bottomID)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .onChange(of: ble.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(bottomID, anchor: .bottom)
                }
            }
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Input bar

    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField("Send command...", text: $input, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...4)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($inputFocused)
                .onSubmit { sendInput() }
                .disabled(ble.connectionState != .ready)

            Button(action: sendInput) {
                Image(systemName: "paperplane.fill")
                    .font(.title3)
            }
            .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || ble.connectionState != .ready)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - Helpers

    private func sendInput() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, ble.connectionState == .ready else { return }
        ble.send(trimmed)
        input = ""
    }

    private var stateColor: Color {
        switch ble.connectionState {
        case .ready:       return .green
        case .connected,
             .discovering: return .yellow
        case .connecting:  return .orange
        case .disconnected: return .red
        }
    }

    private var stateLabel: String {
        switch ble.connectionState {
        case .ready:        return "Connected — NUS ready"
        case .discovering:  return "Discovering services..."
        case .connecting:   return "Connecting..."
        case .connected:    return "Connected"
        case .disconnected: return "Disconnected"
        }
    }
}

// MARK: - Message bubble

struct MessageBubble: View {
    let message: TerminalMessage

    private var isSent: Bool { message.direction == .sent }

    var body: some View {
        HStack {
            if isSent { Spacer(minLength: 48) }
            VStack(alignment: isSent ? .trailing : .leading, spacing: 2) {
                Text(message.text)
                    .font(.system(.body, design: .monospaced))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(isSent ? Color.blue : Color(.secondarySystemGroupedBackground))
                    .foregroundStyle(isSent ? .white : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Text(message.timestamp, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if !isSent { Spacer(minLength: 48) }
        }
    }
}
