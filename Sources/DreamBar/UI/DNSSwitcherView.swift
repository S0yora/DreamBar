import SwiftUI

struct DNSSwitcherView: View {
    @StateObject private var dnsService = DNSService()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Current DNS header row
            HStack(spacing: 8) {
                if dnsService.isChanging {
                    ProgressView().scaleEffect(0.6)
                } else {
                    Image(systemName: dnsService.status.currentProvider.iconName)
                        .font(.system(size: 13))
                        .foregroundStyle(providerColor(dnsService.status.currentProvider))
                        .frame(width: 18)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(dnsService.status.currentProvider.rawValue.localized)
                        .font(.callout).fontWeight(.semibold)
                    if !dnsService.status.currentDNS.isEmpty
                       && dnsService.status.currentProvider != .automatic {
                        Text(dnsService.status.currentDNS.prefix(2).joined(separator: " · "))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                Spacer()
                Circle()
                    .fill(Color.green)
                    .frame(width: 7, height: 7)
            }
            .padding(.bottom, 4)

            // Status messages
            if let msg = dnsService.successMessage {
                statusBanner(msg, icon: "checkmark.circle.fill", color: .green)
            }
            if let err = dnsService.errorMessage {
                statusBanner(err, icon: "exclamationmark.triangle.fill", color: .red)
            }

            // Quick-switch provider list
            VStack(spacing: 2) {
                ForEach(DNSProvider.allCases.filter { $0 != .custom }) { provider in
                    providerRow(provider)
                }
            }

            Text("Requires administrator password to apply changes.".localized)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .italic()
                .padding(.top, 2)
        }
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private func providerRow(_ provider: DNSProvider) -> some View {
        let isActive = dnsService.status.currentProvider == provider

        Button {
            Task { await dnsService.switchTo(provider: provider) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: provider.iconName)
                    .font(.system(size: 13))
                    .foregroundStyle(providerColor(provider))
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 0) {
                    Text(provider.rawValue.localized)
                        .font(.callout)
                        .fontWeight(isActive ? .semibold : .regular)
                    Text(provider.description.localized)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if isActive {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(providerColor(provider))
                }

                if provider != .automatic {
                    Text(provider.primaryDNS)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isActive
                          ? providerColor(provider).opacity(0.12)
                          : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(isActive ? providerColor(provider).opacity(0.4) : Color.clear,
                            lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(dnsService.isChanging || isActive)
        .opacity(dnsService.isChanging && !isActive ? 0.5 : 1)
    }

    private func statusBanner(_ text: String, icon: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).font(.caption2).foregroundStyle(color)
            Spacer()
        }
        .padding(6)
        .background(color.opacity(0.1))
        .cornerRadius(6)
    }

    private func providerColor(_ provider: DNSProvider) -> Color {
        switch provider {
        case .automatic: return .secondary
        case .google:    return .blue
        case .cloudflare:return .orange
        case .quad9:     return .purple
        case .openDns:   return .cyan
        case .adguard:   return .green
        case .custom:    return .red
        }
    }
}
