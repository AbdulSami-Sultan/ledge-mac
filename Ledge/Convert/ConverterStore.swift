import AppKit

/// Settings and results for the Convert tab. Conversions run off the main thread, one at a time.
@MainActor
final class ConverterStore: ObservableObject {
    struct Job: Identifiable {
        enum State {
            case working
            case done(ConversionOutput)
            case failed(String)
        }

        let id = UUID()
        let source: URL
        var state: State = .working
    }

    @Published var format: ImageFormat { didSet { save() } }
    @Published var quality: Double { didSet { save() } }
    @Published var maxSize: MaxImageSize { didSet { save() } }
    @Published var keepMetadata: Bool { didSet { save() } }

    @Published private(set) var jobs: [Job] = []
    @Published private(set) var isWorking = false

    private var sources: [URL] = []
    private var lastRunSettings: ConversionSettings?
    private var runID = UUID()
    private let defaults = UserDefaults.standard

    init() {
        let savedFormat = defaults.string(forKey: "ConvertFormat").flatMap(ImageFormat.init)
        format = savedFormat.flatMap { ImageFormat.writable.contains($0) ? $0 : nil } ?? .jpeg
        quality = defaults.object(forKey: "ConvertQuality") as? Double ?? 0.8
        maxSize = MaxImageSize(rawValue: defaults.integer(forKey: "ConvertMaxSize")) ?? .original
        keepMetadata = defaults.bool(forKey: "ConvertKeepMetadata")
    }

    var settings: ConversionSettings {
        ConversionSettings(format: format, quality: quality, maxSize: maxSize, keepMetadata: keepMetadata)
    }

    /// The last batch was converted with different settings than the current ones.
    var canConvertAgain: Bool {
        !sources.isEmpty && !isWorking && lastRunSettings != settings
    }

    /// Converts every image in `urls` with the current settings. Non-images are ignored.
    func convert(_ urls: [URL]) {
        let images = urls.filter(ImageConverter.isImage)
        guard !images.isEmpty else { return }
        sources = images
        run()
    }

    func convertAgain() {
        run()
    }

    func chooseImages() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.prompt = "Convert"
        NSApp.activate()
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor in self?.convert(urls) }
        }
    }

    func clear() {
        runID = UUID()
        sources = []
        jobs = []
        isWorking = false
        lastRunSettings = nil
    }

    var finishedOutputs: [URL] {
        jobs.compactMap { job in
            if case .done(let output) = job.state { return output.url }
            return nil
        }
    }

    private func run() {
        let settings = settings
        let sources = sources
        let runID = UUID()
        self.runID = runID
        lastRunSettings = settings
        isWorking = true
        jobs = sources.map { Job(source: $0) }

        Task {
            for (index, url) in sources.enumerated() {
                let result = await Task.detached(priority: .userInitiated) {
                    Result { try ImageConverter.convert(url, settings: settings) }
                }.value
                guard self.runID == runID else { return } // superseded by a newer run
                switch result {
                case .success(let output): jobs[index].state = .done(output)
                case .failure(let error): jobs[index].state = .failed(error.localizedDescription)
                }
            }
            isWorking = false
        }
    }

    private func save() {
        defaults.set(format.rawValue, forKey: "ConvertFormat")
        defaults.set(quality, forKey: "ConvertQuality")
        defaults.set(maxSize.rawValue, forKey: "ConvertMaxSize")
        defaults.set(keepMetadata, forKey: "ConvertKeepMetadata")
    }
}
