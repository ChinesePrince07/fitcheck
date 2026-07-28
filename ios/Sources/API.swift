/* FitCheck iOS — networking against the hosted webapp backend.
   Same contracts as app.js: /api/openai-image (primary engine), /api/generate
   (Gemini fallback), /api/import (shop reader + image proxy), /api/sync. */

import Foundation

enum API {
    static let base = URL(string: "https://fitcheck.andypandy.org")!

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 300     // GPT Image edits can take minutes
        cfg.timeoutIntervalForResource = 600
        return URLSession(configuration: cfg)
    }()

    private static func postJSON(_ path: String, body: [String: Any], bearer: String? = nil) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let bearer { req.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization") }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw Failure(message: "Bad response") }
        return (data, http)
    }

    private static func dict(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    // MARK: - Prompt (verbatim port of buildPrompt in app.js)

    static func buildPrompt(items: [Item], notes: String, hairPreset: String?, backdrop: String?) -> String {
        var overrideLabels: [String] = []
        for it in items where it.cat != "wholeset" && it.cat != "hair" {
            let l = catByKey(it.cat).label.lowercased()
            if !overrideLabels.contains(l) { overrideLabels.append(l) }
        }
        let scene = backdrop.flatMap { backdropById($0) }

        var changes: [String] = []
        for (i, it) in items.enumerated() {
            var verb = catByKey(it.cat).verb
            if it.cat == "wholeset" && !overrideLabels.isEmpty {
                verb += ". Use this outfit as the base, BUT the \(listPhrase(overrideLabels)) given separately below REPLACE those pieces of it — use the separate item(s) for those and keep everything else from this outfit"
            }
            changes.append("- Image \(i + 2) (\(catByKey(it.cat).label.lowercased())): \(verb).")
        }
        let preset = hairPreset.flatMap { hairPresetById($0) }
        if let preset {
            changes.append("- Hairstyle: restyle the subject's hair to \(preset.desc), adapting it naturally to their head and hairline, while keeping their face, ears and head shape unchanged.")
        }
        if let scene {
            changes.append("- Setting: place the subject in \(scene.desc). Keep the subject's face, body and pose exactly the same; relight them naturally to match the new scene.")
        }
        let hairChanging = preset != nil || items.contains { $0.cat == "hair" }

        var locked = ["face", "facial features", "bone structure", "jawline", "eyes", "nose", "mouth", "skin tone and complexion"]
        if !hairChanging { locked.append("hair") }
        locked += ["body shape", "height and proportions", "exact pose", "camera angle"]
        if scene == nil { locked.append("background") }

        var p = """
        You are performing a precise virtual try-on photo edit. Image 1 is a real photograph of one specific real person — the subject.

        CRITICAL — preserve the subject's identity EXACTLY. The person in the result must be unmistakably the SAME person as in Image 1: keep their \(locked.joined(separator: ", ")) 100% identical to Image 1. Do NOT beautify, slim, smooth, restyle, age or de-age the person\(scene != nil ? "" : ", and do NOT change their surroundings"). This identity match matters more than anything else in the image.

        Change ONLY the following, nothing else:

        \(changes.joined(separator: "\n"))

        Where a garment is replaced, FULLY REMOVE the subject's original piece first — none of the original clothing being replaced may remain visible, peek out at the collar, cuffs, sleeves, hem or waist, or show through underneath the new item. Each new garment or accessory must keep its exact design, colour, pattern, texture and material from its reference image. The references are store product shots — remove any hang tags, price tags, size stickers, brand labels or plastic clips attached to a garment so each piece looks worn, not for sale. Anything not listed above stays exactly as in Image 1. Blend every change in photorealistically — natural fit, draping, wrinkles, contact shadows and lighting consistent with Image 1. Output only the final edited photograph of the subject.
        """
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { p += "\n\nStyling notes: \(trimmed)" }
        return p
    }

    // MARK: - Generation

    /// GPT Image sizes are fixed buckets — pick the one matching the subject's aspect.
    static func openaiSize(w: Int, h: Int) -> String {
        let r = Double(max(w, 1)) / Double(max(h, 1))
        if r >= 1.15 { return "1536x1024" }
        if r <= 0.87 { return "1024x1536" }
        return "1024x1024"
    }

    private static let ASPECTS: [(String, Double)] = [
        ("1:1", 1), ("2:3", 2.0 / 3), ("3:2", 1.5), ("3:4", 0.75), ("4:3", 4.0 / 3),
        ("4:5", 0.8), ("5:4", 1.25), ("9:16", 9.0 / 16), ("16:9", 16.0 / 9), ("21:9", 21.0 / 9),
    ]
    static func nearestAspect(w: Int, h: Int) -> String {
        let target = log(Double(max(w, 1)) / Double(max(h, 1)))
        var best = ASPECTS[0]
        for a in ASPECTS where abs(log(a.1) - target) < abs(log(best.1) - target) { best = a }
        return best.0
    }

    private static let FINISH_MESSAGES: [String: String] = [
        "IMAGE_SAFETY": "Google's safety filter blocked this generation — try a different photo, crop, or item.",
        "IMAGE_PROHIBITED_CONTENT": "Google's safety filter blocked this generation — try a different photo or item.",
        "PROHIBITED_CONTENT": "Request was flagged as prohibited content — try different images.",
        "SAFETY": "Blocked by the safety filter — try a different photo or crop.",
        "NO_IMAGE": "The model returned no image — try again.",
        "IMAGE_OTHER": "Image generation failed on Google's side — try again.",
        "IMAGE_RECITATION": "Blocked for resembling existing content too closely — try a different item photo.",
    ]

    struct GenResult {
        let imageData: Data
        let model: String
        let size: String
    }

    /// Primary: GPT Image 2 (low) via the router proxy. Fallback: Nano Banana Pro.
    static func generateLook(personDataURL: String, personW: Int, personH: Int,
                             itemDataURLs: [String], prompt: String) async throws -> GenResult {
        do {
            let size = openaiSize(w: personW, h: personH)
            let data = try await openaiGenerate(prompt: prompt, images: [personDataURL] + itemDataURLs, size: size)
            return GenResult(imageData: data, model: GPT_MODEL, size: "\(size) · \(GPT_QUALITY)")
        } catch is CancellationError {
            throw CancellationError()
        } catch let e as URLError where e.code == .cancelled {
            throw CancellationError()
        } catch {
            // router down or refused → Nano Banana Pro so the user never ends up with nothing
            let data = try await geminiGenerate(prompt: prompt, images: [personDataURL] + itemDataURLs,
                                                aspect: nearestAspect(w: personW, h: personH))
            return GenResult(imageData: data, model: BEST_MODEL, size: BEST_IMAGE_SIZE)
        }
    }

    private static func openaiGenerate(prompt: String, images: [String], size: String) async throws -> Data {
        let body: [String: Any] = ["model": GPT_MODEL, "quality": GPT_QUALITY, "prompt": prompt, "images": images, "size": size]
        let (data, http) = try await postJSON("api/openai-image", body: body)
        let json = dict(data)
        guard http.statusCode == 200 else {
            let msg = ((json["error"] as? [String: Any])?["message"] as? String) ?? "Image router error \(http.statusCode)"
            throw Failure(message: msg)
        }
        guard let dataUrl = json["dataUrl"] as? String else { throw Failure(message: "The router returned no image.") }
        return try await decodeDataURL(dataUrl)
    }

    private static func geminiGenerate(prompt: String, images: [String], aspect: String) async throws -> Data {
        var parts: [[String: Any]] = [["text": prompt]]
        for img in images { parts.append(inlinePart(img)) }
        func body(withImageConfig: Bool) -> [String: Any] {
            var gen: [String: Any] = ["responseModalities": ["IMAGE", "TEXT"]]
            if withImageConfig { gen["imageConfig"] = ["aspectRatio": aspect, "imageSize": BEST_IMAGE_SIZE] }
            return ["contents": [["parts": parts]], "generationConfig": gen]
        }
        var (data, http) = try await postJSON("api/generate", body: ["model": BEST_MODEL, "body": body(withImageConfig: true)])
        var json = dict(data)
        let errMsg = ((json["error"] as? [String: Any])?["message"] as? String) ?? ""
        // imageConfig schema was in flux mid-2026; retry once without it if that's what 400'd
        if http.statusCode == 400 && errMsg.range(of: "imageconfig|image_config|aspect_ratio|aspectratio|image_size|imagesize", options: [.regularExpression, .caseInsensitive]) != nil {
            (data, http) = try await postJSON("api/generate", body: ["model": BEST_MODEL, "body": body(withImageConfig: false)])
            json = dict(data)
        }
        guard http.statusCode == 200 else {
            let msg = ((json["error"] as? [String: Any])?["message"] as? String) ?? ""
            throw Failure(message: "API error \(http.statusCode)" + (msg.isEmpty ? "" : ": " + String(msg.prefix(180))))
        }
        if let block = (json["promptFeedback"] as? [String: Any])?["blockReason"] as? String {
            throw Failure(message: FINISH_MESSAGES[block] ?? "Request blocked (\(block)) — try a different photo or crop.")
        }
        let cand = (json["candidates"] as? [[String: Any]])?.first
        let candParts = ((cand?["content"] as? [String: Any])?["parts"] as? [[String: Any]]) ?? []
        let imgs = candParts.compactMap { ($0["inlineData"] as? [String: Any])?["data"] as? String }
        guard let b64 = imgs.last, let out = Data(base64Encoded: b64) else {
            let fr = cand?["finishReason"] as? String
            throw Failure(message: FINISH_MESSAGES[fr ?? ""] ?? "No image returned\(fr.map { " (\($0))" } ?? "") — try again.")
        }
        return out   // last image part = final render (earlier ones can be Pro's interim "thinking" images)
    }

    private static func inlinePart(_ dataUrl: String) -> [String: Any] {
        let comps = dataUrl.split(separator: ",", maxSplits: 1).map(String.init)
        let head = comps.first ?? ""
        let mime = head.contains("image/png") ? "image/png" : "image/jpeg"
        return ["inlineData": ["mimeType": mime, "data": comps.count > 1 ? comps[1] : ""]]
    }

    private static func decodeDataURL(_ s: String) async throws -> Data {
        if s.hasPrefix("data:") {
            let b64 = s.split(separator: ",", maxSplits: 1).map(String.init).last ?? ""
            guard let d = Data(base64Encoded: b64) else { throw Failure(message: "Bad image data.") }
            return d
        }
        guard let url = URL(string: s) else { throw Failure(message: "Bad image URL.") }
        let (d, _) = try await session.data(from: url)
        return d
    }

    // MARK: - Import (shop link reader + image proxy)

    struct ImportMeta {
        var name: String?
        var price: Double?
        var currency: String?
        var host: String?
        var images: [String]
        var suggestedCategory: String?
    }

    static func importPage(_ pageUrl: String) async throws -> ImportMeta {
        var comps = URLComponents(url: base.appendingPathComponent("api/import"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "url", value: pageUrl)]
        let (data, _) = try await session.data(from: comps.url!)
        let json = dict(data)
        guard json["ok"] as? Bool == true else { throw Failure(message: "Couldn't read that link — try a photo instead.") }
        let source = json["source"] as? [String: Any] ?? [:]
        let images = (json["images"] as? [[String: Any]])?.compactMap { $0["url"] as? String } ?? []
        guard !images.isEmpty else { throw Failure(message: "No images found at that link.") }
        var price: Double?
        if let n = source["price"] as? NSNumber { price = n.doubleValue }
        else if let s = source["price"] as? String { price = Double(s.replacingOccurrences(of: ",", with: "")) }
        return ImportMeta(name: source["name"] as? String, price: price,
                          currency: source["currency"] as? String, host: source["host"] as? String,
                          images: images, suggestedCategory: json["suggestedCategory"] as? String)
    }

    static func proxiedImageURL(_ imageUrl: String) -> URL {
        var comps = URLComponents(url: base.appendingPathComponent("api/import"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "img", value: imageUrl)]
        return comps.url!
    }

    static func fetchImportImage(_ imageUrl: String) async throws -> Data {
        let (data, resp) = try await session.data(from: proxiedImageURL(imageUrl))
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw Failure(message: "Couldn't fetch that image.") }
        return data
    }

    /// One page of a Yupoo store/category — the webapp's whole-store cataloguing flow.
    struct StorePageResult {
        var host: String?
        var items: [StoreItem]
    }
    struct StoreItem {
        var name: String?
        var image: String?
        var albumUrl: String?
        var category: String?
    }

    static func importStorePage(_ storeUrl: String, page: Int) async throws -> StorePageResult {
        guard var u = URLComponents(string: storeUrl) else { throw Failure(message: "Bad store link.") }
        var q = (u.queryItems ?? []).filter { $0.name != "page" }
        q.append(URLQueryItem(name: "page", value: String(page)))
        u.queryItems = q
        var comps = URLComponents(url: base.appendingPathComponent("api/import"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "store", value: u.url?.absoluteString ?? storeUrl)]
        let (data, _) = try await session.data(from: comps.url!)
        let json = dict(data)
        guard json["ok"] as? Bool == true else { throw Failure(message: "Couldn't read that store page.") }
        let items = ((json["items"] as? [[String: Any]]) ?? []).map {
            StoreItem(name: $0["name"] as? String, image: $0["image"] as? String,
                      albumUrl: $0["albumUrl"] as? String, category: $0["category"] as? String)
        }
        return StorePageResult(host: (json["store"] as? [String: Any])?["host"] as? String, items: items)
    }

    /// Ask the cheap vision model which category a garment photo is (port of classifyGarment).
    static func classifyGarment(dataURL: String) async -> String? {
        let keys = CATS.filter { $0.key != "hair" }.map { $0.key }
        let prompt = "Look at this clothing product photo. Which ONE category best fits the main garment or accessory? Reply with EXACTLY one of these words, nothing else: \(keys.joined(separator: ", ")). A complete outfit or set worn together => wholeset. If truly unclear => other."
        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt], inlinePart(dataURL)]]],
            "generationConfig": ["temperature": 0, "maxOutputTokens": 10],
        ]
        for model in ["gemini-2.5-flash-lite", "gemini-2.5-flash"] {   // 2nd is fallback if the 1st is busy
            guard let (data, http) = try? await postJSON("api/generate", body: ["model": model, "body": body]),
                  http.statusCode == 200 else { continue }
            let json = dict(data)
            let parts = (((json["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any])?["parts"] as? [[String: Any]]) ?? []
            let txt = parts.compactMap { $0["text"] as? String }.joined().lowercased()
            if let hit = keys.first(where: { txt.range(of: "\\b\($0)\\b", options: .regularExpression) != nil }) { return hit }
        }
        return nil
    }

    // MARK: - Sync

    /// POSTs the local library, returns the merged one. Contract of /api/sync (metadata only).
    static func sync(library: [String: Any], secret: String) async throws -> [String: Any] {
        let (data, http) = try await postJSON("api/sync", body: library, bearer: secret)
        if http.statusCode == 401 { throw Failure(message: "Sync passphrase rejected.") }
        let json = dict(data)
        guard http.statusCode == 200, json["ok"] as? Bool == true,
              let lib = json["library"] as? [String: Any] else {
            throw Failure(message: (json["error"] as? String) ?? "Sync failed.")
        }
        return lib
    }
}
