import SwiftUI

/// The saved places. A new favorite starts in edit mode so it can be named right away; later
/// the pencil (on hover) or the context menu renames it.
struct FavoritesSection: View {
    let model: AppModel
    /// Scrolls the sidebar to a favorite.
    let reveal: (Favorite.ID) -> Void
    @State private var editingID: Favorite.ID?

    var body: some View {
        Collapsible("Favorites", expanded: true) {
            Button {
                withAnimation(.calm) { editingID = model.addFavorite()?.id }
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(.circle)
            .disabled(model.spot == nil)
            .help("Save current location")
            .accessibilityLabel("Save current location")
        } content: {
            VStack(spacing: 4) {
                if model.favorites.isEmpty {
                    Text("Save the current location with +.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                        .transition(.opacity)
                }
                ForEach(model.favorites) { favorite in
                    Group {
                        if editingID == favorite.id {
                            FavoriteNameField(name: favorite.name, appeared: {
                                // After the row has faded in; before that the list is not at full height.
                                Task {
                                    try? await Task.sleep(for: .milliseconds(350))
                                    reveal(favorite.id)
                                }
                            }) { newName in
                                // Ignore a late call from a field that is no longer the edited one.
                                guard editingID == favorite.id else { return }
                                if let newName { model.renameFavorite(favorite, to: newName) }
                                editingID = nil
                            }
                        } else {
                            FavoriteRow(model: model, favorite: favorite) {
                                model.play(.pick)
                                editingID = favorite.id
                            }
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
            }
        }
    }
}

/// One favorite: a click chooses the place.
private struct FavoriteRow: View {
    let model: AppModel
    let favorite: Favorite
    let rename: () -> Void
    @State private var isHovered = false

    var body: some View {
        let selected = model.spot == favorite.spot
        HStack(spacing: 0) {
            Button {
                model.select(favorite.spot, name: favorite.name)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "star.fill")
                        .foregroundStyle(LinearGradient.brand)
                    Text(favorite.name)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.leading, 14)
                .padding(.vertical, 9)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAction(named: "Rename", rename)

            Button(action: rename) {
                Image(systemName: "pencil")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .opacity(isHovered ? 1 : 0)
            .help("Rename")
            .accessibilityHidden(true)
        }
        .background(selected ? Color.brand.opacity(0.18) : Color.primary.opacity(0.06), in: .capsule)
        .animation(.calm, value: selected)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Rename", action: rename)
            Button("Delete", role: .destructive) {
                withAnimation(.calm) { model.removeFavorite(favorite) }
            }
        }
    }
}

/// The name of a favorite while it is edited. Return or a click elsewhere keeps the new name,
/// Escape discards it.
private struct FavoriteNameField: View {
    /// Called once the edit ends, with the new name or `nil` if it was discarded.
    let finish: (String?) -> Void
    let appeared: () -> Void
    @State private var draft: String
    @FocusState private var isFocused: Bool

    init(name: String, appeared: @escaping () -> Void, finish: @escaping (String?) -> Void) {
        self.appeared = appeared
        self.finish = finish
        self._draft = State(initialValue: name)
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "star.fill")
                .foregroundStyle(LinearGradient.brand)
            TextField("Name", text: $draft)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .onSubmit { finish(draft) }
                .onExitCommand { finish(nil) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.06), in: .capsule)
        .overlay(Capsule().strokeBorder(Color.brand, lineWidth: 1.5))
        .onAppear {
            isFocused = true
            appeared()
        }
        .onChange(of: isFocused) { wasFocused, focused in
            if wasFocused && !focused { finish(draft) }
        }
    }
}
