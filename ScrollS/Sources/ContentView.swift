import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var viewModel = StitchViewModel()
    @StateObject private var library = SavedLibrary()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isImportingFiles = false
    @State private var isExporting = false
    @State private var exportDocument = PNGDocument()
    @State private var selectedPhoneTab = PhoneTab.create
    @State private var isShowingResult = false
    @State private var isShowingLibrary = false

    private let supportedImageTypes: [UTType] = [.png, .jpeg, .tiff, .heic, .image]

    var body: some View {
        rootLayout
            .background(AppColor.background)
            .fileImporter(
                isPresented: $isImportingFiles,
                allowedContentTypes: supportedImageTypes,
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    Task { await viewModel.loadFiles(urls) }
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
                guard !newValue.isEmpty else { return }
                Task {
                    await viewModel.loadPickerItems(newValue)
                    pickerItems = []
                }
            }
            .onChange(of: viewModel.resultRevision) { oldValue, newValue in
                #if os(iOS)
                if newValue > oldValue, horizontalSizeClass == .compact {
                    isShowingResult = true
                }
                #endif
            }
            #if os(iOS)
            .sensoryFeedback(.success, trigger: viewModel.resultRevision)
            .sensoryFeedback(.success, trigger: viewModel.savedItemID)
            #endif
    }

    @ViewBuilder
    private var rootLayout: some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            phoneLayout
        } else {
            wideLayout
        }
        #else
        wideLayout
        #endif
    }

    #if os(iOS)
    private var phoneLayout: some View {
        TabView(selection: $selectedPhoneTab) {
            NavigationStack {
                WorkflowView(
                    viewModel: viewModel,
                    pickerItems: $pickerItems,
                    isImportingFiles: $isImportingFiles,
                    isCompact: true,
                    generateAction: viewModel.stitch,
                    previewAction: { isShowingResult = true }
                )
                .navigationTitle("New Long Shot")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(isPresented: $isShowingResult) {
                    PreviewPane(
                        viewModel: viewModel,
                        library: library,
                        exportAction: export,
                        saveAction: { saveToLibrary(favorite: false) },
                        favoriteAction: favoriteCurrentResult,
                        saveToPhotosAction: saveToPhotos
                    )
                    .navigationTitle("Result")
                    .navigationBarTitleDisplayMode(.inline)
                }
            }
            .tabItem {
                Label("Create", systemImage: "rectangle.stack.badge.plus")
            }
            .tag(PhoneTab.create)

            NavigationStack {
                LibraryView(library: library)
                    .navigationTitle("Library")
            }
            .tabItem {
                Label("Library", systemImage: "square.grid.2x2")
            }
            .badge(library.items.filter(\.isFavorite).count)
            .tag(PhoneTab.library)
        }
    }
    #endif

    private var wideLayout: some View {
        NavigationSplitView {
            WorkflowView(
                viewModel: viewModel,
                pickerItems: $pickerItems,
                isImportingFiles: $isImportingFiles,
                isCompact: false,
                generateAction: viewModel.stitch,
                previewAction: {}
            )
            .navigationTitle("ScrollS")
            .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 460)
            .toolbar {
                ToolbarItem {
                    Button {
                        isShowingLibrary = true
                    } label: {
                        Label("Library", systemImage: "square.grid.2x2")
                    }
                    .help("Open Library")
                }
            }
        } detail: {
            PreviewPane(
                viewModel: viewModel,
                library: library,
                exportAction: export,
                saveAction: { saveToLibrary(favorite: false) },
                favoriteAction: favoriteCurrentResult,
                saveToPhotosAction: saveToPhotos
            )
            .navigationTitle("Long Shot")
        }
        .sheet(isPresented: $isShowingLibrary) {
            NavigationStack {
                LibraryView(library: library)
                    .navigationTitle("Library")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { isShowingLibrary = false }
                        }
                    }
            }
            .frame(minWidth: 420, minHeight: 520)
            #if os(iOS)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            #endif
        }
    }

    private func export() {
        guard let data = viewModel.resultData else { return }
        exportDocument = PNGDocument(data: data)
        isExporting = true
    }

    private func saveToLibrary(favorite: Bool) {
        guard
            let pngData = viewModel.resultData,
            let thumbnailData = viewModel.resultPreviewData,
            let size = viewModel.resultSize
        else {
            return
        }

        Task {
            do {
                let saved = try await library.save(
                    pngData: pngData,
                    thumbnailData: thumbnailData,
                    width: Int(size.width),
                    height: Int(size.height),
                    sourceCount: viewModel.sourceCount,
                    favorite: favorite
                )
                viewModel.markSaved(id: saved.id)
            } catch {
                viewModel.message = error.localizedDescription
            }
        }
    }

    private func favoriteCurrentResult() {
        if let saved = library.item(id: viewModel.savedItemID) {
            Task {
                if let isFavorite = await library.toggleFavorite(id: saved.id) {
                    viewModel.message = isFavorite ? "Added to Favorites" : "Removed from Favorites"
                } else {
                    viewModel.message = library.message
                }
            }
        } else {
            saveToLibrary(favorite: true)
        }
    }

    private func saveToPhotos() {
        #if os(iOS)
        guard let data = viewModel.resultData else { return }
        Task {
            do {
                try await PhotoLibrarySaver.save(pngData: data)
                viewModel.message = "Saved to Photos"
            } catch {
                viewModel.message = error.localizedDescription
            }
        }
        #else
        export()
        #endif
    }
}

