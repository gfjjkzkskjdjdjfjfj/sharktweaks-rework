// SPDX-License-Identifier: GPL-3.0-only
// Depth animation fix for old .tendies packs, ported from werpon2k16/swiss-knife
// (GPL-3.0) for SharkTweaksRework.

import Foundation

enum PosterDepthFix {
    static let familyName = "Clownfish"
    static let prefix = "Clownfish_"
    static let renderingFileName = "com.apple.posterkit.provider.instance.renderingConfiguration.plist"

    private static let renderingBase64 = "YnBsaXN0MDDUAQIDBAUGBwpZJGFyY2hpdmVyWCR2ZXJzaW9uVCR0b3BYJG9iamVjdHNfEA9OU0tleWVkQXJjaGl2ZXISAAGGoNEICVRyb290gAGjCwwSVSRudWxs0w0ODxAREVYkY2xhc3NfEBNkZXB0aEVmZmVjdERpc2FibGVkXxAPcGFyYWxsYXhFbmFibGVkgAII0hMUFRZYJGNsYXNzZXNaJGNsYXNzbmFtZaIWF18QHlBSUG9zdGVyUmVuZGVyaW5nQ29uZmlndXJhdGlvblhOU09iamVjdAgRGyQpMkRJTFFTV11ka4GTlZabpK+y0wAAAAAAAAEBAAAAAAAAABgAAAAAAAAAAAAAAAAAAADc"

    enum FixError: LocalizedError {
        case invalidPlist(URL)
        case invalidLayerName(String)
        case missingLayer(String)
        case destinationExists(String)

        var errorDescription: String? {
            switch self {
            case .invalidPlist(let url): return "Некорректный Wallpaper.plist: \(url.lastPathComponent)"
            case .invalidLayerName(let name): return "Некорректное имя слоя анимации: \(name)"
            case .missingLayer(let name): return "Не найден слой анимации: \(name)"
            case .destinationExists(let name): return "Конфликт файла слоя: \(name)"
            }
        }
    }

    @discardableResult
    static func apply(to root: URL) throws -> Int {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return 0 }
        var plists: [URL] = []
        for case let url as URL in walker {
            if url.pathComponents.contains("__MACOSX") {
                walker.skipDescendants()
                continue
            }
            if url.lastPathComponent == "Wallpaper.plist" {
                plists.append(url)
            }
        }
        var total = 0
        for plist in plists {
            total += try fixWallpaper(plist)
        }
        return total
    }

    @discardableResult
    static func apply(toWallpaper plist: URL) throws -> Int {
        try fixWallpaper(plist)
    }

    private static func fixWallpaper(_ plistURL: URL) throws -> Int {
        // Collection packs (.wallpaperCollection) contain their own
        // Wallpaper.plist whose layer keys are paths relative to the
        // collection root (e.g. "Wallpapers/<name>.wallpaper/Clownfish-…ca").
        // Only real .wallpaper bundles should be rewritten.
        let bundle = plistURL.deletingLastPathComponent()
        guard bundle.pathExtension.lowercased() == "wallpaper" else { return 0 }
        let fm = FileManager.default
        let data = try Data(contentsOf: plistURL)
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard let root = try PropertyListSerialization.propertyList(from: data, options: [.mutableContainersAndLeaves], format: &format) as? NSMutableDictionary else {
            throw FixError.invalidPlist(plistURL)
        }
        var moves: [(URL, URL)] = []
        let count = try walk(root["assets"], bundle: bundle, moves: &moves)
        guard count > 0 else { return 0 }

        for (src, dst) in moves where src != dst {
            if fm.fileExists(atPath: dst.path) {
                throw FixError.destinationExists(dst.lastPathComponent)
            }
        }
        for (src, dst) in moves where src != dst {
            try fm.moveItem(at: src, to: dst)
        }

        root["family"] = familyName
        let out = try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
        try out.write(to: plistURL, options: .atomic)

        let contents = bundle.deletingLastPathComponent()
        if contents.lastPathComponent == "contents" {
            try ensureRenderingConfiguration(at: contents.deletingLastPathComponent().appendingPathComponent(renderingFileName))
        }
        return count
    }

    private static func walk(_ node: Any?, bundle: URL, moves: inout [(URL, URL)]) throws -> Int {
        var count = 0
        if let dict = node as? NSMutableDictionary {
            if (dict["type"] as? String) == "LayeredAnimation",
               let old = dict["floatingAnimationFileNameKey"] as? String, old.hasSuffix(".ca") {
                if old != (old as NSString).lastPathComponent || old == "." || old == ".." || old.contains("\\") {
                    throw FixError.invalidLayerName(old)
                }
                let new = old.hasPrefix(familyName) ? old : prefix + old
                let src = bundle.appendingPathComponent(old)
                let dst = bundle.appendingPathComponent(new)
                var isDir: ObjCBool = false
                if !(FileManager.default.fileExists(atPath: src.path, isDirectory: &isDir) && isDir.boolValue) {
                    throw FixError.missingLayer(old)
                }
                if old != new {
                    moves.append((src, dst))
                }
                dict["floatingAnimationFileNameKey"] = new
                count += 1
            }
            for value in dict.allValues {
                count += try walk(value, bundle: bundle, moves: &moves)
            }
        } else if let array = node as? NSArray {
            for value in array {
                count += try walk(value, bundle: bundle, moves: &moves)
            }
        }
        return count
    }

    private static func ensureRenderingConfiguration(at url: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            guard let data = Data(base64Encoded: renderingBase64) else { return }
            try data.write(to: url, options: .atomic)
            return
        }
        let data = try Data(contentsOf: url)
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard let root = try PropertyListSerialization.propertyList(from: data, options: [.mutableContainersAndLeaves], format: &format) as? NSMutableDictionary,
              let objects = root["$objects"] as? NSMutableArray else { return }
        var changed = false
        for case let obj as NSMutableDictionary in objects {
            if let disabled = obj["depthEffectDisabled"] as? Bool, disabled {
                obj["depthEffectDisabled"] = false
                changed = true
            }
        }
        if changed {
            let out = try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
            try out.write(to: url, options: .atomic)
        }
    }
}
