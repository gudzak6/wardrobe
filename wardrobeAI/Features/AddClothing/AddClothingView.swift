import AVFoundation
import Combine
import PhotosUI
import SwiftUI
import UIKit
import VisionKit

struct PendingPhoto: Identifiable {
    let id = UUID()
    let image: UIImage
    let source: ClothingSource
}

@MainActor
final class AddClothingModel: ObservableObject {
    enum Phase: Equatable {
        case hub
        case importingProduct
        case advising
        case analyzing
        case review
        case confirm
        case finished(UUID)
    }

    @Published var phase: Phase = .hub
    @Published var draft = ClothingItem.draft(source: .manual)
    @Published var currentImage: UIImage?
    @Published var queue: [PendingPhoto] = []
    @Published var cameraUnavailable = false
    @Published var feedback = 0
    @Published var progressLabel: String?
    @Published var confirmsProduct = false

    func beginManual() {
        queue = []
        currentImage = nil
        draft = ClothingItem.draft(source: .manual)
        progressLabel = nil
        phase = .review
    }

    func begin(
        image: UIImage,
        source: ClothingSource,
        draft prepared: ClothingItem? = nil,
        remaining: [PendingPhoto] = [],
        index: Int = 1,
        total: Int = 1,
        confirmProduct: Bool = false
    ) {
        currentImage = image
        draft = prepared ?? ClothingItem.draft(source: source)
        queue = remaining
        progressLabel = total > 1 ? "\(index) of \(total)" : nil
        confirmsProduct = confirmProduct
        phase = .analyzing
    }

    func saved(_ item: ClothingItem) {
        feedback += 1
        phase = .finished(item.id)
    }

    func reviewNext() {
        guard let next = queue.first else {
            phase = .hub
            return
        }
        let rest = Array(queue.dropFirst())
        begin(image: next.image, source: next.source, remaining: rest)
    }

    func reset() {
        phase = .hub
        currentImage = nil
        queue = []
        progressLabel = nil
        confirmsProduct = false
        draft = ClothingItem.draft(source: .manual)
    }
}

