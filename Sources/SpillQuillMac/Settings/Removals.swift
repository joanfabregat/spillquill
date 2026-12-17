import Observation
import SwiftUI

/// Something the user removed from a list, and where it was.
@MainActor
final class Removal<Item> {
    let item: Item
    let index: Int

    init(item: Item, index: Int) {
        self.item = item
        self.index = index
    }
}

/// What can still be put back, the latest last.
@MainActor
@Observable
final class Removals<Item> {
    private(set) var all: [Removal<Item>] = []

    func add(_ item: Item, at index: Int) { all.append(Removal(item: item, index: index)) }

    /// False if it has been put back already.
    func take(_ removal: Removal<Item>) -> Bool {
        guard let position = all.lastIndex(where: { $0 === removal }) else { return false }
        all.remove(at: position)
        return true
    }

    func forget() { all = [] }
}

extension View {
    /// Shows what was removed last, with a button to put it back. Command-Z does the same.
    /// `isTyping` is the focus of the text fields on the page.
    func undoesRemovals<Item>(
        _ removals: Removals<Item>, isTyping: FocusState<Bool>.Binding,
        name: @escaping (Item) -> String, restore: @escaping (Removal<Item>) -> Void
    ) -> some View {
        modifier(RemovalUndo(removals: removals, isTyping: isTyping, name: name, restore: restore))
    }
}

private struct RemovalUndo<Item>: ViewModifier {
    let removals: Removals<Item>
    let isTyping: FocusState<Bool>.Binding
    let name: (Item) -> String
    let restore: (Removal<Item>) -> Void
    @Environment(\.undoManager) private var undoManager

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let last = removals.all.last {
                    HStack {
                        Text("Removed “\(name(last.item))”").lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Undo", systemImage: "arrow.uturn.backward") {
                            undoManager?.removeAllActions(withTarget: last)
                            restore(last)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.bar)
                }
            }
            .onChange(of: removals.all.count) { before, now in
                guard now > before, let last = removals.all.last else { return }
                // A text field with the cursor in it keeps Command-Z for its own text.
                isTyping.wrappedValue = false
                undoManager?.registerUndo(withTarget: last) { removal in
                    MainActor.assumeIsolated { restore(removal) }
                }
            }
            // Otherwise Command-Z on another page would change a list that is out of sight.
            .onDisappear {
                for removal in removals.all { undoManager?.removeAllActions(withTarget: removal) }
                removals.forget()
            }
    }
}
