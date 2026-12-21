// SPDX-License-Identifier: GPL-3.0-only
// Small helpers shared by code ported from Samae.

import Foundation

func L(_ key: String, _ args: CVarArg...) -> String {
    args.isEmpty ? key : String(format: key, arguments: args)
}

final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    private let tag: String

    init(tag: String = "sharktweaks") {
        self.tag = tag
    }

    func add(_ line: String) {
        lock.lock()
        lines.append(line)
        lock.unlock()
    }

    var snapshot: [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }
}
