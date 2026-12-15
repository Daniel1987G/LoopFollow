// LoopFollow
// InfoTableView.swift

import SwiftUI

/// The table scrolls row by row: when scrolling ends, the top row sits at the top edge,
/// and rows that only partly fit are hidden until the next scroll.
struct InfoTableView: View {
    @ObservedObject var infoManager: InfoManager
    var timeZoneOverride: String?
    @ObservedObject private var retro = RetroSelection.shared

    @ScaledMetric(relativeTo: .body) private var fontSize: CGFloat = 17
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 21
    @Environment(\.displayScale) private var displayScale

    @State private var rowHeights: [Int: CGFloat] = [:]
    @State private var scrollOffset: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0
    @State private var isScrolling = false

    private struct Row: Identifiable {
        let id: Int
        let name: String
        let value: String
        let valueColor: Color?
        var endText: String? = nil
        var finalEndText: String? = nil
    }

    private static let timeZoneRowID = -1
    /// How much of a row's bottom edge may be cut off while it still counts as whole; the text sits above it.
    private static let bottomTolerance: CGFloat = 3

    private var rows: [Row] {
        var rows: [Row] = []
        if let tz = timeZoneOverride {
            rows.append(Row(id: Self.timeZoneRowID, name: "Time Zone", value: tz, valueColor: nil))
        }
        for item in infoManager.visibleRows {
            if let snapshot = retro.snapshot {
                // Scrubbing: the value at the scrubbed time, or "—" when unknown.
                let retroRow = InfoType(rawValue: item.id).flatMap { snapshot.rows[$0] }
                rows.append(displayRow(id: item.id, name: item.name, value: retroRow?.value ?? "", numericValue: retroRow?.numericValue))
            } else {
                rows.append(displayRow(id: item.id, name: item.name, value: item.value, numericValue: item.numericValue))
            }
        }
        return rows
    }

    /// Local display only: the source ages, stored timestamps and alarm inputs
    /// retain their original meaning, including when scrubbing the chart.
    private func displayRow(id: Int, name: String, value: String, numericValue: Double?) -> Row {
        guard let type = InfoType(rawValue: id) else {
            return Row(id: id, name: name, value: value, valueColor: color(for: id, numericValue: numericValue))
        }

        let label = GermanInfoDisplay.label(for: type) ?? name
        if type == .sage || type == .cage {
            let lifetime = GermanInfoDisplay.lifetime(for: type, ageDays: numericValue)
            // Do not display a stored timestamp if the current data or retro row is missing.
            guard let lifetime else {
                return Row(id: id, name: label, value: "", valueColor: nil)
            }
            let reference = retro.snapshot?.date ?? Date()
            let insertTime = type == .sage ? Storage.shared.sageInsertTime.value : Storage.shared.cageInsertTime.value
            if let dated = GermanInfoDisplay.datedLifetime(for: type, insertTime: insertTime, at: reference) {
                let zone = timeZoneOverride.flatMap { TimeZone(identifier: $0) } ?? .current
                return Row(id: id, name: label, value: dated.lifetime.text, valueColor: dated.lifetime.color,
                           endText: GermanInfoDisplay.endText(for: dated.regularEndDate, at: reference, timeZone: zone),
                           finalEndText: GermanInfoDisplay.endText(for: dated.finalEndDate, at: reference, timeZone: zone))
            }
            return Row(id: id, name: label, value: lifetime.text, valueColor: lifetime.color)
        }
        return Row(id: id, name: label, value: value, valueColor: color(for: id, numericValue: numericValue))
    }

