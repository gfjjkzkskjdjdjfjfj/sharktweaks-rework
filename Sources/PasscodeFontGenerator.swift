import UIKit
import CoreText
import UniformTypeIdentifiers

/// Renders digits 0-9 from a user-supplied .ttf/.otf font into transparent
/// 150x150 PNG files for the passcode keypad.
enum PasscodeFontGenerator {
    static let canvasSize: CGFloat = 150

    static func registerFont(at url: URL) throws -> String {
        var error: Unmanaged<CFError>?
        _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let descriptor = descriptors.first else {
            throw NSError(domain: "PasscodeFont", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Не удалось прочитать шрифт. Убедитесь, что это корректный .ttf/.otf файл."
            ])
        }
        let ctFont = CTFontCreateWithFontDescriptor(descriptor, 12, nil)
        let postScript = CTFontCopyPostScriptName(ctFont) as String
        guard !postScript.isEmpty, UIFont(name: postScript, size: 12) != nil else {
            throw NSError(domain: "PasscodeFont", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Шрифт загружен, но не удалось создать шрифт для отрисовки."
            ])
        }
        return postScript
    }

    static func generateDigits(postScriptName: String, fontSize: CGFloat, white: Bool) throws -> [Data] {
        guard let font = UIFont(name: postScriptName, size: fontSize) else {
            throw NSError(domain: "PasscodeFont", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "Шрифт недоступен для отрисовки."
            ])
        }
        let color: UIColor = white ? .white : .black
        var result: [Data] = []
        result.reserveCapacity(10)

        for digit in 0...9 {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = false
            let size = CGSize(width: canvasSize, height: canvasSize)
            let renderer = UIGraphicsImageRenderer(size: size, format: format)
            let image = renderer.image { _ in
                let text = "\(digit)" as NSString
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: color
                ]
                let textSize = text.size(withAttributes: attrs)
                let origin = CGPoint(
                    x: (canvasSize - textSize.width) / 2.0,
                    y: (canvasSize - textSize.height) / 2.0
                )
                text.draw(at: origin, withAttributes: attrs)
            }
            guard let cgImage = image.cgImage else {
                throw NSError(domain: "PasscodeFont", code: 4, userInfo: [
                    NSLocalizedDescriptionKey: "Не удалось отрисовать цифру \(digit)."
                ])
            }
            result.append(try ThemeImages.encoded(cgImage))
        }
        return result
    }
}
