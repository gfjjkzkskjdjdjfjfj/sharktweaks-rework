// SPDX-License-Identifier: GPL-3.0-only
// Edit only icon slots, including folder pages. Never rewrite unrelated plist metadata.
import Foundation

enum IconLayout {
    typealias Layout = [String: Any]

    static func validBundleID(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count > 1 && parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy {
                $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-")
            }
        }
    }

    /// Only record positions where the original was actually displaced. An app
    /// launched from the App Library alone has no Home Screen slot to restore.
    static func update(
        _ layout: inout Layout, bundle: String, clip: String,
        wasReplaced: Bool, hideOriginal: Bool?
    ) -> Bool {
        let hasOriginal = contains(bundle, in: layout)
        var restored = false
        var keptClip = false
        let keepPosition = hideOriginal == true && !hasOriginal
        edit(&layout) { id in
            guard id == clip else {
                return id
            }
            if keepPosition && !keptClip {
                keptClip = true
                return clip
            }
            if wasReplaced && !hasOriginal && !restored && !keepPosition {
                restored = true
                return bundle
            }
            return nil
        }

        guard let hideOriginal else {
            if restored {
                renameFixedLocation(&layout, from: clip, to: bundle)
            }
            // Restore: the original is coming back to the Home Screen, so it must
            // no longer be ignored — otherwise SpringBoard keeps it App-Library-only.
            setIgnored(&layout, bundle: bundle, add: false)
            return false
        }
        if hideOriginal && hasOriginal {
            edit(&layout) { $0 == bundle ? clip : $0 }
            renameFixedLocation(&layout, from: bundle, to: clip)
            // Removing the original from iconLists is not enough: SpringBoard
            // re-adds any installed app that is not in `ignored`, which is why
            // the original kept reappearing next to the custom icon. Mark it
            // ignored so it stays in the App Library only.
            setIgnored(&layout, bundle: bundle, add: true)
            return true
        }
        if !keptClip {
            var pages = layout["iconLists"] as? [Any] ?? []
            if var last = pages.last as? [Any] {
                last.append(clip)
                pages[pages.count - 1] = last
            } else {
                pages.append([clip])
            }
            layout["iconLists"] = pages
        }
        setIgnored(&layout, bundle: bundle, add: hideOriginal)
        return hideOriginal && keptClip && wasReplaced
    }

    /// SpringBoard stores free-form Home Screen slots in
    /// `listMetadata[<pageID>].fixedLocations[<iconID>] = cellIndex`.
    /// When a bundle ID is swapped for a WebClip UUID (or back), the key must be
    /// renamed too — otherwise SpringBoard auto-packs the new WebClips at the top
    /// and ignores the original gaps / widget offset.
    static func renameFixedLocation(_ layout: inout Layout, from: String, to: String?) {
        guard var metadata = layout["listMetadata"] as? [String: Any] else { return }
        var changed = false
        for (pageID, value) in metadata {
            guard var page = value as? [String: Any],
                  var fixed = page["fixedLocations"] as? [String: Any],
                  let location = fixed[from] else { continue }
            fixed.removeValue(forKey: from)
            if let to { fixed[to] = location }
            page["fixedLocations"] = fixed
            metadata[pageID] = page
            changed = true
        }
        if changed { layout["listMetadata"] = metadata }
    }

    /// Adds or removes a bundle identifier from the Home-Screen `ignored` list.
    /// Apps in this list stay installed but live only in the App Library, so a
    /// themed app does not come back onto the Home Screen next to its WebClip.
    static func setIgnored(_ layout: inout Layout, bundle: String, add: Bool) {
        var ids = (layout["ignored"] as? [Any])?.compactMap { $0 as? String } ?? []
        if add {
            if !ids.contains(bundle) { ids.append(bundle) }
        } else {
            ids.removeAll { $0 == bundle }
        }
        layout["ignored"] = ids
    }

    static func contains(_ id: String, in layout: Layout) -> Bool {
        var copy = layout
        var found = false
        edit(&copy) { value in
            if value == id {
                found = true
            }
            return value
        }
        return found
    }

    private static func edit(_ layout: inout Layout, transform: (String) -> String?) {
        for key in ["buttonBar", "iconLists"] {
            if let slots = layout[key] as? [Any] {
                layout[key] = editSlots(slots, transform: transform)
            }
        }
    }

    private static func editSlots(_ slots: [Any], transform: (String) -> String?) -> [Any] {
        slots.compactMap { slot -> Any? in
            if let id = slot as? String {
                return transform(id)
            }
            if let page = slot as? [Any] {
                return editSlots(page, transform: transform)
            }
            if var folder = slot as? Layout, let pages = folder["iconLists"] as? [Any] {
                folder["iconLists"] = editSlots(pages, transform: transform)
                return folder
            }
            return slot
        }
    }
}
