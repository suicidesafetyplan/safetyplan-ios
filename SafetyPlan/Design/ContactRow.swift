import SwiftUI
import UIKit

/// One person: the name, the number, and round Call and Text buttons. The same on Plan and Crisis.
/// Where the device can't call or text, or the number can't be dialed, there is Copy instead.
struct ContactRow: View {
    let contact: PlanItem
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.phoneAbility) private var ability

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 10))
        layout {
            VStack(alignment: .leading, spacing: 1) {
                Text(contact.displayName.isolated).ownWords(contact.displayName).foregroundStyle(Color.ink)
                if let number, contact.displayName != number {
                    Text(number.isolated).type(15).foregroundStyle(Color.quiet)
                }
                if number != nil, PhoneNumber.dial(number) == nil {
                    Text("contact.badNumber").type(15).foregroundStyle(Color.quiet)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let number {
                PhoneButtons(name: contact.displayName, number: number, ability: ability)
            }
        }
        .padding(.vertical, 5)
        .frame(minHeight: 56)
    }

    private var number: String? { contact.phone.flatMap { PlanText.isBlank($0) ? nil : $0 } }
}

private struct PhoneButtons: View {
    let name: String
    let number: String
    let ability: PhoneAbility
    @Environment(\.openURL) private var openURL
    @State private var problem: String?

    var body: some View {
        HStack(spacing: 8) {
            let call = ability.canCall ? PhoneNumber.callURL(number) : nil
            let text = ability.canText ? PhoneNumber.textURL(number) : nil
            if let call {
                // The system asks before it calls.
                Button { open(call, orSay: "crisis.cantCall") } label: { Label("common.call", systemImage: "phone") }
                    .accessibilityLabel(localized("contact.call", name))
            }
            if let text {
                Button { open(text, orSay: "crisis.cantText") } label: { Label("common.text", systemImage: "message") }
                    .accessibilityLabel(localized("contact.text", name))
            }
            if call == nil { CopyButton(number: number) }
        }
        .buttonStyle(RoundButtonStyle())
        .alert(number, isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }, presenting: problem) { _ in
            Button("crisis.copyNumber") { UIPasteboard.general.string = number }
            Button("common.close", role: .cancel) {}
        } message: { Text(localized($0)) }
    }

    private func open(_ url: URL, orSay key: String) {
        openURL(url) { accepted in if !accepted { problem = key } }
    }
}

/// Copies a number, and says so with a check mark and to VoiceOver.
struct CopyButton: View {
    let number: String
    @State private var copied = 0

    var body: some View {
        Button {
            UIPasteboard.general.string = number
            copied += 1
            AccessibilityNotification.Announcement(String(localized: "crisis.numberCopied")).post()
        } label: {
            Label("crisis.copyNumber", systemImage: copied > 0 ? "checkmark" : "doc.on.doc")
        }
        .accessibilityLabel(localized("crisis.copyNumberLabel", number))
        .sensoryFeedback(.success, trigger: copied)
        .task(id: copied) {
            guard copied > 0 else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = 0 }
        }
    }
}

/// What this device can do with a phone number.
struct PhoneAbility: Equatable {
    var canCall: Bool
    /// Text a person. An iPad can, with iMessage.
    var canText: Bool
    /// Text a helpline's short number. That takes a phone: on an iPad the message would never arrive.
    var canTextHelplines: Bool

    init(canCall: Bool, canText: Bool, canTextHelplines: Bool? = nil) {
        (self.canCall, self.canText, self.canTextHelplines) = (canCall, canText, canTextHelplines ?? canText)
    }

    static let thisDevice: PhoneAbility = {
        #if DEBUG
        // The simulator has no phone. `-spPhone` shows the buttons anyway, for looking at the screens.
        if ProcessInfo.processInfo.arguments.contains("-spPhone") { return PhoneAbility(canCall: true, canText: true) }
        #endif
        let isPhone = UIDevice.current.userInterfaceIdiom == .phone
        #if !targetEnvironment(simulator)
        // Never tell someone with an iPhone that it can't call. If a link doesn't open, the button says so then and
        // offers to copy the number.
        if isPhone { return PhoneAbility(canCall: true, canText: true) }
        #endif
        let texts = UIApplication.shared.canOpenURL(URL(string: "sms:0")!)
        return PhoneAbility(canCall: isPhone && UIApplication.shared.canOpenURL(URL(string: "tel:0")!),
                            canText: texts, canTextHelplines: isPhone && texts)
    }()
}

extension EnvironmentValues {
    @Entry var phoneAbility = PhoneAbility(canCall: true, canText: true)
}
