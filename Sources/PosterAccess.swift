import Foundation
import Darwin

/// Access helper for PosterBoard containers. Uses hotd0g's PhotosFileProvider
/// traversal (the same route that can already read other apps' containers on
/// iOS 27), with LocalStorage fid as fallback. All protected file I/O happens
/// after the sandbox extension has been consumed process-wide.
enum PosterAccess {
    private static let lock = NSLock()
    private static var granted = Set<String>()
    private static var failed = Set<String>()

    private static func dict(_ value: Any?) -> [AnyHashable: Any] {
        value as? [AnyHashable: Any] ?? [:]
    }

    static func connect() -> Bool {
        let conn = dict(hd_connect())
        return conn["ok"] as? Bool ?? false
    }

    @discardableResult
    static func grant(_ path: String) -> Bool {
        let clean = (path as NSString).standardizingPath
        lock.lock()
        if granted.contains(clean) { lock.unlock(); return true }
        if failed.contains(clean) { lock.unlock(); return false }
        lock.unlock()

        if !connect() {
            lock.lock(); failed.insert(clean); lock.unlock()
            return false
        }

        let photos = dict(hd_photos_grant(clean))
        var ok = photos["ok"] as? Bool ?? false
        if !ok {
            let fid = dict(hd_fid_grant(clean))
            ok = fid["ok"] as? Bool ?? false
        }
        lock.lock()
        if ok { granted.insert(clean) } else { failed.insert(clean) }
        lock.unlock()
        return ok
    }

    static func invalidateCache() {
        lock.lock()
        granted.removeAll()
        failed.removeAll()
        lock.unlock()
    }

    /// Lets a retry after fixing the hotd0g carrier try refused paths again
    /// without throwing away grants that already succeeded.
    static func invalidateFailures() {
        lock.lock()
        failed.removeAll()
        lock.unlock()
    }

    static func writeFile(_ path: String, data: Data) throws {
        if try writeOnce(path, data) { return }
        let parent = (path as NSString).deletingLastPathComponent
        grant(parent)
        if try writeOnce(path, data) { return }
        grant((parent as NSString).deletingLastPathComponent)
        if try writeOnce(path, data) { return }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [
            NSFilePathErrorKey: path,
            NSLocalizedDescriptionKey: "Не удалось записать \(path): \(String(cString: strerror(errno)))"
        ])
    }

    private static func writeOnce(_ path: String, _ data: Data) throws -> Bool {
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        if fd < 0 { return false }
        defer { close(fd) }
        var ok = true
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let n = write(fd, raw.baseAddress!.advanced(by: offset), raw.count - offset)
                if n < 0 {
                    if errno == EINTR { continue }
                    ok = false
                    break
                }
                if n == 0 { ok = false; break }
                offset += n
            }
        }
        fsync(fd)
        return ok
    }
}
