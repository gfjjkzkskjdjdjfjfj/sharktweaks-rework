// SPDX-License-Identifier: GPL-3.0-only
//
//  SpringBoard.swift
//  Catalog of SpringBoard / global-domain preference switches and the model
//  that reads, toggles and applies them.
//
//  Key names and target domains are taken from leminlimez/Nugget's tweak_loader
//  (GPL-3.0). Nugget delivers them through the Managed Preferences domain via a
//  backup restore; Samae writes the matching user-domain preference file through
//  hotd0g instead. These are private keys: a project using one does not mean it
//  is honored on every iOS version or device.
//

import Foundation
import SwiftUI

/// One boolean preference switch. "On" means the key is present and true; "off"
/// means the key is removed.
struct SBTweak: Identifiable {
    let key: String
    /// Optional actual preference key name written/read on disk when it must
    /// differ from `key`. `key` stays globally unique (it keys per-tweak
    /// state); several tweaks may share one `prefKey` across different
    /// domains (e.g. SBIconVisibility written to each app's own domain).
    var prefKey: String? = nil
    var effectiveKey: String { prefKey ?? key }
    let domain: PlistDomain
    let group: String
    let titleKey: String
    let detailKey: String
    /// Bound with BSDefaultDomainOptionInternalOnly (0x4) in iOS 27 SpringBoardFoundation;
    /// ignored on customer builds unless internal UI is enabled.
    var internalOnly: Bool = false
    /// Optional non-boolean value to write when toggled on (nil writes `true`).
    var onValue: Any? = nil
    /// Minimum major iOS version this tweak applies to; hidden on older systems.
    var minOSMajor: Int? = nil
    /// Companion boolean keys in the same domain toggled alongside `key`.
    var companionKeys: [String] = []
    /// When set, this is a numeric value driven by a slider instead of a plain
    /// boolean. The value written on "on" is `sliderMinutes * spec.secondsMultiplier`.
    var slider: SBSliderSpec? = nil
    /// When true this tweak is a free-text string value rendered as a text
    /// field. An empty value removes the key; any other value is written as a
    /// string to the plist.
    var textField: Bool = false
    /// Optional placeholder key shown inside the text field.
    var placeholderKey: String? = nil
    /// When set, the string value is picked from these options (segmented picker)
    /// instead of a free text field. Values are written verbatim.
    var stringOptions: [String]? = nil
    /// When true (with textField), the entered value is written as an Int
    /// instead of a String — for integer-valued preferences.
    var numericField: Bool = false
    /// Extra domains the same key/value is also written to on Apply (mirror),
    /// in addition to `domain`. Empty for the usual single-domain case.
    var mirrorDomains: [PlistDomain] = []
    /// When true this key is a three-state control: unset / true / false.
    /// It starts unset (nothing written) and is only written once the user
    /// picks true or false; picking unset again removes the key.
    var explicitTriState: Bool = false

    var id: String { key }
}

/// Describes a numeric slider for an `SBTweak`. The slider is shown in the
/// tweak's own units (e.g. minutes); the value written to disk is the slider
/// value multiplied by `secondsMultiplier`.
struct SBSliderSpec {
    let minValue: Double
    let maxValue: Double
    let defaultValue: Double
    let step: Double
    /// Short unit label key shown next to the value (e.g. "min").
    let unitKey: String
    /// Written value = slider value × this. Use 60 to store minutes as seconds.
    let secondsMultiplier: Double
    /// When true the value is written as a real (Double) instead of an Int.
    var isFloat: Bool = false
}

enum SBCatalog {
    static let groups: [String] = [
        "Dynamic Island", "Lock Screen", "Power", "Date & Time", "Status Bar",
        "Control Center", "AirDrop", "Writing Direction", "Liquid Glass", "Animations", "Experimental", "Gestures", "Diagnostics", "Camera", "Demo Mode",
        "Display", "Safari", "Clipboard", "Accessibility", "Wi-Fi", "Spotlight", "Alerts", "Hardware Buttons", "Notifications", "Home Screen", "Developer", "Hidden Apps",
    ] + SBProfileCatalog.groups + SUCatalog.groups

