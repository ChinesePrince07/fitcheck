/* Background generation pipeline. A background URLSession keeps the try-on
   requests running when the app is suspended or killed; iOS relaunches us when
   a look finishes, we save it and nudge the user. Request bodies live as files
   in Documents/genjobs (background uploads must stream from disk); each task
   carries its look's context in taskDescription. */

import Foundation
import UIKit

struct GenJobContext: Codable {
    var lookId: String
    var items: [LookItemRef]
    var hairPreset: String?
    var backdrop: String?
    var engine: String          // "openai" | "gemini" | "download"
    var model: String
    var size: String
    var t0: Double
    var geminiBodyPath: String? // pre-written fallback body, consumed if GPT fails
}

final class GenSession: NSObject, URLSessionDataDelegate, URLSessionDownloadDelegate {
    static let shared = GenSession()
    weak var store: Store?
    var backgroundCompletionHandler: (() -> Void)?

    static let jobsDir: URL = {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("genjobs", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.background(withIdentifier: "org.andypandy.fitcheck.gen")
        cfg.httpMaximumConnectionsPerHost = 3     // the webapp renders 3 looks at a time too
        cfg.timeoutIntervalForRequest = 300
        cfg.timeoutIntervalForResource = 1800
        cfg.sessionSendsLaunchEvents = true
        return URLSession(configuration: cfg, delegate: self, delegateQueue: nil)   // serial delegate queue
    }()

    private var buffers: [Int: Data] = [:]        // taskIdentifier → response bytes (delegate queue only)
    private var downloadHandled: Set<Int> = []

    // Outstanding lookIds, persisted so a relaunch still knows when the batch drains.
    // getAllTasks can't be trusted for "done" — completed tasks vanish from it before
    // their delegate callbacks (which may spawn fallback/download work) have run.
    private var pending: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "fitcheck.genPending") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "fitcheck.genPending") }
    }

    func beginBatch(_ lookIds: [String]) {
        pending = Set(lookIds)
    }

    /// Terminal for one look — when the set drains, the run is over.
    private func complete(_ ctx: GenJobContext) {
        var p = pending
        p.remove(ctx.lookId)
        pending = p
        if p.isEmpty {
            DispatchQueue.main.async { self.store?.genAllDone() }
        }
    }

    /// Recreate the session at launch so events from a previous run re-attach.
    func activate() { _ = session }

    // MARK: submit

    func submit(context: GenJobContext, bodyPath: URL, apiPath: String) {
        var req = URLRequest(url: API.base.appendingPathComponent(apiPath))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let task = session.uploadTask(with: req, fromFile: bodyPath)
        if let data = try? JSONEncoder().encode(context), let s = String(data: data, encoding: .utf8) {
            task.taskDescription = s
        }
        task.resume()
    }

    func cancelAll() {
        session.getAllTasks { tasks in tasks.forEach { $0.cancel() } }
    }

    // MARK: delegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        buffers[dataTask.taskIdentifier, default: Data()].append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let data = buffers.removeValue(forKey: task.taskIdentifier) ?? Data()
        if downloadHandled.remove(task.taskIdentifier) != nil { return }
        guard let ctx = context(of: task) else { return }
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0

        if let error {
            if (error as NSError).code == NSURLErrorCancelled {
                cleanup(ctx)          // Stop / force-quit — terminal, never fall back
                complete(ctx)
            } else if ctx.engine == "openai" {
                fallbackToGemini(ctx)
            } else {
                fail(ctx, message: error.localizedDescription)
            }
            return
        }

        switch ctx.engine {
        case "openai":
            do {
                let dataUrl = try API.parseOpenAI(data: data, status: status)
                if let img = API.decodeDataURI(dataUrl) {
                    finish(ctx, imageData: img)
                } else if let url = URL(string: dataUrl), dataUrl.hasPrefix("http") {
                    var c = ctx
                    c.engine = "download"
                    let dl = session.downloadTask(with: url)
                    if let d = try? JSONEncoder().encode(c), let s = String(data: d, encoding: .utf8) { dl.taskDescription = s }
                    dl.resume()
                } else {
                    fallbackToGemini(ctx)
                }
            } catch {
                fallbackToGemini(ctx)
            }
        case "gemini":
            do { finish(ctx, imageData: try API.parseGemini(data: data, status: status)) }
            catch { fail(ctx, message: error.localizedDescription) }
        default:
            break
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        downloadHandled.insert(downloadTask.taskIdentifier)
        guard let ctx = context(of: downloadTask) else { return }
        if let img = try? Data(contentsOf: location) {
            finish(ctx, imageData: img)
        } else {
            fail(ctx, message: "Couldn't read the generated image.")
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            self.backgroundCompletionHandler?()
            self.backgroundCompletionHandler = nil
        }
    }

    // MARK: outcomes (delegate queue → main)

    private func context(of task: URLSessionTask) -> GenJobContext? {
        guard let s = task.taskDescription else { return nil }
        return try? JSONDecoder().decode(GenJobContext.self, from: Data(s.utf8))
    }

    private func fallbackToGemini(_ ctx: GenJobContext) {
        guard let path = ctx.geminiBodyPath, FileManager.default.fileExists(atPath: path) else {
            fail(ctx, message: "Generation failed — try again.")
            return
        }
        var c = ctx
        c.engine = "gemini"
        c.model = BEST_MODEL
        c.size = BEST_IMAGE_SIZE
        c.geminiBodyPath = nil
        submit(context: c, bodyPath: URL(fileURLWithPath: path), apiPath: "api/generate")
    }

    private func finish(_ ctx: GenJobContext, imageData: Data) {
        guard let ui = UIImage(data: imageData), let jpeg = ui.jpegData(compressionQuality: 0.92) else {
            fail(ctx, message: "Unreadable image from the model.")
            return
        }
        ImageStore.save(jpeg, id: ctx.lookId)
        let look = Look(id: ctx.lookId, items: ctx.items, hairPreset: ctx.hairPreset, backdrop: ctx.backdrop,
                        notes: "", model: ctx.model, size: ctx.size,
                        ms: nowMs() - ctx.t0, createdAt: nowMs())
        cleanup(ctx)
        DispatchQueue.main.async { self.store?.genJobFinished(look) }
        complete(ctx)
    }

    private func fail(_ ctx: GenJobContext, message: String) {
        cleanup(ctx)
        DispatchQueue.main.async { self.store?.genJobFailed(message) }
        complete(ctx)
    }

    private func cleanup(_ ctx: GenJobContext) {
        for suffix in ["openai", "gemini"] {
            try? FileManager.default.removeItem(at: Self.jobsDir.appendingPathComponent("\(ctx.lookId)-\(suffix).json"))
        }
    }

}
