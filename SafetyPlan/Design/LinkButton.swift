import SwiftUI
import UIKit

/// A button that opens a call, a message, a map or a website, and says so when nothing on the device can.
/// It opens at once: before a call the system asks, and a message is sent only by the person.
struct LinkButton<Label: View>: View {
    let url: URL
    /// Offered to copy when the link doesn't open.
    var number: String?
    var problem = "problem.cantOpen"
    @ViewBuilder let label: Label
    @Environment(\.openURL) private var openURL
    @State private var failed = false

    var body: some View {
        Button { openURL(url) { accepted in failed = !accepted } } label: { label }
            .alert(number.map(\.asNumber) ?? localized(problem), isPresented: $failed) {
                if let number { Button("crisis.copyNumber") { UIPasteboard.general.string = number } }
                Button("common.close", role: .cancel) {}
            } message: {
                if number != nil { Text(localized(problem)) }
            }
    }
}