    static let tweaks: [SBTweak] = [
        // Hidden Apps — reveal a preinstalled app icon by writing SBIconVisibility=1
        // to the app's OWN preference domain (what SpringBoard checks per app, e.g.
        // -[WAUtil isPreinstalledWiFiAppVisible] reads SBIconVisibility from
        // com.apple.wifi.app). Each shares the SBIconVisibility pref key but keeps a
        // unique catalog key so their state never collides. Off removes the key
        // (restores the default hidden state).
        SBTweak(key: "SBIconVisibilityTapToRadar", prefKey: "SBIconVisibility", domain: .tapToRadar,
                group: "Hidden Apps",
                titleKey: "TapToRadar",
                detailKey: "Reveal Apple's internal bug-reporter app icon (com.apple.TapToRadar) on the Home Screen.",
                onValue: 1),
        SBTweak(key: "SBIconVisibilityWiFiApp", prefKey: "SBIconVisibility", domain: .wifiApp,
                group: "Hidden Apps",
                titleKey: "Wi-Fi Diagnostics app",
                detailKey: "Reveal the hidden Wi-Fi diagnostics app icon (com.apple.wifi.app) on the Home Screen.",
                onValue: 1),
        // Dynamic Island
        SBTweak(key: "SBAlwaysRenderSystemApertureFillOnGPU", domain: .globalPreferences, group: "Dynamic Island",
                titleKey: "Always render aperture fill on GPU",
                detailKey: "Forces the system aperture (Dynamic Island) fill to always render on the GPU."),
        SBTweak(key: "SBNeverRenderSystemApertureFillOnGPU", domain: .globalPreferences, group: "Dynamic Island",
                titleKey: "Never render aperture fill on GPU",
                detailKey: "Forces the system aperture (Dynamic Island) fill to never render on the GPU."),
        SBTweak(key: "SBAlwaysShowSystemApertureOnClonedDisplays", domain: .globalPreferences, group: "Dynamic Island",
                titleKey: "Show aperture on cloned displays",
                detailKey: "Keeps the system aperture (Dynamic Island) visible when the display is mirrored/cloned."),
        SBTweak(key: "SBAlwaysShowSystemApertureInSnapshots", domain: .globalPreferences, group: "Dynamic Island",
                titleKey: "Show Dynamic Island in screenshots",
                detailKey: "On a device with a Dynamic Island, screenshots keep showing it even with no Live Activity.",
                internalOnly: true),
        SBTweak(key: "SBSuppressDynamicIslandCompletely", domain: .globalPreferences, group: "Dynamic Island",
                titleKey: "Hide the Dynamic Island UI",
                detailKey: "Suppresses the software Dynamic Island while using the device. The physical cutout stays.",
                internalOnly: true),
        // Lock Screen
        SBTweak(key: "SBShowAuthenticationEngineeringUI", domain: .globalPreferences, group: "Lock Screen",
                titleKey: "Show authentication debug lines",
                detailKey: "Draws the red/green engineering indicators during Lock Screen authentication.",
                internalOnly: true),
        SBTweak(key: "SBNeverBreadcrumb", domain: .globalPreferences, group: "Lock Screen",
                titleKey: "Hide the back-to-app breadcrumb",
                detailKey: "Removes the top-left “back to …” chip after following a link into another app."),
        SBTweak(key: "SBShowSupervisionTextOnLockScreen", domain: .globalPreferences, group: "Lock Screen",
                titleKey: "Show supervision text on Lock Screen",
                detailKey: "Shows the device-supervision line on the Lock Screen."),
        SBTweak(key: "SBDontLockAfterCrash", domain: .globalPreferences, group: "Lock Screen",
                titleKey: "Don’t lock after a crash",
                detailKey: "Keeps the device unlocked after a SpringBoard crash instead of returning to the Lock Screen."),
        SBTweak(key: "SBMinimumLockscreenIdleTime", domain: .globalPreferences, group: "Lock Screen",
                titleKey: "Minimum Lock Screen idle time",
                detailKey: "Minimum time the Lock Screen stays idle before it dims/locks. Stored in seconds; set it in seconds below.",
                slider: SBSliderSpec(minValue: 0, maxValue: 300, defaultValue: 300, step: 5, unitKey: "sec", secondsMultiplier: 1)),
        // Power
        SBTweak(key: "SBDisableAutoDim", domain: .globalPreferences, group: "Power",
                titleKey: "Disable auto-dim",
                detailKey: "Stops the screen from automatically dimming before it locks."),
        SBTweak(key: "SBHideACPower", domain: .globalPreferences, group: "Power",
                titleKey: "Hide the charging banner",
                detailKey: "Hides the on-screen charging notice. Charging itself is unchanged."),
        SBTweak(key: "SBDontDimOrLockOnAC", domain: .globalPreferences, group: "Power",
                titleKey: "Stay awake while charging",
                detailKey: "Keeps the screen from auto-dimming and locking while connected to power."),
        SBTweak(key: "SBHideLowPowerAlerts", domain: .globalPreferences, group: "Power",
                titleKey: "Hide low power alerts",
                detailKey: "Hides the low-battery prompts. It does not turn on Low Power Mode."),
        // Date & Time
        SBTweak(key: "AppleICUTimeFormatStrings", domain: .globalPreferences, group: "Date & Time",
                titleKey: "Show seconds in system time (HH:mm:ss)",
                detailKey: "Sets AppleICUTimeFormatStrings so system time displays seconds. Force-restart after applying.",
                onValue: ["1": "HH:mm:ss", "2": "HH:mm:ss"]),
        SBTweak(key: "SBShowRSSI", domain: .globalPreferences, group: "Status Bar",
                titleKey: "Show signal RSSI",
                detailKey: "Replaces the signal bars with the numeric RSSI (dBm) value in the status bar."),
        SBTweak(key: "UIStatusBarShowBuildVersion", domain: .globalPreferences, group: "Status Bar",
                titleKey: "Show build number in the status bar",
                detailKey: "Replaces the status-bar clock area with the system build number."),
        SBTweak(key: "SBDisableClockIconSecondsHand", domain: .globalPreferences, group: "Animations",
                titleKey: "Freeze the Clock icon second hand",
                detailKey: "Stops the live second hand on the Home Screen Clock app icon."),
        // Gestures
        SBTweak(key: "GesturesEnabled", domain: .globalPreferences, group: "Gestures",
                titleKey: "Enable gestures",
                detailKey: "Writes the GesturesEnabled preference."),
        SBTweak(key: "EnableWakeGestureHaptic", domain: .coreMotion, group: "Gestures",
                titleKey: "Wake gesture haptic",
                detailKey: "Plays a haptic tap when the raise-to-wake gesture fires (CoreMotion)."),
        SBTweak(key: "debugGestureEnabled", domain: .appStore, group: "Gestures",
                titleKey: "App Store debug gesture",
                detailKey: "Enables the hidden debug gesture in the App Store app."),
        // Diagnostics
        SBTweak(key: "iMessageDiagnosticsEnabled", domain: .globalPreferences, group: "Diagnostics",
                titleKey: "iMessage diagnostics",
                detailKey: "Enables the iMessage diagnostics logging preference."),
        SBTweak(key: "IDSDiagnosticsEnabled", domain: .globalPreferences, group: "Diagnostics",
                titleKey: "IDS diagnostics",
                detailKey: "Enables the Identity Services (IDS) diagnostics logging preference."),
        SBTweak(key: "VCDiagnosticsEnabled", domain: .globalPreferences, group: "Diagnostics",
                titleKey: "VC diagnostics",
                detailKey: "Enables the FaceTime/VideoConference diagnostics logging preference."),
        // Camera (verified customer-build preferences in com.apple.camera.plist)
        SBTweak(key: "CAMUserPreferenceEnableHistogram", domain: .camera, group: "Camera",
                titleKey: "Live histogram",
                detailKey: "Shows a real-time luminance/color histogram in the Camera viewfinder.",
                companionKeys: ["CAMFeatureDevelopmentEnableHistogram"]),
        SBTweak(key: "CAMUserPreferenceEnableZoomPIP", domain: .camera, group: "Camera",
                titleKey: "Telephoto zoom PIP",
                detailKey: "Shows a corner framing preview window when zoomed in."),
        SBTweak(key: "CAMUserPreferenceEnableCaptureIndicators", domain: .camera, group: "Camera",
                titleKey: "Viewfinder pro indicators",
                detailKey: "Enables top-bar capture indicators in the Camera viewfinder.",
                companionKeys: ["CAMFeatureDevelopmentCaptureIndicatorsSupported"]),
        SBTweak(key: "CAMUserPreferenceAlwaysShowExposureDurationIndicator", domain: .camera, group: "Camera",
                titleKey: "Always show shutter speed",
                detailKey: "Keeps the live exposure duration visible in the viewfinder."),
        SBTweak(key: "CAMUserPreferenceAlwaysShowWhiteBalanceIndicator", domain: .camera, group: "Camera",
                titleKey: "Always show white balance",
                detailKey: "Keeps the live white balance visible in the viewfinder."),
        SBTweak(key: "CAMUserPreferenceEnableFrontRearSimultaneousVideo", domain: .camera, group: "Camera",
                titleKey: "Dual front & rear video",
                detailKey: "Enables simultaneous front and rear video recording in Camera.",
                companionKeys: ["CAMUserPreferencePreserveFrontRearSimultaneousVideoEnabled"]),
        // Camera — device-gated preferences (from CameraUI CAMUserPreferences).
        // Each is honored only when its capability is supported; forcing it on in
        // com.apple.camera requests the feature where the device/build allows.
        SBTweak(key: "CAMUserPreferenceEnableProResControl", domain: .camera, group: "Camera",
                titleKey: "ProRes video control",
                detailKey: "Device-gated (ProRes video). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceEnableLinearDNGControl", domain: .camera, group: "Camera",
                titleKey: "RAW (Linear DNG) control",
                detailKey: "Device-gated (Linear DNG RAW). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceEnablePhotoFormatControl", domain: .camera, group: "Camera",
                titleKey: "Photo format control (RAW/HEIF)",
                detailKey: "Device-gated (high-resolution photo formats). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceEnablePALVideoFormats", domain: .camera, group: "Camera",
                titleKey: "PAL video formats",
                detailKey: "Device-gated (PAL video). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceEnableResponsiveShutter", domain: .camera, group: "Camera",
                titleKey: "Responsive (zero-lag) shutter",
                detailKey: "Device-gated (responsive shutter). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceEnhancedVideoStabilization", domain: .camera, group: "Camera",
                titleKey: "Enhanced video stabilization",
                detailKey: "Device-gated (enhanced stabilization). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceActionModeLowLightEnabled", domain: .camera, group: "Camera",
                titleKey: "Action mode low-light",
                detailKey: "Device-gated (Action mode). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceAutoLowLightVideoEnabled", domain: .camera, group: "Camera",
                titleKey: "Auto low-light video",
                detailKey: "Device-gated (auto low-light video). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceMixAudioWithOthers", domain: .camera, group: "Camera",
                titleKey: "Mix audio with other apps",
                detailKey: "Device-gated (mix audio). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceAudioWindRemoval", domain: .camera, group: "Camera",
                titleKey: "Audio wind removal",
                detailKey: "Device-gated (wind removal). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceLockWhiteBalanceDuringVideoRecording", domain: .camera, group: "Camera",
                titleKey: "Lock white balance in video",
                detailKey: "Device-gated (white-balance lock in video). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceContentAwareDistortionCorrection", domain: .camera, group: "Camera",
                titleKey: "Content-aware distortion correction",
                detailKey: "Device-gated (content-aware distortion correction). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceMirrorFrontCameraCaptures", domain: .camera, group: "Camera",
                titleKey: "Mirror front camera",
                detailKey: "Device-gated (mirrored front captures). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceEnableSemanticDevelopment", domain: .camera, group: "Camera",
                titleKey: "Semantic development (RAW styling)",
                detailKey: "Device-gated (semantic development). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceEnableDepthSuggestion", domain: .camera, group: "Camera",
                titleKey: "Depth suggestion in Photo mode",
                detailKey: "Device-gated (depth suggestion). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceHDR10BitVideoEnabled", domain: .camera, group: "Camera",
                titleKey: "HDR 10-bit video",
                detailKey: "Device-gated (HDR 10-bit video). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceEnableSuperWideAutoMacro", domain: .camera, group: "Camera",
                titleKey: "Super-wide auto macro",
                detailKey: "Device-gated (super-wide auto macro). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceShowImageAnalysis", domain: .camera, group: "Camera",
                titleKey: "Live Text / image analysis in viewfinder",
                detailKey: "Device-gated (image analysis). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceModernHDRBehavior", domain: .camera, group: "Camera",
                titleKey: "Modern HDR behavior",
                detailKey: "Device-gated (modern HDR). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceModernHDRKeepNormalPhoto", domain: .camera, group: "Camera",
                titleKey: "HDR keep normal photo",
                detailKey: "Device-gated (modern HDR). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferencesWantsSmartFramingAutoZoomDefault", domain: .camera, group: "Camera",
                titleKey: "Smart framing auto-zoom",
                detailKey: "Device-gated (smart framing). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferencesWantsSmartFramingAutoRotationDefault", domain: .camera, group: "Camera",
                titleKey: "Smart framing auto-rotation",
                detailKey: "Device-gated (smart framing). Forces this Camera feature on where supported; no effect on devices without it."),
        SBTweak(key: "CAMUserPreferenceEnableLockAsShutter", domain: .camera, group: "Camera",
                titleKey: "Lock button as shutter",
                detailKey: "Device-gated (internal builds). Forces this Camera feature on where supported; no effect on devices without it.",
                internalOnly: true),
        SBTweak(key: "CAMUserPreferenceDebugTransientAssets", domain: .camera, group: "Camera",
                titleKey: "Debug transient assets",
                detailKey: "Device-gated (internal builds). Forces this Camera feature on where supported; no effect on devices without it.",
                internalOnly: true),
        SBTweak(key: "CAMUserPreferenceDebugBurstRespectsEncodingSettings", domain: .camera, group: "Camera",
                titleKey: "Debug burst respects encoding",
                detailKey: "Device-gated (internal builds). Forces this Camera feature on where supported; no effect on devices without it.",
                internalOnly: true),
        // Display (QuartzCore / CoreAnimation)
        SBTweak(key: "SBDisableProximity", domain: .globalPreferences, group: "Display",
                titleKey: "Disable proximity sensor",
                detailKey: "Controls SBDisableProximity. Starts unset (nothing written) — tap the button to pick true or false, or back to unset to remove it.",
                explicitTriState: true),
        SBTweak(key: "CAEnableExternalHighRefreshRateAndVRR", domain: .coreAnimation, group: "Display",
                titleKey: "External display high refresh rate & VRR",
                detailKey: "Unlocks high refresh rate and Variable Refresh Rate (VRR) on external USB-C displays."),
        // Safari
        SBTweak(key: "DebugUnlimitedTabsEnabled", domain: .safari, group: "Safari",
                titleKey: "Unlimited Safari tabs",
                detailKey: "Removes Safari’s 500-tab limit."),
        SBTweak(key: "WBSAutoDarkModeEnabled", domain: .safari, group: "Safari",
                titleKey: "Safari automatic dark mode for web pages",
                detailKey: "Enables Safari’s built-in automatic dark appearance for light websites (iOS 27+).",
                minOSMajor: 27),
        // Clipboard
        SBTweak(key: "UseContinuity", domain: .pasteboard, group: "Clipboard",
                titleKey: "Disable Universal Clipboard only",
                detailKey: "Stops cross-device clipboard sync while keeping Handoff enabled.",
                onValue: false),
        SBTweak(key: "AnnounceAllPastes", domain: .pasteboard, group: "Clipboard",
                titleKey: "Announce all silent pastes",
                detailKey: "Forces the top paste banner even for silently allowed background reads."),
        SBTweak(key: "PlaySoundOnPaste", domain: .pasteboard, group: "Clipboard",
                titleKey: "Play sound on paste",
                detailKey: "Plays a system alert sound whenever an app reads or pastes from the clipboard."),
        // Accessibility & Haptics
        SBTweak(key: "AXSBackTapConfirmationBannerEnabled", domain: .accessibility, group: "Accessibility",
                titleKey: "Hide Back Tap confirmation banner",
                detailKey: "Suppresses the top notification banner when triggering Back Tap.",
                onValue: false),
        SBTweak(key: "AXSHapticMusicEnhancedPercussion", domain: .accessibility, group: "Accessibility",
                titleKey: "Music Haptics enhanced percussion",
                detailKey: "Boosts drum and percussion tactile feedback in Music Haptics."),
        SBTweak(key: "AXSHapticMusicEnhancedVocals", domain: .accessibility, group: "Accessibility",
                titleKey: "Music Haptics enhanced vocals",
                detailKey: "Boosts vocal tactile feedback in Music Haptics."),
        SBTweak(key: "AXSAssistiveTouchBubbleModeEnabled", domain: .accessibility, group: "Accessibility",
                titleKey: "AssistiveTouch bubble mode",
                detailKey: "Enables the floating bubble interaction style for AssistiveTouch."),
        // AirDrop
        SBTweak(key: "OverrideTimeLimitEveryoneMode", domain: .sharingd, group: "AirDrop",
                titleKey: "Keep AirDrop on Everyone",
                detailKey: "Overrides the 10-minute limit so AirDrop stays on “Everyone” instead of reverting to Contacts Only."),
        // Writing Direction
        SBTweak(key: "NSForceRightToLeftWritingDirection", domain: .globalPreferences, group: "Writing Direction",
                titleKey: "Force right-to-left layout",
                detailKey: "Forces the whole system UI into right-to-left writing direction, regardless of language. Force-restart after applying."),
        SBTweak(key: "NSForceLeftToRightWritingDirection", domain: .globalPreferences, group: "Writing Direction",
                titleKey: "Force left-to-right layout",
                detailKey: "Forces the whole system UI into left-to-right writing direction, regardless of language. Force-restart after applying."),
        // Liquid Glass
        SBTweak(key: "SBDisableGlassDock", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Disable the glass dock",
                detailKey: "Turns off the Liquid Glass dock background and uses the legacy opaque dock."),
        SBTweak(key: "SBDisableSpecularEverywhereUsingLSSAssertion", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Disable glass specular highlights",
                detailKey: "Removes the Liquid Glass specular/shine highlights across system surfaces."),
        SBTweak(key: "SBDisableSpecularEverywhere", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Disable all specular highlights",
                detailKey: "Removes Liquid Glass specular/shine highlights everywhere (non-assertion variant)."),
        SBTweak(key: "SBExcludeAllClearGlassShadows", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Remove clear-glass shadows",
                detailKey: "Drops the shadows cast behind clear Liquid Glass elements."),
        SBTweak(key: "SBExcludeDockShadow", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Remove dock shadow",
                detailKey: "Removes the shadow cast behind the dock."),
        SBTweak(key: "SBExcludeSearchShadow", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Remove search field shadow",
                detailKey: "Removes the shadow behind the Home Screen search field."),
        SBTweak(key: "SBDisallowGlassTime", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Disallow glass Lock Screen clock",
                detailKey: "Stops the Lock Screen time from using the Liquid Glass treatment."),

        // Control Center icon view layout (iOS 27.3)
        SBTweak(key: "ControlIconViewFontPointSize", domain: .globalPreferences, group: "Control Center",
                titleKey: "Icon font size",
                detailKey: "Point size of the Control Center icon glyphs.",
                slider: SBSliderSpec(minValue: 6, maxValue: 20, defaultValue: 11, step: 0.5, unitKey: "pt", secondsMultiplier: 1, isFloat: true)),
        SBTweak(key: "ControlIconViewFontWeight", domain: .globalPreferences, group: "Control Center",
                titleKey: "Icon font weight",
                detailKey: "Glyph weight, 0 (light) to 1 (bold).",
                slider: SBSliderSpec(minValue: 0, maxValue: 1, defaultValue: 0.55, step: 0.05, unitKey: "", secondsMultiplier: 1, isFloat: true)),
        SBTweak(key: "ControlIconViewVerticalOffset", domain: .globalPreferences, group: "Control Center",
                titleKey: "Icon vertical offset",
                detailKey: "Moves the glyph up (negative) or down (positive).",
                slider: SBSliderSpec(minValue: -20, maxValue: 20, defaultValue: -8, step: 0.5, unitKey: "pt", secondsMultiplier: 1, isFloat: true)),
        SBTweak(key: "ControlIconViewImageScale", domain: .globalPreferences, group: "Control Center",
                titleKey: "Icon image scale",
                detailKey: "Scale factor for the glyph image.",
                slider: SBSliderSpec(minValue: 0.5, maxValue: 2.0, defaultValue: 1.15, step: 0.05, unitKey: "x", secondsMultiplier: 1, isFloat: true)),
        SBTweak(key: "ControlIconViewTextlineAlignment", domain: .globalPreferences, group: "Control Center",
                titleKey: "Text line alignment",
                detailKey: "How the icon label lines are aligned.",
                textField: true, stringOptions: ["left", "center", "right"]),
        SBTweak(key: "ControlIconViewBaselineAlignment", domain: .globalPreferences, group: "Control Center",
                titleKey: "Baseline alignment",
                detailKey: "How the glyph sits on its baseline.",
                textField: true, stringOptions: ["left", "center", "right"]),
        SBTweak(key: "com.apple.SwiftUI.DisableSolarium", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Disable Liquid Glass",
                detailKey: "Reverts the UI to the iOS 18 non-glass style. On iOS 27+ this may cause visual bugs, especially in Control Center."),
        SBTweak(key: "SolariumForceFallback", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Enable Solarium Fallback",
                detailKey: "Gives every Liquid Glass element a gray background instead of the glass material."),
        SBTweak(key: "SolariumDisableOuterRefraction", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Disable Outer Refraction",
                detailKey: "Removes the outer refraction/edge bending on Liquid Glass surfaces."),
        SBTweak(key: "SolariumAllowHDR", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Disable Solarium HDR",
                detailKey: "Disables Liquid Glass HDR rendering.",
                onValue: false),
        SBTweak(key: "com.apple.SwiftUI.IgnoreSolariumLinkedOnCheck", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Ignore Liquid Glass app build check",
                detailKey: "Applies Liquid Glass to apps that were not built against the iOS 26+ SDK."),
        // Demo Mode — Apple Store demo / display-unit flags. Dangerous: can
        // lock the Home Screen, block Control Center, delete web clips.
        SBTweak(key: "SBStoreDemoAppLock", domain: .springboard, group: "Demo Mode",
                titleKey: "Store demo app lock",
                detailKey: "Locks the device to the demo app. Combine with other demo flags for full store-demo behaviour."),
        SBTweak(key: "SBAllowsTestingStoreDemoMode", domain: .springboard, group: "Demo Mode",
                titleKey: "Allow testing store demo mode",
                detailKey: "Permits SpringBoard's store-demo code paths to run."),
        SBTweak(key: "SBMenuBarDemoMode", domain: .springboard, group: "Demo Mode",
                titleKey: "Menu bar demo mode",
                detailKey: "Enables a menu-bar demo mode (iPad). Numeric value.",
                slider: SBSliderSpec(minValue: 0, maxValue: 3, defaultValue: 0, step: 1, unitKey: "", secondsMultiplier: 1)),
        SBTweak(key: "StoreDemoMode", domain: .demoSettings, group: "Demo Mode",
                titleKey: "Store demo mode",
                detailKey: "Turns Apple Store demo mode on. May lock the Home Screen and delete web clips on reboot."),
        SBTweak(key: "LockIcons", domain: .demoSettings, group: "Demo Mode",
                titleKey: "Lock Home Screen icons",
                detailKey: "While demo mode is on, prevents rearranging or editing Home Screen icons."),
        SBTweak(key: "FProgramNumber", domain: .demoSettings, group: "Demo Mode",
                titleKey: "Demo program number",
                detailKey: "Demo program ID (numeric).",
                slider: SBSliderSpec(minValue: 0, maxValue: 99, defaultValue: 0, step: 1, unitKey: "", secondsMultiplier: 1)),
        SBTweak(key: "NanoPressDemoMode", domain: .demoSettings, group: "Demo Mode",
                titleKey: "Nano press demo mode",
                detailKey: "Apple Watch press/demo mode. iOS 27 only.",
                minOSMajor: 27),
        SBTweak(key: "SBDisallowGlassButtons", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Disallow glass buttons",
                detailKey: "Stops SpringBoard buttons from using the Liquid Glass material."),
        SBTweak(key: "SBDisallowGlassLockScreen", domain: .globalPreferences, group: "Liquid Glass",
                titleKey: "Disallow glass on the Lock Screen",
                detailKey: "Turns off the Liquid Glass treatment across the Lock Screen."),
        // Animations
        SBTweak(key: "SBDisableSnapshots", domain: .globalPreferences, group: "Animations",
                titleKey: "Disable app snapshots",
                detailKey: "Stops SpringBoard from taking the App Switcher preview snapshots when you leave an app."),
        SBTweak(key: "SBDisableIconFlyInAnimation", domain: .globalPreferences, group: "Animations",
                titleKey: "Disable icon fly-in animation",
                detailKey: "Skips the animation of Home Screen icons flying in after unlocking or closing an app."),
        // Experimental (iOS 27.3 keys — available to every user to try)
        SBTweak(key: "SBForceAllAppsToSupportLimitedResizing", domain: .globalPreferences, group: "Experimental",
                titleKey: "Force all apps to support limited resizing",
                detailKey: "Lets every app be resized into the new limited window sizes, even apps that do not opt in."),
        SBTweak(key: "SBForceButterfly", domain: .globalPreferences, group: "Experimental",
                titleKey: "Force Butterfly",
                detailKey: "Forces the internal “Butterfly” layout mode on."),
        SBTweak(key: "SBHomeScreenShowsSearchButton", domain: .globalPreferences, group: "Spotlight",
                titleKey: "Show Home Screen search button",
                detailKey: "Shows the Search button above the dock on the Home Screen."),
        SBTweak(key: "SBHorizontalReachabilityEnabledIfSupported", domain: .globalPreferences, group: "Gestures",
                titleKey: "Horizontal Reachability",
                detailKey: "Enables horizontal Reachability on devices that support it."),
        SBTweak(key: "SBRequireFreshTouch", domain: .globalPreferences, group: "Experimental",
                titleKey: "Require fresh touch",
                detailKey: "Requires a new, fresh touch before certain gestures are recognized."),
        SBTweak(key: "SBShouldSupportVerticalBars", domain: .globalPreferences, group: "Experimental",
                titleKey: "Support vertical bars",
                detailKey: "Enables the vertical status-bar layout where supported."),
        SBTweak(key: "SBShowHingeAngleHUD", domain: .globalPreferences, group: "Developer",
                titleKey: "Show hinge angle HUD",
                detailKey: "Shows a developer overlay with the device hinge angle (foldable hardware)."),
        SBTweak(key: "SBStatusBarSingleTapOpensControlCenter", domain: .globalPreferences, group: "Status Bar",
                titleKey: "Single-tap status bar opens Control Center",
                detailKey: "Opens Control Center with a single tap on the status bar instead of a swipe."),
        SBTweak(key: "CornerPocket", domain: .globalPreferences, group: "Experimental",
                titleKey: "Corner Pocket",
                detailKey: "Writes the undocumented CornerPocket flag to SpringBoard as a dictionary ({ Enabled = true }). Experimental — test whether it has any effect on your build. Force-restart after applying.",
                onValue: ["Enabled": true]),
        // Developer
        SBTweak(key: "BKDigitizerVisualizeTouches", domain: .backboardd, group: "Developer",
                titleKey: "Visualize touches",
                detailKey: "Shows on-screen touch points system-wide (backboardd)."),
        SBTweak(key: "BKHideAppleLogoOnLaunch", domain: .backboardd, group: "Developer",
                titleKey: "Hide Apple logo on launch",
                detailKey: "Hides the Apple logo shown during boot/launch (backboardd)."),
        SBTweak(key: "MetalForceHudEnabled", domain: .globalPreferences, group: "Developer",
                titleKey: "Metal performance HUD",
                detailKey: "Forces the Metal performance overlay on apps that render with Metal."),
        SBTweak(key: "AccessoryDeveloperEnabled", domain: .globalPreferences, group: "Developer",
                titleKey: "Accessory developer mode",
                detailKey: "Enables the accessory developer options."),
        SBTweak(key: "SBShowStatusBarOverridesForRecording", domain: .globalPreferences, group: "Status Bar",
                titleKey: "Show recording status bar override",
                detailKey: "Shows the status bar override indicator while the screen is being recorded."),
        SBTweak(key: "SBSuppressScreenSharingStatusBarOverridePreferenceKey", domain: .globalPreferences, group: "Status Bar",
                titleKey: "Hide screen-sharing status bar override",
                detailKey: "Suppresses the status bar override that appears on this device during screen sharing."),
        SBTweak(key: "SBLandscapeOverrideEnabled", domain: .globalPreferences, group: "Display",
                titleKey: "Force landscape override",
                detailKey: "Forces SpringBoard to allow landscape orientation on devices that normally stay portrait."),
        SBTweak(key: "BKDigitizerVisualizeHitTestRegions", domain: .backboardd, group: "Developer",
                titleKey: "Visualize hit-test regions",
                detailKey: "Outlines touch hit-test regions on screen system-wide (backboardd)."),
        SBTweak(key: "BKVisualizeMousePointer", domain: .backboardd, group: "Developer",
                titleKey: "Visualize mouse pointer",
                detailKey: "Shows a debug overlay for the mouse/trackpad pointer (backboardd)."),
        SBTweak(key: "BKShowBuildNumber", domain: .backboardd, group: "Developer",
                titleKey: "Show build number",
                detailKey: "Shows the iOS build number overlaid on screen (backboardd)."),
        // Wi-Fi
        SBTweak(key: "ShowWiFiAwareUI", domain: .wifiUI, group: "Wi-Fi",
                titleKey: "Show Wi-Fi Aware UI",
                detailKey: "Reveals the hidden Wi-Fi Aware interface in Settings."),
        SBTweak(key: "ShowWiFiUI", domain: .wifiUI, group: "Wi-Fi",
                titleKey: "Show Wi-Fi UI",
                detailKey: "Reveals additional hidden Wi-Fi interface options in Settings.",
                onValue: "true"),
        // Spotlight search
        SBTweak(key: "SBSearchDisabledShortcuts", domain: .globalPreferences, group: "Spotlight",
                titleKey: "Disable Spotlight shortcuts",
                detailKey: "Turns off suggested app shortcuts in Spotlight search.",
                onValue: true),
        SBTweak(key: "SBSearchDisabledDomains", domain: .globalPreferences, group: "Spotlight",
                titleKey: "Disable Spotlight search domains",
                detailKey: "Excludes certain result categories from Spotlight search.",
                onValue: true),
        // Memory / debugging
        SBTweak(key: "SBDisableAutomaticMallocStackLogging", domain: .globalPreferences, group: "Developer",
                titleKey: "Disable malloc stack logging",
                detailKey: "Stops SpringBoard from auto-recording memory allocation stacks (a debugging aid).",
                onValue: true),
        SBTweak(key: "SBEnableDynamicJetsamLimits", domain: .globalPreferences, group: "Developer",
                titleKey: "Dynamic Jetsam memory limits",
                detailKey: "Lets SpringBoard vary per-app memory (Jetsam) limits dynamically.",
                onValue: true),
        // Alerts — suppress specific system alerts (global flags; off removes the key).
        SBTweak(key: "SBSupressAlertsForKeynote", domain: .globalPreferences, group: "Alerts",
                titleKey: "Suppress alerts during Keynote",
                detailKey: "Hides system alerts while a Keynote presentation is running.",
                onValue: true),
        SBTweak(key: "SBSuppressNoSimAlert", domain: .globalPreferences, group: "Alerts",
                titleKey: "Suppress \u{201C}No SIM\u{201D} alert",
                detailKey: "Stops the \u{201C}No SIM Card Installed\u{201D} alert from appearing.",
                onValue: true),
        // Writable SpringBoard feature flags read from standardUserDefaults
        // (com.apple.springboard), from SBHardwareButtonHintDropletViewController /
        // SBBannerAuthority / SBApplicationShortcutStore in SpringBoard 26.1.
        SBTweak(key: "SBHardwareButtonHintDropletsEnabled", domain: .springboard, group: "Hardware Buttons",
                titleKey: "Hardware button hint droplets",
                detailKey: "Shows the hint droplets near the hardware buttons (e.g. Action button / Camera Control)."),
        SBTweak(key: "SBHardwareButtonHintDropletsAlwaysVisibleInSnapshots", domain: .springboard, group: "Hardware Buttons",
                titleKey: "Keep button hints in screenshots",
                detailKey: "Keeps the hardware-button hint droplets visible in snapshots and screenshots."),
        SBTweak(key: "SBAllowNotificationsDuringScreenSharing", domain: .springboard, group: "Notifications",
                titleKey: "Allow notifications while screen sharing",
                detailKey: "Shows notification banners even while the screen is being shared or recorded."),
        SBTweak(key: "SBSuppressAppShortcutTruncation", domain: .springboard, group: "Home Screen",
                titleKey: "Don\u{2019}t truncate Quick Action titles",
                detailKey: "Stops SpringBoard from truncating long titles in the Home Screen Quick Actions menu."),
        // From SpringBoardFoundation (SBLocalDefaults / SBFMobileKeyBag). SpringBoard
        // migrates SBShowInternalWidgets into com.apple.chronod/showInternalWidgets on
        // launch, so that durable key is targeted directly.
        SBTweak(key: "showInternalWidgets", domain: .chronod, group: "Developer",
                titleKey: "Show internal widgets",
                detailKey: "Enables internal/debug widgets in the widget gallery (the durable com.apple.chronod key SpringBoard migrates SBShowInternalWidgets into)."),
        SBTweak(key: "SBOnenessUnlockPrototyping", domain: .springboard, group: "Developer",
                titleKey: "Oneness unlock prototyping",
                detailKey: "Internal unlock-flow prototyping flag from SpringBoardFoundation; effect is gated to internal builds.",
                internalOnly: true),
        // --- SpringBoardFoundation bound defaults (BSAbstractDefaultDomain
        // _bindProperty:withDefaultKey:) persisting to com.apple.springboard. ---
        // Status Bar
        // Home Screen
        SBTweak(key: "SBUseFlatIconsEverywhere", domain: .globalPreferences, group: "Home Screen",
                titleKey: "Use flat icons everywhere",
                detailKey: "Forces flat (non-glass) icon rendering across the Home Screen."),
        SBTweak(key: "SBDisableParallax", domain: .globalPreferences, group: "Home Screen",
                titleKey: "Disable wallpaper parallax",
                detailKey: "Turns off the parallax motion effect on the wallpaper and icons."),
        SBTweak(key: "SBDisableParallaxOnPageControl", domain: .globalPreferences, group: "Home Screen",
                titleKey: "Disable parallax on page dots",
                detailKey: "Turns off the parallax effect on the Home Screen page dots."),
        SBTweak(key: "SBDisableDockSpecular", domain: .globalPreferences, group: "Home Screen",
                titleKey: "Disable dock highlight",
                detailKey: "Removes the specular glass highlight on the dock."),
        SBTweak(key: "SBDisableFolderSpecular", domain: .globalPreferences, group: "Home Screen",
                titleKey: "Disable folder highlight",
                detailKey: "Removes the specular glass highlight on folders."),
        SBTweak(key: "SBDisableWidgetSpecular", domain: .globalPreferences, group: "Home Screen",
                titleKey: "Disable widget highlight",
                detailKey: "Removes the specular glass highlight on widgets."),
        // Hardware Buttons
        SBTweak(key: "SBDisableHomeButton", domain: .globalPreferences, group: "Hardware Buttons",
                titleKey: "Disable Home button",
                detailKey: "Disables the Home button. Use with caution on devices that rely on it."),
        SBTweak(key: "SBDisableHomeButtonDoublePress", domain: .globalPreferences, group: "Hardware Buttons",
                titleKey: "Disable Home double-press",
                detailKey: "Turns off the double-press Home button shortcut."),
        // Gestures
        SBTweak(key: "SBUseSystemGestures", domain: .globalPreferences, group: "Gestures",
                titleKey: "Enable system gestures",
                detailKey: "Enables the system edge and multitasking gestures."),
        // Lock Screen
        SBTweak(key: "SBHideNotifications", domain: .globalPreferences, group: "Lock Screen",
                titleKey: "Hide Lock Screen notifications",
                detailKey: "Hides notifications on the Lock Screen."),
        SBTweak(key: "SBShowLegalTextOnLockScreen", domain: .globalPreferences, group: "Lock Screen",
                titleKey: "Show legal text on Lock Screen",
                detailKey: "Shows regulatory/legal text on the Lock Screen."),
        // Camera
        SBTweak(key: "SBSimulateCaptureButtonUsingActionButton", domain: .globalPreferences, group: "Camera",
                titleKey: "Camera Control via Action button",
                detailKey: "Simulates the Camera Control button using the Action button."),
        SBTweak(key: "SBCaptureButtonEnableCameraPose", domain: .globalPreferences, group: "Camera",
                titleKey: "Camera Control pose",
                detailKey: "Enables the Camera Control pose feature."),
        // Power
        // Display
        SBTweak(key: "SBEnableVideoRotation", domain: .globalPreferences, group: "Display",
                titleKey: "Enable video rotation",
                detailKey: "Allows the screen to rotate during video playback."),
        // Notifications
        SBTweak(key: "SBBatteryWidgetAlwaysAvailable", domain: .globalPreferences, group: "Notifications",
                titleKey: "Battery widget always available",
                detailKey: "Keeps the battery widget available regardless of device support."),
        SBTweak(key: "SBNotificationCenterUseDuet", domain: .globalPreferences, group: "Notifications",
                titleKey: "Use Duet in Notification Center",
                detailKey: "Uses the Duet suggestion engine inside Notification Center."),
        // Developer
        SBTweak(key: "SBShowInternalApps", domain: .globalPreferences, group: "Developer",
                titleKey: "Show internal apps",
                detailKey: "Reveals internal/hidden Apple system apps on the Home Screen."),
        // Experimental
        SBTweak(key: "SBPlaySoundOnDeviceWake", domain: .globalPreferences, group: "Experimental",
                titleKey: "Play sound on wake",
                detailKey: "Plays a sound each time the device wakes."),
    ] + SBProfileCatalog.tweaks + SUCatalog.tweaks

