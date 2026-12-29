import UIKit
import AnixCore

/// Small pictures shown over the seek bar. Sheets are downloaded only while the viewer is seeking.
@MainActor
final class StoryboardPreview: ObservableObject {
    /// The episode has pictures, even if the needed one is still on its way.
    @Published private(set) var isAvailable = false
    @Published private(set) var image: UIImage?

    private let client: AnixClient
    private var storyboard: Storyboard?
    private var infoTask: Task<Void, Never>?
    private var sheetTask: Task<Void, Never>?
    private var loadingSheet: Int?
    private var wanted: Storyboard.Frame?
    private var shown: Storyboard.Frame?
    private var sheets: [Int: UIImage] = [:]
    /// Most recent last.
    private var sheetOrder: [Int] = []
    private var failures = 0

    init(client: AnixClient) {
        self.client = client
    }

    func load(releaseId: Int, sourceId: Int, position: Int) {
        reset()
        infoTask = Task { [weak self, client] in
            let value = try? await client.storyboard(releaseId: releaseId, sourceId: sourceId, position: position)
            guard !Task.isCancelled, let self, let value else { return }
            self.storyboard = value
            self.isAvailable = true
        }
    }

    func reset() {
        infoTask?.cancel()
        sheetTask?.cancel()
        storyboard = nil
        loadingSheet = nil
        wanted = nil
        shown = nil
        sheets = [:]
        sheetOrder = []
        failures = 0
        isAvailable = false
        image = nil
    }

    func show(at time: TimeInterval, duration: TimeInterval) {
        guard let frame = storyboard?.frame(at: time, duration: duration), frame != wanted else { return }
        wanted = frame
        update()
    }

    private func update() {
        guard let wanted, wanted != shown else { return }
        if let sheet = sheets[wanted.sheet] {
            shown = wanted
            image = crop(wanted, from: sheet)
        } else {
            shown = nil
            image = nil
            loadSheet(wanted.sheet)
        }
    }

    /// One sheet at a time: a quick drag asks only for the place where the finger has stopped.
    private func loadSheet(_ index: Int) {
        guard loadingSheet == nil, let url = storyboard?.sheetURL(index) else { return }
        loadingSheet = index
        sheetTask = Task { [weak self] in
            // Lets a fast drag pass by without downloads.
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled, let self else { return }
            if let wanted = self.wanted, wanted.sheet != index {
                self.loadingSheet = nil
                self.update()
                return
            }
            let picture = await Self.download(url)
            guard !Task.isCancelled else { return }
            self.loadingSheet = nil
            if let picture {
                self.failures = 0
                self.store(picture, at: index)
            } else {
                self.failures += 1
                if self.failures >= 3 {
                    // Only the time stays over the bar.
                    self.storyboard = nil
                    self.isAvailable = false
                    return
                }
            }
            if picture != nil || self.wanted?.sheet != index {
                self.update()
            }
        }
    }

    private func store(_ picture: UIImage, at index: Int) {
        sheets[index] = picture
        sheetOrder.append(index)
        if sheetOrder.count > 8 {
            sheets[sheetOrder.removeFirst()] = nil
        }
    }

    private static func download(_ url: URL) async -> UIImage? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let picture = UIImage(data: data) else { return nil }
        return await picture.byPreparingForDisplay() ?? picture
    }

    private func crop(_ frame: Storyboard.Frame, from sheet: UIImage) -> UIImage? {
        guard let storyboard, let source = sheet.cgImage else { return nil }
        let width = source.width / storyboard.columns
        let height = source.height / storyboard.rows
        let rect = CGRect(x: frame.column * width, y: frame.row * height, width: width, height: height)
        return source.cropping(to: rect).map { UIImage(cgImage: $0) }
    }
}
