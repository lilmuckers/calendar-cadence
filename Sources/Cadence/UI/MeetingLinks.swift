import CadenceCore
import SwiftUI

extension View {
    /// Links clicked inside (notes, attachments) open for `meeting`: its browser profile, its webmail.
    func opensLinks(for meeting: Meeting, state: AppState) -> some View {
        environment(\.openURL, OpenURLAction { url in
            state.openLink(url, for: meeting)
            return .handled
        })
    }
}
