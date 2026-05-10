import SwiftUI

struct VPNStatusView: View {
    @StateObject private var service = VPNStatusService()

    var body: some View {
        if let vpn = service.activeConnection {
            VPNRow(vpn: vpn)
        } else {
            Text("Not Connected")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct VPNRow: View {
    let vpn: VPNConnection

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(vpn.isConnected ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: 7, height: 7)

            VStack(alignment: .leading, spacing: 2) {
                LabeledValue(label: "Name", value: vpn.name)
                LabeledValue(label: "Type", value: vpn.type.rawValue)
            }
        }
        .padding(.vertical, 1)
    }
}

private struct LabeledValue: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 4) {
            Text("\(label):")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout)
                .fontWeight(.medium)
                .lineLimit(1)
        }
    }
}