private enum PhoneTab: Hashable {
    case create
    case library
}

private struct WorkflowView: View {
    @ObservedObject var viewModel: StitchViewModel
    @Binding var pickerItems: [PhotosPickerItem]
    @Binding var isImportingFiles: Bool
    let isCompact: Bool
    let generateAction: () -> Void
    let previewAction: () -> Void

    var body: some View {
        Group {
            if isCompact {
                content
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        CompactActionBar(
                            canStitch: viewModel.canStitch,
                            hasResult: viewModel.canExport,
                            isWorking: viewModel.isWorking,
                            generateAction: generateAction,
                            previewAction: previewAction
                        )
                    }
            } else {
                content
            }
        }
        .background(AppColor.background)
    }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppSpacing.l) {
                WorkflowSummary(itemCount: viewModel.items.count, isCompact: isCompact)

                ImportActions(
                    pickerItems: $pickerItems,
                    isImportingFiles: $isImportingFiles,
                    hasItems: !viewModel.items.isEmpty,
                    isWorking: viewModel.isWorking,
                    clearAction: viewModel.clear
                )

                if viewModel.isWorking {
                    OperationStatus(
                        label: viewModel.operationLabel,
                        progress: viewModel.operationProgress,
                        canCancel: viewModel.isRendering,
                        cancelAction: viewModel.cancelRendering
                    )
                }

                OptionsPanel(viewModel: viewModel)
                ScreenshotQueue(viewModel: viewModel)

                if viewModel.canExport, let preview = viewModel.resultPreviewImage {
                    ResultSummary(
                        image: preview,
                        size: viewModel.resultSize,
                        action: previewAction
                    )
                }

                if !isCompact {
                    WideActionBar(
                        canStitch: viewModel.canStitch,
                        hasResult: viewModel.canExport,
                        isWorking: viewModel.isWorking,
                        generateAction: generateAction
                    )
                }

                if let message = viewModel.message {
                    StatusBanner(message: message)
                }
            }
            .padding(AppSpacing.m)
            .frame(maxWidth: isCompact ? .infinity : 460, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

private struct WorkflowSummary: View {
    let itemCount: Int
    let isCompact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.s) {
            if !isCompact {
                Text("ScrollS")
                    .font(AppFont.display)
                    .foregroundStyle(AppColor.textPrimary)
            }

            HStack(spacing: AppSpacing.s) {
                Image(systemName: itemCount == 0 ? "rectangle.stack" : "rectangle.stack.fill")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(AppColor.accent)

                Text(itemCount == 0 ? "Import screenshots from top to bottom." : "\(itemCount) screenshots ready to arrange.")
                    .font(AppFont.body)
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, isCompact ? 0 : AppSpacing.s)
    }
}

