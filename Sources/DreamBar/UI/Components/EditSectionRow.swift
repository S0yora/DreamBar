//
//  EditSectionRow.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import SwiftUI

/// One row in the "Edit Sections" reorder list.
///
/// The whole row is the drag source and drop target so the user doesn't have
/// to aim at a small handle. Eye toggle stays a Button so taps on it are not
/// interpreted as drag starts.
struct EditSectionRow: View {
    let section: StatSection
    let isHidden: Bool
    let isDropTarget: Bool
    let onToggle: () -> Void
    let onDropped: (StatSection) -> Void
    let onTargetChanged: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .frame(width: 16)
            Text(section.displayName)
                .foregroundStyle(.primary)
            Spacer()
            Button(action: onToggle) {
                Image(systemName: isHidden ? "eye.slash" : "eye")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .contentShape(Rectangle())
        .background(isDropTarget ? Color.accentColor.opacity(0.18) : Color.clear)
        .draggable(section)
        .dropDestination(for: StatSection.self) { items, _ in
            guard let dropped = items.first else { return false }
            onDropped(dropped)
            return true
        } isTargeted: { hovering in
            onTargetChanged(hovering)
        }
    }
}
