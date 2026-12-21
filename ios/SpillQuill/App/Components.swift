import SwiftUI

/// The main action of a screen.
struct PrimaryButton: View {
    let title: String
    var isWorking = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title).opacity(isWorking ? 0 : 1)
                if isWorking { ProgressView().tint(Ink.background) }
            }
            .font(.headline)
            .foregroundStyle(Ink.background)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Ink.honey, in: .rect(cornerRadius: 17))
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
    }
}

struct SecondaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .font(.body)
            .foregroundStyle(Ink.text)
            .frame(maxWidth: .infinity, minHeight: 44)
            .buttonStyle(.plain)
    }
}

/// A colored square with a symbol, at the start of a settings row.
struct Tile: View {
    let symbol: String
    let color: Color
    var foreground = Color.white

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: 30, height: 30)
            .background(color, in: .rect(cornerRadius: 8))
    }
}

/// A short explanation under a list.
struct Explanation: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Ink.secondary).frame(width: 24)
            Text(text).font(.subheadline).foregroundStyle(Ink.secondary).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// The ink page behind lists and forms.
    func inkList() -> some View {
        scrollContentBackground(.hidden)
            .background(Ink.background)
            .listRowBackground(Ink.card)
            .toolbarBackground(Ink.background, for: .navigationBar)
    }

    func inkRow() -> some View { listRowBackground(Ink.card) }
}

extension Transcript {
    /// "Today at 18:42, written by Microsoft", and "on Apple Watch" for the Watch's.
    var caption: String {
        let time = createdAt.formatted(.dateTime.hour().minute())
        let day = Calendar.current.isDateInToday(createdAt) ? "Today"
            : Calendar.current.isDateInYesterday(createdAt) ? "Yesterday"
            : createdAt.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let place = device == .watch ? " on Apple Watch" : ""
        return "\(day) at \(time)\(place)" + (vendor.map { ", written by \($0.name)" } ?? "")
    }
}
