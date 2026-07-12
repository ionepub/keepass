import Foundation

#if os(iOS)
import UIKit
typealias Pasteboard = UIPasteboard
typealias LocalizedIndexedCollation = UILocalizedIndexedCollation
#elseif os(macOS)
import AppKit
typealias Pasteboard = NSPasteboard

class LocalizedIndexedCollation {
    static var current: LocalizedIndexedCollation { LocalizedIndexedCollation() }
    var sectionTitles: [String] {
        Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ#").map { String($0) }
    }
}
#endif

extension Pasteboard {
    static func setString(_ string: String) {
        #if os(iOS)
        general.string = string
        #elseif os(macOS)
        general.clearContents()
        general.setString(string, forType: .string)
        #endif
    }

    static func clear() {
        #if os(iOS)
        general.string = ""
        #elseif os(macOS)
        general.clearContents()
        #endif
    }
}

extension String {
    var isLetter: Bool {
        guard count == 1 else { return false }
        return unicodeScalars.allSatisfy { CharacterSet.letters.contains($0) }
    }
}