private struct ImportActions: View {
    @Binding var pickerItems: [PhotosPickerItem]
    @Binding var isImportingFiles: Bool
    let hasItems: Bool
    let isWorking: Bool
    let clearAction: () -> Void

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: AppSpacing.m) {
                SectionHeading(title: "Import", systemImage: "square.and.arrow.down")

                HStack(spacing: AppSpacing.s) {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 24, matching: .images) {
                        Label("Photos", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isWorking)

                    Button {
                        isImportingFiles = true
                    } label: {
                        Label("Files", systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(isWorking)
                }

                if hasItems {
                    Button(role: .destructive, action: clearAction) {
                        Label("Clear Queue", systemImage: "trash")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .font(AppFont.bodySmall)
                    .foregroundStyle(AppColor.textSecondary)
                }
            }
        }
    }
}

private struct OperationStatus: View {
    let label: String?
    let progress: Double?
    let canCancel: Bool
    let cancelAction: () -> Void

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: AppSpacing.s) {
                HStack {
                    Text(label ?? "Working")
                        .font(AppFont.bodySmall.weight(.medium))
                        .foregroundStyle(AppColor.textPrimary)

                    Spacer()

                    if canCancel {
                        Button("Cancel", action: cancelAction)
                            .font(AppFont.bodySmall)
                    }
                }

                if let progress {
                    ProgressView(value: progress)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        }
    }
}

private struct OptionsPanel: View {
    @ObservedObject var viewModel: StitchViewModel

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: AppSpacing.m) {
                SectionHeading(title: "Output", systemImage: "slider.horizontal.3")

                VStack(alignment: .leading, spacing: AppSpacing.s) {
                    HStack {
                        Label("Width", systemImage: "arrow.left.and.right")
                        Spacer()
                        Text("\(viewModel.outputWidth) px")
                            .font(AppFont.captionMedium)
                            .foregroundStyle(AppColor.textSecondary)
                            .monospacedDigit()
                    }
                    .font(AppFont.bodySmall)

                    Slider(
                        value: Binding(
                            get: { Double(viewModel.outputWidth) },
                            set: { viewModel.outputWidth = Int($0.rounded()) }
                        ),
                        in: 720...2160,
                        step: 90
                    )
                    .accessibilityLabel("Output width")
                    .accessibilityValue("\(viewModel.outputWidth) pixels")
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
                                .monospacedDigit()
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
                        .accessibilityLabel("Manual overlap trim")
                        .accessibilityValue("\(viewModel.manualOverlap) pixels")
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: viewModel.autoDetectOverlap)
        }
    }
}

