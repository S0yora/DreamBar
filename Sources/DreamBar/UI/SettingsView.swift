//
//  SettingsView.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var menuBarState: MenuBarState

    @State private var updateAvailable: Bool = false
    @State private var latestVersionURL: URL?
    @State private var isChecking: Bool = false

    private let appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    private let githubURL = URL(string: "https://github.com/S0yora/DreamBar")!
    private let releasesAPI = URL(string: "https://api.github.com/repos/S0yora/DreamBar/releases/latest")!

    var body: some View {
        Form {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("DreamBar")
                            .font(.title3)
                            .fontWeight(.semibold)
                        Text(String(format: "Version %@ — by S0yora".localized, appVersion))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if updateAvailable, let url = latestVersionURL {
                        Link("Update Available".localized, destination: url)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.red)
                            .clipShape(.rect(cornerRadius: 6))
                    } else if isChecking {
                        ProgressView().controlSize(.small).padding(.horizontal, 8)
                    } else {
                        Button("Check for Updates".localized) { checkForUpdates() }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("Behavior".localized) {
                Toggle("Launch at Login".localized, isOn: $menuBarState.autoLaunchEnabled)
                
                Picker("Language".localized, selection: LanguageManager.shared.currentLanguageBinding) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
            }

            Section("Appearance".localized) {
                Picker("Display Mode".localized, selection: $menuBarState.displayMode) {
                    Text("Both".localized).tag(DisplayMode.both)
                    Text("Download".localized).tag(DisplayMode.downloadOnly)
                    Text("Upload".localized).tag(DisplayMode.uploadOnly)
                }
                .pickerStyle(.segmented)
                
                Picker("Indicator Style".localized, selection: $menuBarState.indicatorStyle) {
                    Text("Arrows".localized).tag(IndicatorStyle.arrows)
                    Text("Dots".localized).tag(IndicatorStyle.dots)
                    Text("None".localized).tag(IndicatorStyle.none)
                }
                
                Toggle("Colored Indicators".localized, isOn: $menuBarState.isColored)
                
                HStack {
                    Text("Window Height".localized)
                    Slider(value: $menuBarState.panelHeight, in: 300...900, step: 10)
                    Text("\(Int(menuBarState.panelHeight))")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
            }

            Section("Format".localized) {
                Picker("Unit Type".localized, selection: $menuBarState.unitType) {
                    Text("Bytes (MB/s)".localized).tag(UnitType.bytes)
                    Text("Bits (Mbps)".localized).tag(UnitType.bits)
                }
                .pickerStyle(.segmented)
                Picker("Fixed Scale".localized, selection: $menuBarState.fixedUnit) {
                    Text("Automatic".localized).tag(FixedUnit.auto)
                    Text("KB/s".localized).tag(FixedUnit.kb)
                    Text("MB/s".localized).tag(FixedUnit.mb)
                }
            }

            Section("Typography".localized) {
                Grid(alignment: .leading, verticalSpacing: 10) {
                    GridRow {
                        Text("Font Size".localized).gridColumnAlignment(.leading)
                        Slider(value: Binding(
                            get: { menuBarState.fontSize },
                            set: {
                                menuBarState.fontSize = round($0)
                                menuBarState.refreshIconForSettingsChange()
                            }
                        ), in: 9...16)
                            .frame(maxWidth: 200)
                        Text("\(Int(menuBarState.fontSize)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 50, alignment: .trailing)
                    }
                    GridRow {
                        Text("Line Spacing".localized)
                        Slider(value: Binding(
                            get: { menuBarState.textSpacing },
                            set: {
                                menuBarState.textSpacing = round($0)
                                menuBarState.refreshIconForSettingsChange()
                            }
                        ), in: -5...10)
                            .frame(maxWidth: 200)
                        Text("\(Int(menuBarState.textSpacing)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 50, alignment: .trailing)
                    }
                    GridRow {
                        Text("Kerning".localized)
                        Slider(value: Binding(
                            get: { menuBarState.characterSpacing },
                            set: {
                                menuBarState.characterSpacing = (round($0 * 2) / 2)
                                menuBarState.refreshIconForSettingsChange()
                            }
                        ), in: -2...5)
                            .frame(maxWidth: 200)
                        Text(String(format: "%.1f pt", menuBarState.characterSpacing == 0 ? 0.0 : menuBarState.characterSpacing))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 50, alignment: .trailing)
                    }
                    GridRow {
                        Text("Icon Spacing".localized)
                        Slider(value: Binding(
                            get: { menuBarState.iconTextSpacing },
                            set: {
                                menuBarState.iconTextSpacing = round($0 * 2) / 2
                                menuBarState.refreshIconForSettingsChange()
                            }
                        ), in: 0...12)
                            .frame(maxWidth: 200)
                        Text(String(format: "%.1f pt", menuBarState.iconTextSpacing))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 50, alignment: .trailing)
                    }
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .center)
            }

            Section("About".localized) {
                Link("DreamBar on GitHub".localized, destination: githubURL)
                    .foregroundStyle(.blue)
            }
        }
        .formStyle(.grouped)
        .padding()
        .onAppear { checkForUpdates() }
    }

    private func checkForUpdates() {
        isChecking = true
        URLSession.shared.dataTask(with: releasesAPI) { data, _, _ in
            defer { DispatchQueue.main.async { self.isChecking = false } }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tagName = json["tag_name"] as? String,
                  let htmlUrlString = json["html_url"] as? String,
                  let htmlUrl = URL(string: htmlUrlString) else { return }
            DispatchQueue.main.async {
                let remoteVersion = tagName.replacingOccurrences(of: "v", with: "")
                let localVersion  = self.appVersion.replacingOccurrences(of: "v", with: "")
                if remoteVersion != localVersion {
                    self.updateAvailable = true
                    self.latestVersionURL = htmlUrl
                }
            }
        }.resume()
    }
}

// MARK: - Display modes shared between menu-bar state and settings UI

enum DisplayMode: String, CaseIterable, Identifiable {
    case both, downloadOnly, uploadOnly
    var id: Self { self }
}

enum UnitType: String, CaseIterable, Identifiable {
    case bytes, bits
    var id: Self { self }
}

enum FixedUnit: String, CaseIterable, Identifiable {
    case auto, kb, mb
    var id: Self { self }
}