    /// On iOS 27+, `/private/var/mobile/Library/Preferences/com.apple.springboard.plist`
    /// is unwritable from a sandboxed app and SpringBoard does not pick up its keys
    /// from `.GlobalPreferences.plist`. Show only `.GlobalPreferences` tweaks on iOS 27+.
    static var springboardDomainWritable: Bool {
        !ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
    }

    /// Every catalog tweak is shown so the SpringBoard-domain switches can be
    /// tested on iOS 27 too; `springboardDomainWritable` still reports whether
    /// those writes are expected to stick.
    static var availableTweaks: [SBTweak] {
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        return tweaks.filter { ($0.minOSMajor ?? 0) <= major }
    }

    static var availableGroups: [String] {
        let active = Set(availableTweaks.map(\.group))
        return groups.filter { active.contains($0) }
    }

    static func availableTweaks(for domains: Set<PlistDomain>) -> [SBTweak] {
        availableTweaks.filter { domains.contains($0.domain) }
    }

    static func availableGroups(for domains: Set<PlistDomain>) -> [String] {
        let active = Set(availableTweaks(for: domains).map(\.group))
        return groups.filter { active.contains($0) }
    }

    static func tweaks(in group: String, domains: Set<PlistDomain>) -> [SBTweak] {
        availableTweaks(for: domains).filter { $0.group == group }
    }