private struct ScreenshotQueue: View {
    @ObservedObject var viewModel: StitchViewModel

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: AppSpacing.m) {
                HStack {
                    SectionHeading(title: "Queue", systemImage: "list.number")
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
                    .frame(minHeight: 136)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(viewModel.items) { item in
                            let index = viewModel.position(of: item.id) ?? 0
                            QueueRow(
                                index: index,
                                count: viewModel.items.count,
                                item: item,
                                moveUp: { viewModel.moveUp(id: item.id) },
                                moveDown: { viewModel.moveDown(id: item.id) },
                                remove: { viewModel.remove(id: item.id) }
                            )

                            if item.id != viewModel.items.last?.id {
                                Divider()
                                    .padding(.leading, 60)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct QueueRow: View {
    let index: Int
    let count: Int
    let item: ScreenshotItem
    let moveUp: () -> Void
    let moveDown: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: AppSpacing.s) {
            NativeImageView(image: item.thumbnail)
                .aspectRatio(contentMode: .fill)
                .frame(width: 44, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.s, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: AppRadius.s, style: .continuous)
                        .stroke(AppColor.divider, lineWidth: 1)
                }

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(item.name)
                    .font(AppFont.bodySmall)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(AppColor.textPrimary)

                Text("#\(index + 1) - \(Int(item.pixelSize.width)) x \(Int(item.pixelSize.height))")
                    .font(AppFont.caption)
                    .foregroundStyle(AppColor.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            Menu {
                Button(action: moveUp) {
                    Label("Move Up", systemImage: "arrow.up")
                }
                .disabled(index == 0)

                Button(action: moveDown) {
                    Label("Move Down", systemImage: "arrow.down")
                }
                .disabled(index == count - 1)

                Divider()

                Button(role: .destructive, action: remove) {
                    Label("Remove", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help("Screenshot actions")
        }
        .padding(.vertical, AppSpacing.s)
        .accessibilityElement(children: .combine)
    }
}

private struct ResultSummary: View {
    let image: NativeImage
    let size: CGSize?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.m) {
                NativeImageView(image: image)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 64, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.s, style: .continuous))

                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Label("Result Ready", systemImage: "checkmark.circle.fill")
                        .font(AppFont.subheading)
                        .foregroundStyle(AppColor.success)

                    if let size {
                        Text("\(Int(size.width)) x \(Int(size.height)) px")
                            .font(AppFont.bodySmall)
                            .foregroundStyle(AppColor.textSecondary)
                            .monospacedDigit()
                    }

                    Text("Tap to preview, save, or share")
                        .font(AppFont.caption)
                        .foregroundStyle(AppColor.textTertiary)
                }

                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(AppColor.textTertiary)
            }
            .padding(AppSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColor.accentSoft)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.m, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct CompactActionBar: View {
    let canStitch: Bool
    let hasResult: Bool
    let isWorking: Bool
    let generateAction: () -> Void
    let previewAction: () -> Void

    var body: some View {
        HStack(spacing: AppSpacing.s) {
            Button(action: generateAction) {
                ViewThatFits(in: .horizontal) {
                    Label(hasResult ? "Generate Again" : "Generate", systemImage: "wand.and.stars")
                    Label("Generate", systemImage: "wand.and.stars")
                }
                .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!canStitch)

            if hasResult {
                Button(action: previewAction) {
                    Image(systemName: "photo")
                }
                .buttonStyle(IconButtonStyle())
                .accessibilityLabel("View result")
                .help("View Result")
            }
        }
        .padding(.horizontal, AppSpacing.m)
        .padding(.vertical, AppSpacing.s)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
        .opacity(isWorking ? 0.8 : 1)
    }
}

private struct WideActionBar: View {
    let canStitch: Bool
    let hasResult: Bool
    let isWorking: Bool
    let generateAction: () -> Void

    var body: some View {
        Surface {
            Button(action: generateAction) {
                Label(
                    isWorking ? "Rendering" : (hasResult ? "Generate Again" : "Generate Long Shot"),
                    systemImage: "wand.and.stars"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!canStitch)
        }
    }
}

private struct PreviewPane: View {
    @ObservedObject var viewModel: StitchViewModel
    @ObservedObject var library: SavedLibrary
    let exportAction: () -> Void
    let saveAction: () -> Void
    let favoriteAction: () -> Void
    let saveToPhotosAction: () -> Void
    @State private var zoomScale: CGFloat = 1
    @State private var gestureStartScale: CGFloat = 1

    private var savedItem: SavedStitch? {
        library.item(id: viewModel.savedItemID)
    }

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            if let image = viewModel.resultPreviewImage {
                ScrollView([.vertical, .horizontal]) {
                    VStack(alignment: .leading, spacing: AppSpacing.m) {
                        PreviewHeader(
                            size: viewModel.resultSize,
                            overlaps: viewModel.detectedOverlaps
                        )

                        PreviewControls(
                            zoomScale: zoomScale,
                            zoomOut: { setZoom(zoomScale - 0.25) },
                            reset: { setZoom(1) },
                            zoomIn: { setZoom(zoomScale + 0.25) }
                        )

                        NativeImageView(image: image)
                            .aspectRatio(contentMode: .fit)
                            .containerRelativeFrame(.horizontal) { length, _ in
                                max(280, min(length - (AppSpacing.m * 2), 760) * zoomScale)
                            }
                            .background(AppColor.surface)
                            .clipShape(RoundedRectangle(cornerRadius: AppRadius.m, style: .continuous))
                            .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
                            .gesture(
                                MagnifyGesture()
                                    .onChanged { value in
                                        setZoom(gestureStartScale * value.magnification, animated: false)
                                    }
                                    .onEnded { _ in
                                        gestureStartScale = zoomScale
                                    }
                            )
                            .onTapGesture(count: 2) {
                                setZoom(zoomScale > 1 ? 1 : 2)
                                gestureStartScale = zoomScale
                            }

                        PreviewActions(
                            isSaved: savedItem != nil,
                            isFavorite: savedItem?.isFavorite == true,
                            isSaving: library.isSaving,
                            exportAction: exportAction,
                            saveAction: saveAction,
                            favoriteAction: favoriteAction,
                            saveToPhotosAction: saveToPhotosAction
                        )

                        if let message = viewModel.message {
                            StatusBanner(message: message)
                        }
                    }
                    .padding(AppSpacing.m)
                    .frame(maxWidth: .infinity)
                }
            } else {
                ContentUnavailableView {
                    Label("No Result Yet", systemImage: "scroll")
                } description: {
                    Text("Arrange screenshots from top to bottom, then generate a long PNG.")
                }
                .padding(AppSpacing.l)
            }
        }
    }

    private func setZoom(_ value: CGFloat, animated: Bool = true) {
        let clamped = min(max(value, 0.75), 3)
        if animated {
            withAnimation(.snappy(duration: 0.2)) {
                zoomScale = clamped
            }
        } else {
            zoomScale = clamped
        }
    }
}

private struct PreviewHeader: View {
    let size: CGSize?
    let overlaps: [Int]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                title
                Spacer()
                overlapText
            }

            VStack(alignment: .leading, spacing: AppSpacing.s) {
                title
                overlapText
            }
        }
        .frame(maxWidth: 760, alignment: .leading)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text("Rendered Output")
                .font(AppFont.displaySmall)
                .foregroundStyle(AppColor.textPrimary)

            if let size {
                Text("\(Int(size.width)) x \(Int(size.height)) px")
                    .font(AppFont.bodySmall)
                    .foregroundStyle(AppColor.textSecondary)
                    .monospacedDigit()
            }
        }
    }

    @ViewBuilder
    private var overlapText: some View {
        if !overlaps.isEmpty {
            Text("Overlap - \(overlaps.map(String.init).joined(separator: ", ")) px")
                .font(AppFont.caption)
                .foregroundStyle(AppColor.textTertiary)
                .lineLimit(2)
        }
    }
}

