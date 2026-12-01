import Foundation

/// The web pages both apps link to: the guide, the privacy policy and the terms of use. The
/// Mac's Help menu (`AppMenuConfiguration`) forwards to these; the iPhone's Menu sheet opens them
/// from its Document section.
public enum LineformLinks {
    public static let privacyPolicyURL = "https://lineform.app/privacy"
    public static let termsOfUseURL = "https://lineform.app/terms"
    public static let guideURL = "https://lineform.app/info/"

    /// The App Store listing. Mac and iPhone are one listing (universal purchase), so this is also
    /// "Lineform for iPhone" from the Mac and "Lineform for Mac" from the iPhone.
    public static let appStoreID = "6800480078"
    public static let appStoreURL = "https://apps.apple.com/app/id\(appStoreID)"
    /// The App Store's write-a-review page (Apple's documented link for an in-app button).
    public static let writeReviewURL = "https://apps.apple.com/app/id\(appStoreID)?action=write-review"
    /// The same page, opened straight in the Mac App Store app instead of Safari.
    public static let macWriteReviewURL = "macappstore://apps.apple.com/app/id\(appStoreID)?action=write-review"
    public static let supportEmail = "support@lineform.app"

    /// A new email to support with the app version and system filled in, nothing else.
    public static func feedbackMailURL(appVersion: String, system: String) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = supportEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: "Lineform feedback"),
            URLQueryItem(name: "body", value: "\n\n—\nLineform \(appVersion) · \(system)"),
        ]
        return components.url
    }
}

/// The script that turns the first-launch intro page (`FirstLaunchIntro/index.html`) into artwork
/// for a card: no tagline, no Start button, no tuning panel, a transparent page, the wordmark at
/// `wordmarkWidth` of the page's width and the colour field at `colorBoost` (the iPhone welcome's
/// 1.8). Both apps inject it at document end; the Mac's own intro never gets it.
public enum IntroArtworkScript {
    public static func source(wordmarkWidthPercent: Int, colorBoost: Double) -> String {
        """
        (function () {
          var style = document.createElement('style');
          style.textContent = [
            'html, body { background: transparent !important; }',
            '.intro-shell { min-height: 0 !important; -webkit-backdrop-filter: none !important; backdrop-filter: none !important; }',
            '.wordmark-stage { padding: 0 !important; }',
            '.wordmark-wrap { width: \(wordmarkWidthPercent)vw !important; }',
            '.intro-tagline, .start-button, .tuning-panel { display: none !important; }'
          ].join('\\n');
          document.head.appendChild(style);
          window.lineformIntroColorBoost = \(colorBoost);
        })();
        """
    }
}