    static func tweaks(in group: String) -> [SBTweak] {
        availableTweaks.filter { $0.group == group }
    }

    static func tweaks(for domain: PlistDomain) -> [SBTweak] {
        availableTweaks.filter { $0.domain == domain }
    }
}

@MainActor
final class SpringBoardModel: ObservableObject {
    /// Desired on/off state per key, seeded from disk.
    @Published var state: [String: Bool] = [:]
    /// Desired slider value (in the tweak's own units) per slider-tweak key.
    @Published var sliderValues: [String: Double] = [:]
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?
    @Published var loaded = false
    @Published var diagnostics = ""
    /// Set when an apply succeeded, so the view can offer a NeoSpring respring.
    @Published var suggestRespring = false

    private var baseline: [String: Bool] = [:]
    private var baselineSliders: [String: Double] = [:]
    /// Explicit-default bool keys that are not yet present on disk, so Apply
    /// writes them even when the toggle still shows the default value.
    /// Three-state values for explicit tri-state keys: "unset" / "true" / "false".
    @Published var explicitState: [String: String] = [:]
    private var baselineExplicit: [String: String] = [:]
    /// Free-text values per text-field tweak, seeded from disk.
    @Published var textValues: [String: String] = [:]
    private var baselineText: [String: String] = [:]