private struct PreviewControls: View {
    let zoomScale: CGFloat
    let zoomOut: () -> Void
    let reset: () -> Void
    let zoomIn: () -> Void

    var body: some View {
        HStack(spacing: AppSpacing.xs) {
            IconButton(systemImage: "minus.magnifyingglass", label: "Zoom out", action: zoomOut)
            Button(action: reset) {
                Text("\(Int((zoomScale * 100).rounded()))%")
                    .font(AppFont.captionMedium)
                    .monospacedDigit()
                    .frame(minWidth: 52, minHeight: 44)
            }
            .buttonStyle(.plain)
            IconButton(systemImage: "plus.magnifyingglass", label: "Zoom in", action: zoomIn)
            Spacer()
        }
        .frame(maxWidth: 760)
    }
}

private struct PreviewActions: View {
    let isSaved: Bool
    let isFavorite: Bool
    let isSaving: Bool
    let exportAction: () -> Void
    let saveAction: () -> Void
    let favoriteAction: () -> Void
    let saveToPhotosAction: () -> Void

    var body: some View {
        VStack(spacing: AppSpacing.s) {
        #if os(iOS)
            Button(action: saveToPhotosAction) {
                ViewThatFits(in: .horizontal) {
                    Label("Save to Photos", systemImage: "photo.badge.arrow.down")
                    Label("Save", systemImage: "photo.badge.arrow.down")
                }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
        #endif

            HStack(spacing: AppSpacing.s) {
                Button(action: saveAction) {
                    ViewThatFits(in: .horizontal) {
                        Label(isSaved ? "In Library" : "Add to Library", systemImage: isSaved ? "checkmark" : "tray.and.arrow.down")
                        Image(systemName: isSaved ? "checkmark" : "tray.and.arrow.down")
                            .accessibilityHidden(true)
                    }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(isSaved || isSaving)
                .accessibilityLabel(isSaved ? "In Library" : "Add to Library")

                Button(action: favoriteAction) {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                }
                .buttonStyle(IconButtonStyle())
                .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
                .help(isFavorite ? "Remove from Favorites" : "Add to Favorites")

                Button(action: exportAction) {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(IconButtonStyle())
                .accessibilityLabel("Export PNG")
                .help("Export PNG")
            }
        }
        .frame(maxWidth: 760)
    }
}

private struct LibraryView: View {
    @ObservedObject var library: SavedLibrary
    @State private var filter = LibraryFilter.all

    private var visibleItems: [SavedStitch] {
        switch filter {
        case .all:
            return library.items
        case .favorites:
            return library.items.filter(\.isFavorite)
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppSpacing.l) {
                Picker("Filter", selection: $filter) {
                    ForEach(LibraryFilter.allCases) { filter in
                        Label(filter.title, systemImage: filter.systemImage)
                            .tag(filter)
                    }
                }
                .pickerStyle(.segmented)

                if library.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else if visibleItems.isEmpty {
                    ContentUnavailableView {
                        Label(
                            filter == .favorites ? "No Favorites" : "Library Is Empty",
                            systemImage: filter == .favorites ? "star" : "square.grid.2x2"
                        )
                    } description: {
                        Text(filter == .favorites ? "Favorite a saved long screenshot to keep it here." : "Generated screenshots saved in ScrollS appear here.")
                    }
                    .frame(maxWidth: .infinity, minHeight: 260)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 152, maximum: 220), spacing: AppSpacing.m)],
                        spacing: AppSpacing.m
                    ) {
                        ForEach(visibleItems) { item in
                            NavigationLink {
                                SavedStitchDetail(itemID: item.id, library: library)
                            } label: {
                                SavedStitchCard(item: item, library: library)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    Task { _ = await library.toggleFavorite(id: item.id) }
                                } label: {
                                    Label(
                                        item.isFavorite ? "Remove Favorite" : "Favorite",
                                        systemImage: item.isFavorite ? "star.slash" : "star"
                                    )
                                }

                                Button(role: .destructive) {
                                    Task { await library.delete(id: item.id) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }

                if let message = library.message {
                    StatusBanner(message: message)
                }
            }
            .padding(AppSpacing.m)
        }
        .background(AppColor.background)
    }
}

private enum LibraryFilter: String, CaseIterable, Identifiable {
    case all
    case favorites

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .favorites: return "Favorites"
        }
    }

