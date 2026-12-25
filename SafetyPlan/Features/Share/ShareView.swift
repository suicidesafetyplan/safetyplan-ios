import SwiftUI
import UniformTypeIdentifiers

/// Share the plan as text or a PDF, and move it to another phone.
struct ShareView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var flow: PlanImport
    @State private var choosesFile = false
    @State private var exported: PlanFileDocument?
    @State private var pdf: MadePDF?

    init(model: AppModel) {
        _flow = State(initialValue: PlanImport(store: model.plan, drafts: model.drafts))
    }

    var body: some View {
        let isEmpty = model.plan.plan.isEmpty
        let document = PlanDocument(plan: model.plan.plan, help: model.crisis.help)
        NavigationStack {
            CardPage(spacing: 8) {
                if isEmpty {
                    Text("share.empty").type(17).foregroundStyle(Color.ink).padding(.vertical, 20).padding(.horizontal, 4)
                } else {
                    PaperPreview(document: document).padding(.top, 10).padding(.bottom, 18)
                }
                Group {
                    ShareLink(item: document.sharedText, subject: Text("share.subject")) {
                        Label("share.asText", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(WideButtonStyle())
                    Button("share.makePdf", systemImage: "doc.text") { makePDF(document) }
                        .buttonStyle(WideButtonStyle(look: .tonal))
                }
                .disabled(isEmpty)

                Text("share.moveHeading").type(15, .semibold).foregroundStyle(Color.quiet)
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 18)
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Menu {
                        Section("share.fileWarning") {
                            Button("share.saveFile", systemImage: "folder", action: saveFile)
                            Button("share.sendFile", systemImage: "square.and.arrow.up", action: sendFile)
                        }
                    } label: { Text("share.export") }
                        .menuStyle(.button)
                        .disabled(isEmpty)
                    Button("import.button") { choosesFile = true }
                }
                .buttonStyle(WideButtonStyle(look: .tonal))
                Text("share.fileWarning").type(15).foregroundStyle(Color.quiet)
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    .padding(.top, 6)
                if !model.plan.replacedPlans.isEmpty {
                    Button("import.restoreButton") { flow.askToRestore() }
                        .buttonStyle(TextButtonStyle()).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity).padding(.top, 8)
                }
            }
            .keepsBar()
            .navigationTitle("share.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { DoneButton { dismiss() } } }
            .navigationDestination(item: $pdf) { PDFScreen(pdf: $0) }
        }
        .fileImporter(isPresented: $choosesFile, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { flow.open(url) }
        }
        .fileExporter(isPresented: Binding { exported != nil } set: { if !$0 { exported = nil } }, document: exported,
                      contentType: PlanFileDocument.type, defaultFilename: PlanTransfer.fileName) { result in
            switch result {
            case .success: flow.step = .message(title: localized("share.exported"))
            case .failure: flow.step = .message(title: localized("problem.exportFailed"))
            }
        }
        .importDialogs(flow)
        .onDisappear {
            PlanTransfer.cleanUp()
            PlanPDF.cleanUp()
        }
    }

    private func saveFile() {
        do {
            exported = PlanFileDocument(data: try PlanFile.encode(model.plan.plan))
        } catch {
            flow.step = .message(title: localized("problem.exportFailed"))
        }
    }

    private func sendFile() {
        do {
            SystemSheet.share([try PlanTransfer.export(model.plan.plan)])
        } catch {
            flow.step = .message(title: localized("problem.exportFailed"))
        }
    }

    private func makePDF(_ document: PlanDocument) {
        let isRightToLeft = Locale.appLanguage.language.characterDirection == .rightToLeft
        do {
            pdf = MadePDF(url: try PlanPDF(document, size: PlanPDF.paper(for: Locale.current.region?.identifier), isRightToLeft: isRightToLeft).write())
        } catch {
            flow.step = .message(title: localized("pdf.failed"))
        }
    }
}

/// "Done" in a bar.
struct DoneButton: View {
    let action: () -> Void

    var body: some View { Button("common.done", action: action).fontWeight(.semibold) }
}

/// The start of the plan on a small sheet of paper. Only a picture: the plan itself is one screen back.
private struct PaperPreview: View {
    let document: PlanDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("pdf.title").font(.system(size: 15, weight: .bold))
            ForEach(Array(document.parts.filter { !$0.entries.isEmpty }.prefix(4).enumerated()), id: \.offset) { _, part in
                Text(part.title).font(.system(size: 9, weight: .bold)).foregroundStyle(Color(red: 0x1C / 255, green: 0x40 / 255, blue: 0x6F / 255))
                    .padding(.top, 5)
                ForEach(Array(part.entries.prefix(4).enumerated()), id: \.offset) { _, entry in
                    Text(PlanDocument.line(entry, separator: " ")).font(.system(size: 9)).lineLimit(3)
                }
            }
        }
        .foregroundStyle(Color(white: 0.11))
        .padding(.horizontal, 16).padding(.vertical, 18)
        .frame(width: 212, alignment: .topLeading)
        .frame(maxHeight: 290, alignment: .top)
        .clipped()
        .background(.white, in: .rect(cornerRadius: 4))
        .shadow(color: .black.opacity(0.2), radius: 15, y: 10)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

/// The plan file for "Save file".
nonisolated struct PlanFileDocument: FileDocument {
    static let type = UTType(exportedAs: PlanTransfer.contentType)
    static let readableContentTypes = [type]
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