    var accessMethod: String { PlistStore.shared.accessMethod }
    var hasBackup: Bool { PlistDomain.allCases.contains { PlistStore.shared.hasBackup($0) } }

    func hasBackup(for domains: Set<PlistDomain>) -> Bool {
        domains.contains { PlistStore.shared.hasBackup($0) }
    }

    var dirty: Bool { state != baseline }

    func isDirty(for domains: Set<PlistDomain>) -> Bool {
        SBCatalog.availableTweaks(for: domains).contains { tweak in
            if tweak.textField {
                return (textValues[tweak.key] ?? "") != (baselineText[tweak.key] ?? "")
            }
            if tweak.explicitTriState {
                return (explicitState[tweak.key] ?? "unset") != (baselineExplicit[tweak.key] ?? "unset")
            }
            if state[tweak.key] != baseline[tweak.key] { return true }
            if tweak.slider != nil, state[tweak.key] == true,
               sliderValues[tweak.key] != baselineSliders[tweak.key] { return true }
            return false
        }
    }

    func load() async {
        guard !loaded else { return }
        let store = PlistStore.shared
        let activeDomains = Array(Set(SBCatalog.availableTweaks.map(\.domain)))
        let (snapshot, sliders, texts, explicit): ([String: Bool], [String: Double], [String: String], [String: String]) = await Task.detached {
            var result: [String: Bool] = [:]
            var sliderResult: [String: Double] = [:]
            var textResult: [String: String] = [:]
            var explicitResult: [String: String] = [:]
            for domain in activeDomains {
                let dict = store.dictionary(for: domain)
                for tweak in SBCatalog.tweaks(for: domain) {
                    if tweak.textField {
                        if tweak.numericField, let n = dict[tweak.effectiveKey] as? NSNumber {
                            textResult[tweak.key] = n.stringValue
                        } else {
                            textResult[tweak.key] = dict[tweak.effectiveKey] as? String ?? ""
                        }
                        continue
                    }
                    if tweak.explicitTriState {
                        if let v = dict[tweak.effectiveKey] as? Bool { explicitResult[tweak.key] = v ? "true" : "false" }
                        else { explicitResult[tweak.key] = "unset" }
                        continue
                    }
                    if let spec = tweak.slider {
                        result[tweak.key] = dict[tweak.effectiveKey] != nil
                        if let raw = dict[tweak.effectiveKey] as? NSNumber {
                            sliderResult[tweak.key] = (raw.doubleValue / spec.secondsMultiplier)
                                .clamped(spec.minValue, spec.maxValue)
                        } else {
                            sliderResult[tweak.key] = spec.defaultValue
                        }
                    } else if tweak.onValue != nil {
                        result[tweak.key] = dict[tweak.effectiveKey] != nil
                    } else {
                        result[tweak.key] = (dict[tweak.effectiveKey] as? Bool) ?? false
                    }
                }
            }
            return (result, sliderResult, textResult, explicitResult)
        }.value
        state = snapshot
        baseline = snapshot
        explicitState = explicit
        baselineExplicit = explicit
        sliderValues = sliders
        baselineSliders = sliders
        textValues = texts
        baselineText = texts
        loaded = true
    }

