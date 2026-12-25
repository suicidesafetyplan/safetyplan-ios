import SwiftUI
import Testing
import UIKit
@testable import SafetyPlan

struct ColorTests {
    /// SwiftUI does this during some animations. A color that insists on the main thread closes the app.
    @Test func colorsCanBeWorkedOutOnAnyThread() async {
        let color = UIColor(Color.action)
        let isDifferent = await Task.detached {
            color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)) != color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        }.value
        #expect(isDifferent)
    }
}
