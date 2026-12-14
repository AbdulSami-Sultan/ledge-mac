import Foundation

/// Files the user has parked on the shelf. Stores references to the original files
/// (nothing is copied) and remembers them across launches.
@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [URL] = [] {
        didSet { save() }
    }

    private let defaultsKey = "ShelfItemPaths"

    init() {
        guard !DemoMode.isOn else { return }
        let paths = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
        items = paths
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ urls: [URL]) {
        for url in urls where url.isFileURL && !items.contains(url) {
            items.append(url)
        }
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
    }

    func clear() {
        items.removeAll()
    }

    private func save() {
        guard !DemoMode.isOn else { return }
        UserDefaults.standard.set(items.map(\.path), forKey: defaultsKey)
    }
}