    var systemImage: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .favorites: return "star"
        }
    }
}

private struct SavedStitchCard: View {
    let item: SavedStitch
    @ObservedObject var library: SavedLibrary
    @State private var image: NativeImage?

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.s) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let image {
                        NativeImageView(image: image)
                            .aspectRatio(contentMode: .fill)
                    } else {
                        Rectangle()
                            .fill(AppColor.elevatedSurface)
                            .overlay { ProgressView().controlSize(.small) }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 176)
                .clipped()

                if item.isFavorite {
                    Image(systemName: "star.fill")
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(AppSpacing.s)
                        .background(AppColor.accent)
                        .clipShape(Circle())
                        .padding(AppSpacing.s)
                }
            }

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(item.createdAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                    .font(AppFont.bodySmall.weight(.medium))
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(1)

                Text("\(item.width) x \(item.height) - \(item.sourceCount) shots")
                    .font(AppFont.caption)
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .monospacedDigit()
            }
            .padding(.horizontal, AppSpacing.s)
            .padding(.bottom, AppSpacing.s)
        }
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.m, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.m, style: .continuous)
                .stroke(AppColor.divider, lineWidth: 1)
        }
        .task(id: item.id) {
            guard let data = await library.thumbnailData(for: item) else { return }
            image = PlatformImageBridge.image(from: data)
        }
    }
}

private struct SavedStitchDetail: View {
    let itemID: UUID
    @ObservedObject var library: SavedLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var image: NativeImage?
    @State private var imageURL: URL?

