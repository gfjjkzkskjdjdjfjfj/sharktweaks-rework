import Darwin
import Foundation

enum DeviceGate {
  static let supportedVersions =
    "iOS/iPadOS 17.0–18.7.1, 26.0–26.0.1, or 27.0–27.2.1 on an exact Terminus target"

  static func sysctlString(_ name: String) -> String? {
    var size: size_t = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var bytes = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
    return String(cString: bytes)
  }

  static func supportsDarkSword(_ version: OperatingSystemVersion) -> Bool {
    switch version.majorVersion {
    case 17:
      return true
    case 18:
      return version.minorVersion < 7
        || (version.minorVersion == 7 && version.patchVersion <= 1)
    case 26:
      return version.minorVersion == 0 && version.patchVersion <= 1
    default:
      return false
    }
  }

  static func supportsTerminus(_ version: OperatingSystemVersion) -> Bool {
    guard version.majorVersion == 27 else { return false }
    return version.minorVersion < 2
      || (version.minorVersion == 2 && version.patchVersion <= 1)
  }

  static func supportsDarkSword(machine: String) -> Bool {
    guard machine.hasPrefix("iPhone") || machine.hasPrefix("iPad") else { return false }
    // DarkSword cannot run on A19/A19 Pro or M5 devices because of MIE.
    return !machine.hasPrefix("iPhone18,") && !machine.hasPrefix("iPad17,")
  }

  static func supportsTerminus(machine: String, build: String) -> Bool {
    FFTerminusDeviceSupported(machine, build)
  }

  static var machine: String? { sysctlString("hw.machine") }
  static var build: String? { sysctlString("kern.osversion") }
  static var osVersion: OperatingSystemVersion {
    ProcessInfo.processInfo.operatingSystemVersion
  }

  static var usesTerminus: Bool {
    guard let machine, let build, supportsTerminus(osVersion),
      FFTerminusDeviceSupported(machine, build)
    else { return false }
    return true
  }

  static var usesDarkSword: Bool {
    guard let machine, supportsDarkSword(machine: machine),
      supportsDarkSword(osVersion)
    else { return false }
    return true
  }

  static var unsupportedReason: String? {
    guard let machine, machine.hasPrefix("iPhone") || machine.hasPrefix("iPad") else {
      return "FlagFlipper requires a physical iPhone or iPad."
    }
    if usesDarkSword || usesTerminus { return nil }

    let version = osVersion
    if supportsTerminus(version) {
      let buildName = build ?? "unknown"
      return "This iOS 27 build (\(machine)/\(buildName)) is outside Terminus's 24A/24B build range."
    }
    if supportsDarkSword(version) {
      return "This device is not supported by DarkSword (A19/A19 Pro and M5 are excluded)."
    }
    return "This OS version is not supported. Use \(supportedVersions)."
  }

  static var isSupported: Bool { unsupportedReason == nil }
}
