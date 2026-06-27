import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var viewModel = StitchViewModel()
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isImportingFiles = false
    @State private var isExporting = false
    @State private var exportDocument = PNGDocument()

    private let supportedImageTypes: [UTType] = [.png, .jpeg, .tiff, .heic, .image]

    var body: some View {
        NavigationSplitView {
            WorkflowView(
                viewModel: viewModel,
                pickerItems: $pickerItems,
                isImportingFiles: $isImportingFiles,
                exportAction: export
            )
            .navigationTitle("ScrollS")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        } detail: {
            PreviewPane(viewModel: viewModel)
                .navigationTitle("Long Shot")
        }
        .background(AppColor.background)
        .fileImporter(
            isPresented: $isImportingFiles,
            allowedContentTypes: supportedImageTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                viewModel.loadFiles(urls)
            case .failure(let error):
                viewModel.message = error.localizedDescription
            }
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .png,
            defaultFilename: "ScrollS-Long-Screenshot"
        ) { result in
            switch result {
            case .success:
                viewModel.message = "Exported PNG"
            case .failure(let error):
                viewModel.message = error.localizedDescription
            }
        }
        .onChange(of: pickerItems) { _, newValue in
            Task {
                await viewModel.loadPickerItems(newValue)
                pickerItems = []
            }
        }
    }

    private func export() {
        guard let data = viewModel.resultData else { return }
        exportDocument = PNGDocument(data: data)
        isExporting = true
    }
}

private struct WorkflowView: View {
    @ObservedObject var viewModel: StitchViewModel
    @Binding var pickerItems: [PhotosPickerItem]
    @Binding var isImportingFiles: Bool
    let exportAction: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.l) {
                HeaderBlock()

                ImportActions(
                    pickerItems: $pickerItems,
                    isImportingFiles: $isImportingFiles,
                    clearAction: viewModel.clear
                )

                OptionsPanel(viewModel: viewModel)

                ScreenshotQueue(viewModel: viewModel)

                ActionBar(
                    canStitch: viewModel.canStitch,
                    canExport: viewModel.canExport,
                    isWorking: viewModel.isWorking,
                    stitchAction: viewModel.stitch,
                    exportAction: exportAction
                )

                if let message = viewModel.message {
                    Label(message, systemImage: "info.circle")
                        .font(AppFont.bodySmall)
                        .foregroundStyle(AppColor.textSecondary)
                        .padding(.bottom, AppSpacing.m)
                }
            }
            .padding(AppSpacing.m)
            .frame(maxWidth: 460, alignment: .leading)
        }
        .background(AppColor.background)
    }
}

private struct HeaderBlock: View {
    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.s) {
            Text("ScrollS")
                .font(AppFont.display)
                .foregroundStyle(AppColor.textPrimary)

            Text("Import overlapping screenshots, align the order, then render one clean vertical PNG for iPhone, iPad, or Mac.")
                .font(AppFont.body)
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, AppSpacing.s)
    }
}

private struct ImportActions: View {
    @Binding var pickerItems: [PhotosPickerItem]
    @Binding var isImportingFiles: Bool
    let clearAction: () -> Void

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: AppSpacing.m) {
                Text("Import")
                    .font(AppFont.heading)
                    .foregroundStyle(AppColor.textPrimary)

                HStack(spacing: AppSpacing.s) {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 24, matching: .images) {
                        Label("Photos", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    Button {
                        isImportingFiles = true
                    } label: {
                        Label("Files", systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }

                Button(role: .destructive, action: clearAction) {
                    Label("Clear Queue", systemImage: "trash")
                }
                .buttonStyle(.plain)
                .font(AppFont.bodySmall)
                .foregroundStyle(AppColor.textSecondary)
            }
        }
    }
}

private struct OptionsPanel: View {
    @ObservedObject var viewModel: StitchViewModel

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: AppSpacing.m) {
                Text("Output")
                    .font(AppFont.heading)
                    .foregroundStyle(AppColor.textPrimary)

                VStack(alignment: .leading, spacing: AppSpacing.s) {
                    HStack {
                        Label("Width", systemImage: "arrow.left.and.right")
                        Spacer()
                        Text("\(viewModel.outputWidth) px")
                            .font(AppFont.captionMedium)
                            .foregroundStyle(AppColor.textSecondary)
                    }
                    .font(AppFont.bodySmall)

                    Slider(
                        value: Binding(
                            get: { Double(viewModel.outputWidth) },
                            set: { viewModel.outputWidth = Int($0.rounded()) }
                        ),
                        in: 720...2160,
                        step: 120
                    )
                }

                Toggle(isOn: $viewModel.autoDetectOverlap) {
                    Label("Smart overlap", systemImage: "rectangle.on.rectangle")
                }
                .font(AppFont.bodySmall)

                if !viewModel.autoDetectOverlap {
                    VStack(alignment: .leading, spacing: AppSpacing.s) {
                        HStack {
                            Label("Manual trim", systemImage: "scissors")
                            Spacer()
                            Text("\(viewModel.manualOverlap) px")
                                .font(AppFont.captionMedium)
                                .foregroundStyle(AppColor.textSecondary)
                        }
                        .font(AppFont.bodySmall)

                        Slider(
                            value: Binding(
                                get: { Double(viewModel.manualOverlap) },
                                set: { viewModel.manualOverlap = Int($0.rounded()) }
                            ),
                            in: 0...480,
                            step: 12
                        )
                    }
                }
            }
        }
    }
}

