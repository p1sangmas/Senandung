//  LyricsWidgetOptions.swift (app + widget)

import AppIntents
import CoreGraphics

/// What "Edit Widget" offers.
struct LyricsWidgetOptions: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Live Lyrics"

    @Parameter(title: "Text Size", default: .standard) var textSize: LyricsTextSize
    @Parameter(title: "Show Second Line", default: true) var showsSecondLine: Bool
    @Parameter(title: "Album Cover Color", default: false) var usesCoverColor: Bool
}

enum LyricsTextSize: String, AppEnum {
    case standard, large, extraLarge

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Text Size"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .standard: "Standard", .large: "Large", .extraLarge: "Extra Large",
    ]

    var scale: CGFloat {
        switch self {
        case .standard: return 1
        case .large: return 1.25
        case .extraLarge: return 1.5
        }
    }
}