struct AddClothingView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var tabs: TabRouter
    @EnvironmentObject private var studio: OutfitStudioModel
    @StateObject private var model = AddClothingModel()
    @StateObject private var importController = ProductImportController(mode: .add)
    @State private var libraryItems: [PhotosPickerItem] = []
    @State private var screenshotItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var showScanner = false
    @State private var scannerMessage: String?
    @State private var advisorLink: String?

    var body: some View {
        NavigationStack {
            Group {
                switch model.phase {
                case .hub:
                    hub
                case .importingProduct:
                    ProductImportScreen(controller: importController) { finish in
                        if case .add(let image, let draft) = finish {
                            model.begin(image: image, source: draft.source, draft: draft, confirmProduct: true)
                        }
                    } onCancel: {
                        model.phase = .hub
                    }
                case .advising:
                    ShoppingAdvisorView(initialURL: advisorLink) {
                        advisorLink = nil
                        model.phase = .hub
                    }
                case .analyzing:
                    analyzing
                case .confirm:
                    ProductConfirmationView(item: model.draft, image: model.currentImage, onEdit: {
                        model.phase = .review
                    }, onSave: {
                        save(model.draft)
                    })
                case .review:
                    ClothingEditor(item: model.draft, image: model.currentImage) { item in
                        save(item)
                    } onCancel: {
                        if model.confirmsProduct {
                            model.phase = .confirm
                        } else {
                            model.reset()
                        }
                    }
                    .toolbar {
                        if let progress = model.progressLabel {
                            ToolbarItem(placement: .principal) {
                                Text(progress)
                                    .font(.caption)
                                    .foregroundStyle(RotationColor.secondary)
                            }
                        }
                    }
                case .finished(let id):
                    finished(id)
                }
            }
            .background(RotationColor.canvas)
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker { image in
                model.begin(image: image, source: .camera)
            }
        }
        .fullScreenCover(isPresented: $showScanner) {
            QRScannerView { payload in
                showScanner = false
                if let url = ProductURLPolicy.productLink(in: payload) {
                    advisorLink = url.absoluteString
                    model.phase = .advising
                } else {
                    scannerMessage = "This code isn't a product link. Paste the page in Shopping advisor."
                }
            } onCancel: {
                showScanner = false
            }
        }
        .alert("QR code", isPresented: scannerAlert) {
            Button("OK", role: .cancel) { scannerMessage = nil }
        } message: {
            Text(scannerMessage ?? "")
        }
        .alert("No camera on this device", isPresented: $model.cameraUnavailable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Choose a photo from the library instead. The simulator does not include a camera.")
        }
        .sensoryFeedback(.success, trigger: model.feedback)
        .onChange(of: libraryItems) { _, items in
            Task { await load(items, source: .library) }
        }
        .onChange(of: screenshotItems) { _, items in
            Task { await load(items, source: .screenshot) }
        }
    }

    private var hub: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                VStack(alignment: .leading, spacing: RotationSpace.xs) {
                    Text("Add")
                        .font(RotationFont.display)
                        .foregroundStyle(RotationColor.ink)
                    Text("Ask whether a product is worth buying, scan a QR code, or add a photograph. A signed-in account can read the page and compare it with your wardrobe.")
                        .font(RotationFont.body)
                        .foregroundStyle(RotationColor.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    advisorLink = nil
                    model.phase = .advising
                } label: {
                    methodRow(title: "Shopping advisor", detail: "Paste a product link and see whether it fits the wardrobe you already own.")
                }
                .buttonStyle(.plain)
                Button(action: openScanner) {
                    methodRow(title: "Scan QR code", detail: "Open a product page in the shopping advisor.")
                }
                .buttonStyle(.plain)
                PhotosPicker(selection: $libraryItems, maxSelectionCount: 12, matching: .images) {
                    methodRow(title: "Choose from library", detail: "Select one photo or a small batch.")
                }
                .buttonStyle(.plain)
                Button {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        showCamera = true
                    } else {
                        model.cameraUnavailable = true
                    }
                } label: {
                    methodRow(title: "Take a photo", detail: "Use the camera, then confirm the details.")
                }
                .buttonStyle(.plain)
                PhotosPicker(selection: $screenshotItems, maxSelectionCount: 12, matching: .images) {
                    methodRow(title: "Import a product screenshot", detail: "A product image is saved as the piece. You name it.")
                }
                .buttonStyle(.plain)
                Button(action: model.beginManual) {
                    methodRow(title: "Add manually", detail: "Enter the piece without a photograph.")
                }
                .buttonStyle(.plain)
            }
            .padding(RotationSpace.lg)
        }
    }

    private var analyzing: some View {
        VStack(alignment: .leading, spacing: RotationSpace.lg) {
            Text("Reading this piece")
                .font(RotationFont.display)
                .foregroundStyle(RotationColor.ink)
            Text(model.confirmsProduct
                 ? "The product image is read once. Details from the retailer are kept."
                 : "The photograph is sent to the styling service. You still confirm every detail before it is saved.")
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let image = model.currentImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 360)
            }
        }
        .padding(RotationSpace.lg)
        .task {
            if model.confirmsProduct {
                if let image = model.currentImage {
                    model.draft = await GeminiGateway.enrich(image: image, draft: model.draft)
                }
                model.phase = .confirm
            } else if let image = model.currentImage, let analyzed = await GeminiGateway.analyze(image: image, draft: model.draft) {
                model.draft = analyzed
                model.phase = .review
            } else {
                model.phase = .review
            }
        }
    }

    private func methodRow(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: RotationSpace.xxs) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(RotationColor.ink)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(RotationColor.secondary)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .padding(.vertical, RotationSpace.xs)
        .overlay(alignment: .bottom) {
            Rectangle().fill(RotationColor.hairline).frame(height: 1)
        }
    }

    private func finished(_ id: UUID) -> some View {
        let name = closet.item(id: id)?.name ?? "This piece"
        return VStack(alignment: .leading, spacing: RotationSpace.lg) {
            Text("Saved")
                .font(RotationFont.display)
                .foregroundStyle(RotationColor.ink)
            Text("\(name) is in the closet.")
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
            if model.confirmsProduct {
                Button("Style my new purchase") { style(id) }
                    .buttonStyle(RotationPrimaryButton())
                Button("Add another") { model.reset() }
                    .buttonStyle(RotationQuietButton())
            } else {
                Button("Add another") { model.reset() }
                    .buttonStyle(RotationPrimaryButton())
                Button("Create outfits with this piece") { style(id) }
                    .buttonStyle(RotationQuietButton())
            }
            Button("View in closet") {
                model.reset()
                tabs.tab = .closet
            }
            .buttonStyle(RotationQuietButton())
            if !model.queue.isEmpty {
                Button("Review next photo") { model.reviewNext() }
                    .buttonStyle(RotationQuietButton())
            }
            Spacer()
        }
        .padding(RotationSpace.lg)
    }

    private func load(_ items: [PhotosPickerItem], source: ClothingSource) async {
        guard !items.isEmpty else { return }
        var photos: [PendingPhoto] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                photos.append(PendingPhoto(image: image, source: source))
            }
        }
        guard let first = photos.first else { return }
        model.begin(
            image: first.image,
            source: source,
            remaining: Array(photos.dropFirst()),
            index: 1,
            total: photos.count
        )
        libraryItems = []
        screenshotItems = []
    }

    private func save(_ item: ClothingItem) {
        var copy = item
        if copy.productURL == nil { copy.productURL = model.draft.productURL }
        try? environment.saveClothing(copy, image: model.currentImage)
        model.saved(copy)
    }

    private func style(_ id: UUID) {
        studio.focus(on: id)
        studio.showsEditor = false
        environment.personalStylist.begin(anchor: id)
        model.reset()
        tabs.tab = .studio
    }

    private var scannerAlert: Binding<Bool> {
        Binding(get: { scannerMessage != nil }, set: { if !$0 { scannerMessage = nil } })
    }

    private func openScanner() {
        guard DataScannerViewController.isSupported else {
            scannerMessage = "This device can't scan a QR code. Paste the product link in Shopping advisor."
            return
        }
        Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .video)
            if allowed, DataScannerViewController.isAvailable {
                showScanner = true
            } else {
                scannerMessage = "Allow camera access to scan a QR code, or paste the product link in Shopping advisor."
            }
        }
    }
}
