import LineformCore

extension ReadingProfile {
    /// The profile as the phone lays it out: half the margin the Mac keeps at each side, so a
    /// phone's narrow screen gives the text the width (owner review B, 2026-11-27). Write and
    /// Read use the same, so switching mode never moves the text sideways.
    var onPhone: ReadingProfile {
        var phone = self
        phone.marginWidth = marginWidth / 2
        return phone
    }
}