    var body: some View {
        let rows = rows
        let heights = rows.map { rowHeights[$0.id] ?? rowHeight }

        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        rowView(row, showsSeparator: index < rows.count - 1)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeights[row.id] = $0 }
                    }
                }
                .scrollTargetLayout()

                Color.clear.frame(height: endSpace(heights))
            }
        }
        .scrollTargetBehavior(.viewAligned)
        .onScrollGeometryChange(for: [CGFloat].self) { geometry in
            [geometry.contentOffset.y + geometry.contentInsets.top, geometry.containerSize.height]
        } action: { _, values in
            scrollOffset = values[0]
            viewportHeight = values[1]
        }
        .onScrollPhaseChange { _, phase in
            isScrolling = phase.isScrolling
        }
        .mask(alignment: .top) {
            let visible = wholeRows(heights)
            Rectangle()
                .frame(height: max(visible.upperBound - visible.lowerBound, 0))
                .offset(y: visible.lowerBound)
                .animation(.easeOut(duration: 0.15), value: visible)
        }
        .background {
            if retro.snapshot != nil {
                RetroCardBackground()
            }
        }
    }

    /// Space below the last row so that the end of the table also stops with a row at the top edge.
    private func endSpace(_ heights: [CGFloat]) -> CGFloat {
        guard viewportHeight > 0, heights.reduce(0, +) > viewportHeight else { return 0 }
        var fitting: CGFloat = 0
        for height in heights.reversed() {
            if fitting + height > viewportHeight + Self.bottomTolerance { break }
            fitting += height
        }
        return max(viewportHeight - fitting, 0)
    }

    /// The part of the viewport, from its top edge, covered by rows that fit whole. While scrolling, the whole viewport.
    private func wholeRows(_ heights: [CGFloat]) -> ClosedRange<CGFloat> {
        let full: ClosedRange<CGFloat> = 0 ... max(viewportHeight, 0)
        guard !isScrolling, viewportHeight > 0 else { return full }
        var top: CGFloat = 0
        var first: CGFloat?
        var last: CGFloat?
        for height in heights {
            let bottom = top + height
            if top >= scrollOffset - 0.5, bottom <= scrollOffset + viewportHeight + Self.bottomTolerance {
                if first == nil { first = top }
                last = bottom
            }
            top = bottom
        }
        guard let first, let last else { return full }
        return (first - scrollOffset) ... (last - scrollOffset)
    }

    /// Threshold-based color for a row's value, or nil to use the default color.
    private func color(for id: Int, numericValue: Double?) -> Color? {
        guard let numericValue,
              let type = InfoType(rawValue: id),
              let config = type.colorConfig
        else { return nil }
        return Storage.shared.infoDisplayItems.value.item(for: type)?
            .coloring.color(for: numericValue, direction: config.direction)
    }

    private func rowView(_ row: Row, showsSeparator: Bool) -> some View {
        // Show a placeholder for any field that has no value yet,
        // so the row reads as "no data" rather than appearing empty.
        let displayValue = row.value.isEmpty ? "—" : row.value

        return Group {
            if let endText = row.endText, let finalEndText = row.finalEndText {
                // Keep both deadlines on one compact line below the name and
                // remaining lifetime. The star denotes the end including grace.
                VStack(spacing: 0) {
                    HStack(spacing: 4) {
                        Text(row.name)
                        Spacer(minLength: 4)
                        Text(displayValue)
                            .foregroundStyle(row.valueColor ?? .primary)
                    }
                    HStack(spacing: 4) {
                        Text(endText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel("Reguläres Ende: \(endText)")
                        Text(finalEndText + "*")
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .accessibilityLabel("Ende inklusive Kulanzzeit: \(finalEndText)")
                    }
                    .font(.system(size: fontSize * 0.85))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(row.name)
                        Spacer()
                        rowValue(row, displayValue: displayValue)
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        Text(row.name)
                        rowValue(row, displayValue: displayValue)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
        }
        .font(.system(size: fontSize))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(minHeight: row.endText == nil ? rowHeight : rowHeight + fontSize)
        .padding(.horizontal, 8)
        .overlay(alignment: .bottom) {
            if showsSeparator {
                Rectangle()
                    .fill(Color(uiColor: .separator))
                    .frame(height: 1 / displayScale)
                    .padding(.horizontal, 8)
            }
        }
    }

    private func rowValue(_ row: Row, displayValue: String) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(displayValue)
                .foregroundStyle(row.valueColor ?? .primary)
            if let endText = row.endText {
                Text(endText)
                    .font(.system(size: fontSize * 0.85))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .multilineTextAlignment(.trailing)
    }
}


/// Presentation for this user's configured G7 (10 days + 12 hours grace)
/// and Medtrum patch (extended mode: 112 hours regular, 8 hours grace). Estimates from recorded insertion ages,
/// not device-reported expiry or alarm thresholds.
enum GermanInfoDisplay {
    struct Lifetime: Equatable {
        let text: String
        let color: Color
    }

    struct DatedLifetime: Equatable {
        let lifetime: Lifetime
        let endDate: Date
        let regularEndDate: Date
        let finalEndDate: Date
    }

    static func hours(for type: InfoType) -> (regular: Double, total: Double)? {
        switch type {
        case .sage: return (240, 252)
        case .cage: return (112, 120)
        default: return nil
        }
    }

    // Derive both displayed remaining time and its corresponding deadline
    // from the same insertion timestamp. In grace, use the end of grace.
    static func datedLifetime(for type: InfoType, insertTime: TimeInterval, at reference: Date) -> DatedLifetime? {
        guard insertTime.isFinite, insertTime > 0,
              reference.timeIntervalSince1970.isFinite,
              insertTime <= reference.timeIntervalSince1970,
              let limits = hours(for: type)
        else { return nil }

        let ageSeconds = reference.timeIntervalSince1970 - insertTime
        guard let lifetime = lifetime(for: type, ageDays: ageSeconds / 86400) else { return nil }
        let regularEndDate = Date(timeIntervalSince1970: insertTime + limits.regular * 3600)
        let finalEndDate = Date(timeIntervalSince1970: insertTime + limits.total * 3600)
        let endDate = ageSeconds >= limits.regular * 3600 ? finalEndDate : regularEndDate
        return DatedLifetime(lifetime: lifetime, endDate: endDate, regularEndDate: regularEndDate, finalEndDate: finalEndDate)
    }

    static func endText(for endDate: Date, at reference: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "dd.MM. HH:mm"
        return formatter.string(from: endDate)
    }

    static func label(for type: InfoType) -> String? {
        switch type {
        case .iob: return "Aktives Insulin"
        case .cob: return "Aktive KH"
        case .basal: return "Basalrate"
        case .battery: return "iPhone-Akku"
        case .pump: return "Reservoir"
        case .sage: return "Sensor"
        case .cage: return "Patch"
        default: return nil
        }
    }

    static func lifetime(for type: InfoType, ageDays: Double?) -> Lifetime? {
        guard let ageDays, ageDays.isFinite, ageDays >= 0 else { return nil }
        let ageHours = ageDays * 24
        guard ageHours.isFinite, let limits = hours(for: type) else { return nil }

        switch type {
        case .sage:
            let regular = limits.regular - ageHours
            if regular <= 0 {
                let grace = limits.total - ageHours
                guard grace > 0 else { return Lifetime(text: "Abgelaufen", color: .red) }
                return Lifetime(text: duration(grace) + "*", color: .red)
            }
            let color: Color = regular < 24 ? .red : regular <= 48 ? .yellow : .green
            return Lifetime(text: duration(regular), color: color)
        case .cage:
            let remaining = limits.regular - ageHours
            if remaining <= 0 {
                let grace = limits.total - ageHours
                guard grace > 0 else { return Lifetime(text: "Abgelaufen", color: .red) }
                return Lifetime(text: duration(grace) + "*", color: .red)
            }
            let color: Color = remaining <= 24 ? .red : remaining <= 36 ? .yellow : .green
            return Lifetime(text: duration(remaining), color: color)
        default:
            return nil
        }
    }

    private static func duration(_ hours: Double) -> String {
        // Show days/hours from 24h onward; below 24h show hours/minutes.
        // Round down, allowing only for negligible floating-point conversion noise.
        let minutes = Int((hours * 60 + 1e-9).rounded(.down))
        if minutes == 0 { return "<1m" }
        if minutes < 60 { return "\(minutes)m" }
        let whole = minutes / 60
        if whole < 24 { return "\(whole)h \(minutes % 60)m" }
        return "\(whole / 24)d \(whole % 24)h"
    }
}