    func apply(domains: Set<PlistDomain> = Set(PlistDomain.allCases)) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Applying changes…")
        log = []
        let collector = LineCollector(tag: "springboard")
        let desired = state
        let base = baseline
        let desiredSliders = sliderValues
        let baseSliders = baselineSliders
        let desiredText = textValues
        let baseText = baselineText
        let desiredExplicit = explicitState
        let baseExplicit = baselineExplicit
        let store = PlistStore.shared
        let targetDomains = PlistDomain.allCases.filter { domains.contains($0) }

        let result: Result<(reboot: Bool, globalOff: Bool, reverted: Bool), Error> = await Task.detached(priority: .userInitiated) {
            do {
                // Only .GlobalPreferences is cached by cfprefsd across the whole
                // system and needs a full reboot; every other domain is picked
                // up by a SpringBoard restart. Track whether a global write
                // happened so Apply can suggest the lighter respring otherwise.
                var touchedGlobal = false
                // A GlobalPreferences key turned OFF this apply: cfprefsd re-flushes
                // its cached (old) value over a bare removal, so the UI must tell
                // the user to force-restart promptly rather than wait.
                var globalOff = false
                // Accumulate changes per domain first so a tweak can also mirror
                // its key into another domain (e.g. .globalPreferences) even when
                // that domain is iterated earlier.
                var perDomain: [PlistDomain: [String: Any?]] = [:]
                func stage(_ value: Any?, forKey key: String, in domain: PlistDomain) {
                    // updateValue keeps an explicit nil in the dictionary; a plain
                    // subscript assignment of nil would drop the key.
                    perDomain[domain, default: [:]].updateValue(value, forKey: key)
                }
                for domain in targetDomains {
                    for tweak in SBCatalog.tweaks(for: domain) {
                        let targets = [domain] + tweak.mirrorDomains
                        if tweak.textField {
                            guard (desiredText[tweak.key] ?? "") != (baseText[tweak.key] ?? "") else { continue }
                            let v = (desiredText[tweak.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            let value: Any?
                            if v.isEmpty {
                                value = Optional<Any>.none
                            } else if tweak.numericField, let n = Int(v) {
                                value = NSNumber(value: n)
                            } else {
                                value = v
                            }
                            for d in targets { stage(value, forKey: tweak.effectiveKey, in: d) }
                            continue
                        }
                        if tweak.explicitTriState {
                            let want = desiredExplicit[tweak.key] ?? "unset"
                            guard want != (baseExplicit[tweak.key] ?? "unset") else { continue }
                            let value: Any?
                            switch want {
                            case "true": value = true
                            case "false": value = false
                            default: value = Optional<Any>.none
                            }
                            for d in targets { stage(value, forKey: tweak.effectiveKey, in: d) }
                            continue
                        }
                        let toggleChanged = desired[tweak.key] != base[tweak.key]
                        let sliderChanged = tweak.slider != nil && desired[tweak.key] == true
                            && desiredSliders[tweak.key] != baseSliders[tweak.key]
                        guard toggleChanged || sliderChanged else { continue }
                        if desired[tweak.key] == true {
                            let value: Any?
                            if let spec = tweak.slider {
                                let minutes = (desiredSliders[tweak.key] ?? spec.defaultValue)
                                    .clamped(spec.minValue, spec.maxValue)
                                value = spec.isFloat
                                    ? (minutes * spec.secondsMultiplier)
                                    : Int((minutes * spec.secondsMultiplier).rounded())
                            } else {
                                value = tweak.onValue ?? true
                            }
                            for d in targets {
                                stage(value, forKey: tweak.effectiveKey, in: d)
                                for extra in tweak.companionKeys { stage(true, forKey: extra, in: d) }
                            }
                        } else {
                            // For a plain boolean toggle, write an explicit false
                            // instead of removing the key: cfprefsd caches the
                            // domain and re-flushes its old value over a bare
                            // removal, so an unambiguous false on disk survives the
                            // force-restart. Sliders / custom onValue keep removal,
                            // since false is not their "off".
                            let offValue: Any? = (tweak.slider == nil && tweak.onValue == nil)
                                ? false : Optional<Any>.none
                            for d in targets {
                                stage(offValue, forKey: tweak.effectiveKey, in: d)
                                for extra in tweak.companionKeys { stage(offValue, forKey: extra, in: d) }
                                if d == .globalPreferences { globalOff = true }
                            }
                        }
                    }
                }
                var reverted = false
                for domain in PlistDomain.allCases {
                    guard let changes = perDomain[domain], !changes.isEmpty else { continue }
                    if try store.write(domain, changes: changes, log: { collector.add($0) }) { reverted = true }
                    if domain == .globalPreferences { touchedGlobal = true }
                }
                return .success((touchedGlobal, globalOff, reverted))
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value

        busy = false
        log = collector.snapshot
        switch result {
        case .success(let flags):
            let requiresReboot = flags.reboot
            for tweak in SBCatalog.availableTweaks(for: domains) {
                if tweak.textField {
                    baselineText[tweak.key] = textValues[tweak.key] ?? ""
                    continue
                }
                if tweak.explicitTriState {
                    baselineExplicit[tweak.key] = explicitState[tweak.key] ?? "unset"
                    continue
                }
                baseline[tweak.key] = desired[tweak.key]
                if tweak.slider != nil { baselineSliders[tweak.key] = desiredSliders[tweak.key] }
            }
            suggestRespring = !requiresReboot
            if flags.reverted {
                suggestRespring = false
                alertMessage = L("iOS wrote the old values back right after saving \u{2014} the system reverted the change. Force-restart your device now; if it keeps reverting, apply once more.")
            } else if requiresReboot && flags.globalOff {
                alertMessage = L("Turned options off and verified on disk. Force-restart your device now \u{2014} don\u{2019}t respring and don\u{2019}t wait, or iOS may write the old values back.")
            } else if requiresReboot {
                alertMessage = L("Saved to GlobalPreferences and verified on disk. Wait 1–2 minutes for the change to settle, then force-restart your device (don\u{2019}t respring) to apply it.")
            } else {
                alertMessage = L("Changes written. Refresh SpringBoard to apply them.")
            }
        case .failure(let error):
            suggestRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func restoreOriginal(domains: Set<PlistDomain> = Set(PlistDomain.allCases)) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Restoring…")
        log = []
        let collector = LineCollector(tag: "springboard")
        let store = PlistStore.shared
        let targetDomains = PlistDomain.allCases.filter { domains.contains($0) && store.hasBackup($0) }
        let result: Result<Bool, Error> = await Task.detached(priority: .userInitiated) {
            do {
                var touchedGlobal = false
                for domain in targetDomains {
                    _ = try store.restore(domain, log: { collector.add($0) })
                    if domain == .globalPreferences { touchedGlobal = true }
                }
                return .success(touchedGlobal)
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success(let requiresReboot):
            loaded = false
            await load()
            suggestRespring = !requiresReboot
            if requiresReboot {
                alertMessage = L("Original GlobalPreferences restored and verified on disk. Wait 1–2 minutes, then force-restart your device (don\u{2019}t respring) to apply it.")
            } else {
                alertMessage = L("Original preferences restored. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            suggestRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func runDiagnostics() async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Running diagnostics…")
        let text = await Task.detached { PlistStore.shared.diagnostics() }.value
        diagnostics = text
        busy = false
    }
}

private extension Double {
    func clamped(_ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, self)) }
}
