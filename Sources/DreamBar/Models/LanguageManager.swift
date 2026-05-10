//
//  LanguageManager.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case system = "System"
    case english = "en"
    case russian = "ru"
    
    var id: String { self.rawValue }
    
    var displayName: String {
        switch self {
        case .system: return "System"
        case .english: return "English"
        case .russian: return "Русский"
        }
    }
}

final class LanguageManager: ObservableObject {
    static let shared = LanguageManager()

    // SPM's Bundle.module for executables looks at Bundle.main.bundleURL (app root),
    // but the bundle lives in Contents/Resources/ so we do the lookup ourselves.
    private static let resourceBundle: Bundle = {
        let name = "DreamBar_DreamBar.bundle"
        if let url = Bundle.main.resourceURL?.appendingPathComponent(name),
           let b = Bundle(url: url) { return b }
        if let url = Bundle.main.bundleURL.appendingPathComponent(name) as URL?,
           let b = Bundle(url: url) { return b }
        return .module
    }()
    
    @AppStorage("appLanguage") private var storedLanguage: String = AppLanguage.system.rawValue
    
    @Published var currentLanguage: AppLanguage = .system {
        didSet {
            storedLanguage = currentLanguage.rawValue
            UserDefaults.standard.set([currentLanguage == .system ? nil : currentLanguage.rawValue].compactMap { $0 }, forKey: "AppleLanguages")
            UserDefaults.standard.synchronize()
        }
    }
    
    var currentLanguageBinding: Binding<AppLanguage> {
        Binding(
            get: { self.currentLanguage },
            set: { self.currentLanguage = $0 }
        )
    }
    
    init() {
        if let lang = AppLanguage(rawValue: storedLanguage) {
            self.currentLanguage = lang
        }
    }
    
    func localizedString(_ key: String) -> String {
        if currentLanguage == .system {
            return NSLocalizedString(key, bundle: Self.resourceBundle, comment: "")
        }
        
        guard let path = Self.resourceBundle.path(forResource: currentLanguage.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            return NSLocalizedString(key, bundle: Self.resourceBundle, comment: "")
        }
        
        return bundle.localizedString(forKey: key, value: nil, table: nil)
    }
}

// SwiftUI Environment Key for Language
struct LanguageEnvironmentKey: EnvironmentKey {
    static let defaultValue: AppLanguage = LanguageManager.shared.currentLanguage
}

extension EnvironmentValues {
    var appLanguage: AppLanguage {
        get { self[LanguageEnvironmentKey.self] }
        set { self[LanguageEnvironmentKey.self] = newValue }
    }
}

// A view modifier to force the locale of a view based on the selected language
struct LocalizedViewModifier: ViewModifier {
    @ObservedObject var languageManager = LanguageManager.shared
    
    func body(content: Content) -> some View {
        content
            .environment(\.locale, languageManager.currentLanguage == .system ? Locale.current : Locale(identifier: languageManager.currentLanguage.rawValue))
            .environment(\.appLanguage, languageManager.currentLanguage)
            // A hack to force view update when language changes
            .id(languageManager.currentLanguage.rawValue)
    }
}

extension View {
    func applyAppLanguage() -> some View {
        self.modifier(LocalizedViewModifier())
    }
}

// Custom LocalizedStringKey extension to use our manager
extension String {
    var localized: String {
        LanguageManager.shared.localizedString(self)
    }
}
