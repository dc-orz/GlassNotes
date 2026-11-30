import NoteCore
import NoteDesign
import SwiftUI

struct DesktopFontPreference: DynamicProperty {
    @AppStorage("desktopDefaultFontSize") var size: NoteFontSize = .standard
}

extension NoteFontSize {
    var label: String {
        switch self {
        case .small: "小"
        case .standard: "标准"
        case .large: "大"
        case .extraLarge: "特大"
        }
    }

    var typography: Tokens.TypeStyle.NoteType {
        switch self {
        case .small: Tokens.TypeStyle.smallNote
        case .standard: Tokens.TypeStyle.standardNote
        case .large: Tokens.TypeStyle.largeNote
        case .extraLarge: Tokens.TypeStyle.extraLargeNote
        }
    }
}