    private var item: SavedStitch? {
        library.item(id: itemID)
    }

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            if let item {
                ScrollView([.vertical, .horizontal]) {
                    VStack(alignment: .leading, spacing: AppSpacing.m) {
                        HStack {
                            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                                Text(item.createdAt, format: .dateTime.year().month().day().hour().minute())
                                    .font(AppFont.displaySmall)
                                Text("\(item.width) x \(item.height) px - \(item.sourceCount) screenshots")
                                    .font(AppFont.bodySmall)
                                    .foregroundStyle(AppColor.textSecondary)
                                    .monospacedDigit()
                            }
                            Spacer()
                        }

                        Group {
                            if let image {
                                NativeImageView(image: image)
                                    .aspectRatio(contentMode: .fit)
                            } else {
                                ProgressView()
                                    .frame(maxWidth: .infinity, minHeight: 260)
                            }
                        }
                        .containerRelativeFrame(.horizontal) { length, _ in
                            max(280, min(length - (AppSpacing.m * 2), 760))
                        }
                        .background(AppColor.surface)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.m, style: .continuous))

                        HStack(spacing: AppSpacing.s) {
                            Button {
                                Task { _ = await library.toggleFavorite(id: item.id) }
                            } label: {
                                Label(item.isFavorite ? "Favorited" : "Favorite", systemImage: item.isFavorite ? "star.fill" : "star")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(SecondaryButtonStyle())

                            if let imageURL {
                                ShareLink(item: imageURL) {
                                    Label("Share", systemImage: "square.and.arrow.up")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(PrimaryButtonStyle())
                            }
                        }
                    }
                    .padding(AppSpacing.m)
                    .frame(maxWidth: .infinity)
                }
                .navigationTitle("Saved Shot")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem {
                        Button(role: .destructive) {
                            Task {
                                await library.delete(id: item.id)
                                dismiss()
                            }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .help("Delete")
                    }
                }
                .task(id: item.id) {
                    if let data = await library.thumbnailData(for: item) {
                        image = PlatformImageBridge.image(from: data)
                    }
                    imageURL = await library.imageURL(for: item)
                }
            } else {
                ContentUnavailableView("Missing Screenshot", systemImage: "exclamationmark.triangle")
            }
        }
    }
}

private struct SectionHeading: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(AppFont.heading)
            .foregroundStyle(AppColor.textPrimary)
    }
}

private struct StatusBanner: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "info.circle")
            .font(AppFont.bodySmall)
            .foregroundStyle(AppColor.textSecondary)
            .padding(AppSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColor.elevatedSurface)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.s, style: .continuous))
    }
}

private struct IconButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
        }
        .buttonStyle(IconButtonStyle())
        .accessibilityLabel(label)
        .help(label)
    }
}

private struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.bodySmall.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, AppSpacing.m)
            .frame(minHeight: 44)
            .background(
                isEnabled
                    ? (configuration.isPressed ? AppColor.accentPressed : AppColor.accent)
                    : AppColor.textTertiary
            )
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.s, style: .continuous))
            .contentShape(Rectangle())
    }
}

private struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.bodySmall.weight(.semibold))
            .foregroundStyle(
                isEnabled
                    ? (configuration.isPressed ? AppColor.accentPressed : AppColor.textPrimary)
                    : AppColor.textTertiary
            )
            .padding(.horizontal, AppSpacing.m)
            .frame(minHeight: 44)
            .background(configuration.isPressed ? AppColor.accentSoft : AppColor.elevatedSurface)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.s, style: .continuous))
            .contentShape(Rectangle())
    }
}

private struct IconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.bodySmall.weight(.semibold))
            .foregroundStyle(
                isEnabled
                    ? (configuration.isPressed ? AppColor.accentPressed : AppColor.textPrimary)
                    : AppColor.textTertiary
            )
            .frame(width: 44, height: 44)
            .background(configuration.isPressed ? AppColor.accentSoft : AppColor.elevatedSurface)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.s, style: .continuous))
            .contentShape(Rectangle())
    }
}

#Preview {
    ContentView()
}
