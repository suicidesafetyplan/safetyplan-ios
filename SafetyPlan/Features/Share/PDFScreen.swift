import PDFKit
import SwiftUI
import UIKit

struct MadePDF: Hashable { var url: URL }

/// The finished PDF, to look at, print or share.
struct PDFScreen: View {
    let pdf: MadePDF

    var body: some View {
        PDFPages(url: pdf.url)
            .ignoresSafeArea(edges: .bottom)
            .background(Color.page.ignoresSafeArea())
            .navigationTitle("pdf.fileName")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if UIPrintInteractionController.isPrintingAvailable {
                        Button("share.print", systemImage: "printer") { SystemSheet.print(pdf.url) }
                    }
                    ShareLink(item: pdf.url)
                }
            }
    }
}

private struct PDFPages: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.backgroundColor = .clear
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}

/// System screens that have to be opened from UIKit.
enum SystemSheet {
    static func share(_ items: [Any]) {
        guard let top = UIViewController.top else { return }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        // iPad shows it as a popover, which needs a place.
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        top.present(sheet, animated: true)
    }

    static func print(_ url: URL) {
        let printer = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .grayscale
        info.jobName = localized("pdf.fileName")
        printer.printInfo = info
        printer.printingItem = url
        printer.present(animated: true)
    }
}
