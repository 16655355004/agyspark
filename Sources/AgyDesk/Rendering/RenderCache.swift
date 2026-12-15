import AppKit
import Foundation
import ImageIO

final class CachedMarkdownDocument: NSObject {
    let blocks: [MarkdownBlock]
    init(blocks: [MarkdownBlock]) {
        self.blocks = blocks
    }
}

final class CachedHighlightedCode: NSObject {
    let attributed: AttributedString
    init(attributed: AttributedString) {
        self.attributed = attributed
    }
}

/// Bounded memory caches for Markdown AST blocks, syntax-highlighted code blocks,
/// and downsampled image thumbnails so long conversations scroll smoothly at 120Hz.
final class RenderCache: @unchecked Sendable {
    static let shared = RenderCache()

    private let markdownCache = NSCache<NSString, CachedMarkdownDocument>()
    private let inlineCache = NSCache<NSString, CachedHighlightedCode>()
    private let codeCache = NSCache<NSString, CachedHighlightedCode>()
    private let thumbnailCache = NSCache<NSString, NSImage>()

    private init() {
        markdownCache.countLimit = 240
        markdownCache.totalCostLimit = 8 * 1024 * 1024

        inlineCache.countLimit = 600
        inlineCache.totalCostLimit = 4 * 1024 * 1024

        codeCache.countLimit = 220
        codeCache.totalCostLimit = 6 * 1024 * 1024

        thumbnailCache.countLimit = 80
        thumbnailCache.totalCostLimit = 24 * 1024 * 1024
    }

    func cachedBlocks(for key: String) -> [MarkdownBlock]? {
        markdownCache.object(forKey: key as NSString)?.blocks
    }

    func storeBlocks(_ blocks: [MarkdownBlock], for key: String, cost: Int) {
        markdownCache.setObject(CachedMarkdownDocument(blocks: blocks), forKey: key as NSString, cost: max(1, cost))
    }

    func cachedInline(for key: String) -> AttributedString? {
        inlineCache.object(forKey: key as NSString)?.attributed
    }

    func storeInline(_ attributed: AttributedString, for key: String, cost: Int) {
        inlineCache.setObject(CachedHighlightedCode(attributed: attributed), forKey: key as NSString, cost: max(1, cost))
    }

    func cachedCode(for key: String) -> AttributedString? {
        codeCache.object(forKey: key as NSString)?.attributed
    }

    func storeCode(_ attributed: AttributedString, for key: String, cost: Int) {
        codeCache.setObject(CachedHighlightedCode(attributed: attributed), forKey: key as NSString, cost: max(1, cost))
    }

    func cachedThumbnail(for path: String) -> NSImage? {
        thumbnailCache.object(forKey: path as NSString)
    }

    func loadThumbnailAsync(url: URL, maxPixelSize: Int = 160) async -> NSImage? {
        let key = "\(url.path)#\(maxPixelSize)"
        if let existing = cachedThumbnail(for: key) {
            return existing
        }

        let image: NSImage? = await Task.detached(priority: .utility) {
            let options: [CFString: Any] = [
                kCGImageSourceShouldCache: false
            ]
            guard let src = CGImageSourceCreateWithURL(url as CFURL, options as CFDictionary) else {
                return nil
            }
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else {
                return nil
            }
            return NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
        }.value

        if let image {
            thumbnailCache.setObject(image, forKey: key as NSString, cost: maxPixelSize * maxPixelSize * 4)
        }
        return image
    }
}

@MainActor
enum BrandLogoLoader {
    private static var cache: [AIBrand: NSImage?] = [:]

    static func logo(for brand: AIBrand) -> NSImage? {
        if let cached = cache[brand] {
            return cached
        }
        let fm = FileManager.default
        let candidates: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent(brand.rawValue),
            URL(fileURLWithPath: fm.currentDirectoryPath)
                .appendingPathComponent("Assets")
                .appendingPathComponent(brand.rawValue)
        ]
        for url in candidates.compactMap({ $0 }) {
            if fm.fileExists(atPath: url.path), let img = NSImage(contentsOf: url) {
                cache[brand] = img
                return img
            }
        }
        // Cache negative misses so missing assets (e.g. vector-rendered Codex) never re-hit disk
        cache[brand] = Optional<NSImage>.none
        return nil
    }
}
