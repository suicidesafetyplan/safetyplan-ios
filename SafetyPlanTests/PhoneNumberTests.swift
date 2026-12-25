import Foundation
import Testing
@testable import SafetyPlan

struct PhoneNumberTests {
    struct Case: Decodable, Sendable, CustomTestStringConvertible {
        var input: String
        var dial: String?
        var note: String
        var testDescription: String { "\(note): \(input)" }
    }

    nonisolated static let cases = try! Fixtures.decode([Case].self, "phone-numbers.json")

    @Test(arguments: cases) func dialsTheSharedList(_ test: Case) {
        #expect(PhoneNumber.dial(test.input) == test.dial)
        #expect(PhoneNumber.callURL(test.input)?.absoluteString == test.dial.map { "tel:" + $0 })
        #expect(PhoneNumber.textURL(test.input)?.absoluteString == test.dial.map { "sms:" + $0 })
    }

    @Test func noNumber() { #expect(PhoneNumber.dial(nil) == nil) }

    @Test func textLinksCarryTheKeyword() {
        #expect(PhoneNumber.textURL(dial: "741741", message: "HOME")?.absoluteString == "sms:741741?&body=HOME")
        #expect(PhoneNumber.textURL(dial: "1", message: "a b&c=ü")?.absoluteString == "sms:1?&body=a%20b%26c%3D%C3%BC")
        #expect(PhoneNumber.textURL(dial: "741741", message: "")?.absoluteString == "sms:741741")
    }

    @Test func whatsAppLinks() {
        #expect(PhoneNumber.whatsAppURL(dial: "+34900000000", message: nil)?.absoluteString == "https://wa.me/34900000000")
        #expect(PhoneNumber.whatsAppURL(dial: "+34900000000", message: "HOLA")?.absoluteString == "https://wa.me/34900000000?text=HOLA")
    }
}