private struct ScreenshotQueue: View {
    @ObservedObject var viewModel: StitchViewModel

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: AppSpacing.m) {
                HStack {
                    Text("Queue")
                        .font(AppFont.heading)
                        .foregroundStyle(AppColor.textPrimary)

                    Spacer()

                    Text("\(viewModel.items.count)")
                        .font(AppFont.captionMedium)
                        .foregroundStyle(AppColor.textSecondary)
                        .padding(.horizontal, AppSpacing.s)
                        .padding(.vertical, AppSpacing.xs)
                        .background(AppColor.elevatedSurface)
                        .clipShape(Capsule())
                }

                if viewModel.items.isEmpty {
                    ContentUnavailableView {
                        Label("No Screenshots", systemImage: "rectangle.stack.badge.plus")
                    } description: {
                        Text("Choose images from Photos or Files to begin.")
                    }
                    .frame(minHeight: 140)
                } else {
                    List {
                        ForEach(Array(viewModel.items.enumerated()), id: \.element.id) { index, item in
                            QueueRow(index: index, item: item)
                                .listRowInsets(EdgeInsets(top: AppSpacing.s, leading: 0, bottom: AppSpacing.s, trailing: 0))
                                .listRowSeparator(.hidden)
                        }
                        .onMove(perform: viewModel.move)
                        .onDelete(perform: viewModel.remove)
                    }
                    .listStyle(.plain)
                    .frame(minHeight: min(CGFloat(viewModel.items.count) * 74 + 16, 330))

                    #if os(iOS)
                    EditButton()
                        .font(AppFont.bodySmall)
                    #endif
                }
            }
        }
    }
}

private struct QueueRow: View {
    let index: Int
    let item: ScreenshotItem

    var body: some View {
        HStack(spacing: AppSpacing.s) {
            NativeImageView(image: item.image)
                .aspectRatio(contentMode: .fill)
                .frame(width: 44, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.s, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.s, style: .continuous)
                        .stroke(AppColor.divider, lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(item.name)
                    .font(AppFont.bodySmall)
                    .lineLimit(1)
                    .foregroundStyle(AppColor.textPrimary)

                Text("#\(index + 1) - \(Int(item.pixelSize.width)) x \(Int(item.pixelSize.height))")
                    .font(AppFont.caption)
                    .foregroundStyle(AppColor.textSecondary)
            }

            Spacer()

            Image(systemName: "line.3.horizontal")
                .foregroundStyle(AppColor.textTertiary)
        }
    }
}

private struct ActionBar: View {
    let canStitch: Bool
    let canExport: Bool
    let isWorking: Bool
    let stitchAction: () -> Void
    let exportAction: () -> Void

    var body: some View {
        Surface {
            VStack(spacing: AppSpacing.s) {
                Button(action: stitchAction) {
                    Label(isWorking ? "Rendering" : "Generate Long Shot", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canStitch)

                Button(action: exportAction) {
                    Label("Export PNG", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(!canExport)
            }
        }
    }
}

private struct PreviewPane: View {
    @ObservedObject var viewModel: StitchViewModel

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            if let image = viewModel.resultImage {
                ScrollView([.vertical, .horizontal]) {
                    VStack(alignment: .leading, spacing: AppSpacing.m) {
                        PreviewHeader(viewModel: viewModel)

                        NativeImageView(image: image)
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: 760)
                            .background(AppColor.surface)
                            .clipShape(RoundedRectangle(cornerRadius: AppRadius.m, style: .continuous))
                            .shadow(color: .black.opacity(0.08), radius: 18, y: 8)
                    }
                    .padding(AppSpacing.l)
                    .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: AppSpacing.m) {
                    Image(systemName: "scroll")
                        .font(.system(size: 44, weight: .regular))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(AppColor.accent)

                    Text("Preview appears after rendering")
                        .font(AppFont.displaySmall)
                        .foregroundStyle(AppColor.textPrimary)

                    Text("Arrange screenshots from top to bottom, then generate a long PNG.")
                        .font(AppFont.body)
                        .foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 340)
                }
                .padding(AppSpacing.l)
            }
        }
    }
}

private struct PreviewHeader: View {
    @ObservedObject var viewModel: StitchViewModel

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("Rendered Output")
                    .font(AppFont.displaySmall)
                    .foregroundStyle(AppColor.textPrimary)

                if let resultSize = viewModel.resultSize {
                    Text("\(Int(resultSize.width)) x \(Int(resultSize.height)) px")
                        .font(AppFont.bodySmall)
                        .foregroundStyle(AppColor.textSecondary)
                }
            }

            Spacer()

            if !viewModel.detectedOverlaps.isEmpty {
                Text("Overlap: \(viewModel.detectedOverlaps.map(String.init).joined(separator: ", "))")
                    .font(AppFont.caption)
                    .foregroundStyle(AppColor.textTertiary)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
            }
        }
        .frame(maxWidth: 760)
    }
}

private struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.bodySmall.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, AppSpacing.m)
            .frame(minHeight: 44)
            .background(configuration.isPressed ? AppColor.accentPressed : AppColor.accent)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.s, style: .continuous))
    }
}

private struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.bodySmall.weight(.semibold))
            .foregroundStyle(configuration.isPressed ? AppColor.accentPressed : AppColor.textPrimary)
            .padding(.horizontal, AppSpacing.m)
            .frame(minHeight: 44)
            .background(configuration.isPressed ? AppColor.accentSoft : AppColor.elevatedSurface)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.s, style: .continuous))
    }
}

#Preview {
    ContentView()
}
