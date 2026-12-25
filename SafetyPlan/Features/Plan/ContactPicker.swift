import Contacts
import ContactsUI
import SwiftUI
import UIKit

/// Someone chosen in the phone's contacts.
struct ContactPick: Equatable {
    struct Number: Hashable {
        /// "mobile", in the phone's language.
        var label: String
        var number: String
    }

    var name: String
    var numbers: [Number]

    /// The name as Contacts shows it, or the company, or the nickname. A number that is there twice counts once.
    init(_ contact: CNContact) {
        let full = CNContactFormatter.string(from: contact, style: .fullName) ?? ""
        name = [full, contact.organizationName, contact.nickname].map(PlanText.trimmed).first { !$0.isEmpty } ?? ""
        numbers = []
        for value in contact.phoneNumbers {
            let number = PlanText.trimmed(value.value.stringValue)
            guard !number.isEmpty, !numbers.contains(where: { PhoneNumber.isSame($0.number, number) }) else { continue }
            let label = value.label.map { CNLabeledValue<NSString>.localizedString(forLabel: $0) } ?? ""
            numbers.append(Number(label: label, number: number))
        }
    }
}

extension View {
    /// Opens the system contact picker when `isPresented` turns true, and hands over a name and a number.
    /// Asks which one when someone has several numbers, and says so when there is none.
    func contactPicker(isPresented: Binding<Bool>, add: @escaping (String, String?) -> Void) -> some View {
        modifier(ContactPicking(isPresented: isPresented, add: add))
    }
}

private struct ContactPicking: ViewModifier {
    @Binding var isPresented: Bool
    let add: (String, String?) -> Void
    @State private var choosing: ContactPick?
    @State private var hadNoNumber = false

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { _, opens in
                guard opens else { return }
                isPresented = false
                ContactPicker.present(onPick: picked)
            }
            .alert(localized("contact.chooseNumber", choosing?.name ?? ""), isPresented: Binding { choosing != nil } set: { if !$0 { choosing = nil } },
                   presenting: choosing) { pick in
                ForEach(pick.numbers, id: \.self) { number in
                    Button([number.label, number.number.isolated].filter { !$0.isEmpty }.joined(separator: " ")) { add(pick.name, number.number) }
                }
                Button("common.cancel", role: .cancel) {}
            }
            .alert("contact.noNumber", isPresented: $hadNoNumber) { Button("common.ok", role: .cancel) {} }
    }

    private func picked(_ pick: ContactPick) {
        if pick.numbers.count > 1 {
            choosing = pick
        } else if !pick.name.isEmpty || !pick.numbers.isEmpty {
            add(pick.name, pick.numbers.first?.number)
            hadNoNumber = pick.numbers.isEmpty
        }
    }
}

/// The system contact picker. It runs outside the app and needs no permission: the app gets only the one contact
/// that was tapped.
private final class ContactPicker: NSObject, CNContactPickerDelegate {
    /// The picker holds its delegate weakly, so the open one is kept here.
    private static var current: ContactPicker?
    private let onPick: (ContactPick) -> Void

    private init(onPick: @escaping (ContactPick) -> Void) { self.onPick = onPick }

    static func present(onPick: @escaping (ContactPick) -> Void) {
        guard let top = UIViewController.top else { return }
        let session = ContactPicker(onPick: onPick)
        let picker = CNContactPickerViewController()
        picker.delegate = session
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        // A tap chooses the person at once. Without this, a card opens where a tap on a number could call it.
        picker.predicateForSelectionOfContact = NSPredicate(value: true)
        current = session
        top.present(picker, animated: true)
    }

    func contactPickerDidCancel(_ picker: CNContactPickerViewController) { Self.current = nil }

    func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        Self.current = nil
        let pick = ContactPick(contact)
        Task {
            // A question can't appear while the picker is still closing.
            for _ in 0..<40 where picker.presentingViewController != nil { try? await Task.sleep(for: .milliseconds(50)) }
            onPick(pick)
        }
    }
}

extension UIViewController {
    /// The front one, for the system screens that SwiftUI can't present.
    static var top: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
