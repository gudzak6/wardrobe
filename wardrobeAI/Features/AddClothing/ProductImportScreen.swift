import Combine
import PhotosUI
import SwiftUI
import UIKit

struct ProductPhoto: Identifiable {
    let id: String
    let image: UIImage
    let color: String?
}

enum ProductImportFinish {
    case add(UIImage, ClothingItem)
    case replace(UIImage, URL)
}

@MainActor
final class ProductImportController: ObservableObject {
    let mode: ProductImportMode
    @Published var source: ClothingSource
    @Published var step: Step = .entry
    @Published var linkText = ""
    @Published var message: String?
    @Published var loadingLabel = "Opening the product page"
    @Published var photos: [ProductPhoto] = []
    @Published var selectedID: String?
    @Published var colorConfirmed = false
    @Published var product: ParsedProduct?
    @Published var cropSource: UIImage?
    @Published var fallbackTitle = "Import unavailable"
    @Published var fallbackDetail = ProductImportService.unavailableMessage
    @Published private(set) var finishToken = 0
    private(set) var finish: ProductImportFinish?
    private var finalURL: URL?
    private var attemptedURL: URL?
    private var generation = 0

    enum Step {
        case entry
        case loading
        case images
        case fallback
        case crop
    }

    init(mode: ProductImportMode, source: ClothingSource = .productLink) {
        self.mode = mode
        self.source = source
    }

    func prepare(source: ClothingSource) {
        generation += 1
        self.source = source
        step = .entry
        linkText = ""
        message = nil
        loadingLabel = "Opening the product page"
        photos = []
        selectedID = nil
        colorConfirmed = false
        product = nil
        cropSource = nil
        fallbackTitle = "Import unavailable"
        fallbackDetail = ProductImportService.unavailableMessage
        finish = nil
        finalURL = nil
        attemptedURL = nil
    }

    func submit() async {
        let raw = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            message = "Enter a product page link."
            step = .entry
            return
        }
        generation += 1
        let ticket = generation
        message = nil
        loadingLabel = "Opening the product page"
        step = .loading
        if case .allowed(let url) = ProductURLPolicy.decide(raw) {
            attemptedURL = url
        }
        let outcome = await ProductImportService.importPage(raw)
        guard ticket == generation else { return }
        switch outcome {
        case .ready(let product, let url):
            self.product = product
            finalURL = url
            attemptedURL = url
            let images = product.images
            var downloaded: [ProductPhoto] = []
            for (index, image) in images.enumerated() {
                guard ticket == generation else { return }
                loadingLabel = "Downloading product photos (\(index + 1) of \(images.count))"
                if let uiImage = await ProductImportService.download(image.url) {
                    downloaded.append(ProductPhoto(id: image.url.absoluteString, image: uiImage, color: image.color))
                }
            }
            guard ticket == generation else { return }
            photos = downloaded
            selectedID = downloaded.first?.id
            colorConfirmed = false
            if downloaded.isEmpty {
                fallbackTitle = "Import unavailable"
                fallbackDetail = "The product photos could not be downloaded."
                message = nil
                step = .fallback
            } else {
                step = .images
            }
        case .unavailable(let reason):
            product = nil
            photos = []
            message = nil
            fallbackTitle = "Import unavailable"
            fallbackDetail = reason
            step = .fallback
        case .rejected(let reason), .needsAccount(let reason):
            message = reason
            step = .entry
        }
    }

    func useScan(_ payload: String) {
        if let url = ProductURLPolicy.productLink(in: payload) {
            linkText = url.absoluteString
            Task { await submit() }
        } else {
            generation += 1
            product = nil
            photos = []
            message = nil
            fallbackTitle = "Not a product link"
            fallbackDetail = "This code isn't a product link."
            step = .fallback
        }
    }

    func select(_ id: String) {
        selectedID = id
        colorConfirmed = false
    }

    var selectedPhoto: ProductPhoto? {
        photos.first { $0.id == selectedID }
    }

    var colorPrompt: String {
        if let color = selectedPhoto?.color ?? product?.color {
            return "Retailer color: \(color). Confirm this image is that color."
        }
        return "Confirm this image is the color you bought."
    }

    func confirmSelection() {
        guard colorConfirmed, let photo = selectedPhoto, let url = finalURL ?? attemptedURL else { return }
        if mode == .replace {
            complete(.replace(photo.image, url))
            return
        }
        let item = ImportedClothing.draft(
            source: source,
            url: url,
            product: product,
            color: photo.color ?? product?.color
        )
        complete(.add(photo.image, item))
    }

    func beginCrop(_ image: UIImage) {
        cropSource = image
        step = .crop
    }

    func useCrop(_ image: UIImage) {
        let item = ImportedClothing.draft(
            source: .screenshot,
            url: finalURL ?? attemptedURL,
            product: product,
            color: product?.color
        )
        complete(.add(image, item))
    }

    private func complete(_ value: ProductImportFinish) {
        finish = value
        finishToken += 1
    }
}

struct ProductImportScreen: View {
    @ObservedObject var controller: ProductImportController
    var onFinish: (ProductImportFinish) -> Void
    var onCancel: () -> Void
    @State private var screenshot: PhotosPickerItem?

    var body: some View {
        Group {
            switch controller.step {
            case .entry:
                entry
            case .loading:
                loading
            case .images:
                images
            case .fallback:
                fallback
            case .crop:
                if let image = controller.cropSource {
                    ManualCropView(image: image) { cropped in
                        controller.useCrop(cropped)
                    } onCancel: {
                        controller.step = .fallback
                    }
                }
            }
        }
        .background(RotationColor.canvas)
        .navigationTitle(controller.mode == .replace ? "Replace product image" : "Product link")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: onCancel)
            }
        }
        .onChange(of: controller.finishToken) { _, _ in
            if let finish = controller.finish { onFinish(finish) }
        }
        .onChange(of: screenshot) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    controller.beginCrop(image)
                }
                screenshot = nil
            }
        }
    }

    private var entry: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                Text(controller.mode == .replace ? "Paste a retailer link" : "Paste a product link")
                    .font(RotationFont.display)
                    .foregroundStyle(RotationColor.ink)
                Text(controller.mode == .replace
                     ? "Rotation reads the public product page and replaces the photo when you confirm the color."
                     : "Rotation reads the public product page, then you choose the photo and confirm the color.")
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("https://", text: $controller.linkText)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textContentType(.URL)
                    .submitLabel(.go)
                    .padding(RotationSpace.sm)
                    .background(RotationColor.well)
                    .onSubmit { Task { await controller.submit() } }
                if let message = controller.message {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(RotationColor.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Import") { Task { await controller.submit() } }
                    .buttonStyle(RotationPrimaryButton())
                    .disabled(controller.linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if controller.message != nil, controller.mode == .add {
                    screenshotControl(title: "Upload a screenshot instead")
                }
            }
            .padding(RotationSpace.lg)
        }
    }

    private var loading: some View {
        VStack(alignment: .leading, spacing: RotationSpace.lg) {
            Text(controller.loadingLabel)
                .font(RotationFont.display)
                .foregroundStyle(RotationColor.ink)
            ProgressView()
            Spacer()
        }
        .padding(RotationSpace.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var images: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                Text("Choose the photo")
                    .font(RotationFont.display)
                    .foregroundStyle(RotationColor.ink)
                Text(controller.colorPrompt)
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: RotationSpace.sm) {
                    ForEach(controller.photos) { photo in
                        Button {
                            controller.select(photo.id)
                        } label: {
                            Image(uiImage: photo.image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .frame(height: 180)
                                .background(RotationColor.well)
                                .overlay {
                                    if controller.selectedID == photo.id {
                                        Rectangle().strokeBorder(RotationColor.ink, lineWidth: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(photo.color.map { "Product photo, \($0)" } ?? "Product photo")
                        .accessibilityAddTraits(controller.selectedID == photo.id ? .isSelected : [])
                    }
                }
                Toggle("This image matches the color I bought", isOn: $controller.colorConfirmed)
                    .font(.subheadline)
                    .disabled(controller.selectedPhoto == nil)
                Button(controller.mode == .replace ? "Use this image" : "Continue") {
                    controller.confirmSelection()
                }
                .buttonStyle(RotationPrimaryButton())
                .disabled(!controller.colorConfirmed || controller.selectedPhoto == nil)
            }
            .padding(RotationSpace.lg)
        }
    }

    private var fallback: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                Text(controller.fallbackTitle)
                    .font(RotationFont.display)
                    .foregroundStyle(RotationColor.ink)
                Text(controller.fallbackDetail)
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if controller.mode == .add {
                    Text("Upload a screenshot of the product page, then crop the product image. Rotation reads that photograph once.")
                        .font(RotationFont.body)
                        .foregroundStyle(RotationColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    screenshotControl(title: "Upload a screenshot")
                } else {
                    Text("The current photo stays as it is. You can choose another photograph with Replace image.")
                        .font(.subheadline)
                        .foregroundStyle(RotationColor.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Enter a different link") { controller.step = .entry }
                    .buttonStyle(RotationQuietButton())
            }
            .padding(RotationSpace.lg)
        }
    }

    private func screenshotControl(title: String) -> some View {
        PhotosPicker(selection: $screenshot, matching: .images) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(RotationColor.canvas)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(RotationColor.ink)
        }
        .buttonStyle(.plain)
    }
}

struct ManualCropView: View {
    let image: UIImage
    var onUse: (UIImage) -> Void
    var onCancel: () -> Void
    @State private var unit = CGRect(x: 0.08, y: 0.08, width: 0.84, height: 0.84)
    @State private var dragStart: CGRect?
    @State private var pinchStart: CGRect?

    var body: some View {
        VStack(alignment: .leading, spacing: RotationSpace.lg) {
            Text("Crop the product")
                .font(RotationFont.display)
                .foregroundStyle(RotationColor.ink)
            Text("Drag the box onto the product and pinch to resize it. Use the full image when the screenshot is already the product.")
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
            GeometryReader { geometry in
                let fitted = fit(imageSize: image.size, in: geometry.size)
                ZStack(alignment: .topLeading) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                    cropBox(fitted: fitted)
                }
            }
            .frame(maxHeight: 420)
            Button("Use the full image") { unit = CGRect(x: 0, y: 0, width: 1, height: 1) }
                .buttonStyle(RotationQuietButton())
            Button("Use this crop") {
                onUse(CropMath.crop(image, unit: unit) ?? image)
            }
            .buttonStyle(RotationPrimaryButton())
            Button("Back", action: onCancel)
                .buttonStyle(RotationQuietButton())
        }
        .padding(RotationSpace.lg)
    }

    private func cropBox(fitted: CGRect) -> some View {
        let box = CGRect(
            x: fitted.minX + unit.minX * fitted.width,
            y: fitted.minY + unit.minY * fitted.height,
            width: unit.width * fitted.width,
            height: unit.height * fitted.height
        )
        return Rectangle()
            .strokeBorder(RotationColor.ink, lineWidth: 2)
            .background(Color.black.opacity(0.08))
            .frame(width: box.width, height: box.height)
            .offset(x: box.minX, y: box.minY)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        guard fitted.width > 0, fitted.height > 0 else { return }
                        let start = dragStart ?? unit
                        dragStart = start
                        unit = CropMath.clamped(start.offsetBy(
                            dx: value.translation.width / fitted.width,
                            dy: value.translation.height / fitted.height
                        ))
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { value in
                        let start = pinchStart ?? unit
                        pinchStart = start
                        let width = start.width * value
                        let height = start.height * value
                        unit = CropMath.clamped(CGRect(
                            x: start.midX - width / 2,
                            y: start.midY - height / 2,
                            width: width,
                            height: height
                        ))
                    }
                    .onEnded { _ in pinchStart = nil }
            )
    }

    private func fit(imageSize: CGSize, in viewSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, viewSize.width > 0, viewSize.height > 0 else { return .zero }
        let scale = min(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        let origin = CGPoint(x: (viewSize.width - size.width) / 2, y: (viewSize.height - size.height) / 2)
        return CGRect(origin: origin, size: size)
    }
}

struct ReplaceProductImageView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var controller = ProductImportController(mode: .replace)
    @State private var prepared = false
    let itemID: UUID
    var onDone: () -> Void
    var onCancel: () -> Void

    var body: some View {
        ProductImportScreen(controller: controller) { finish in
            guard case .replace(let image, let url) = finish else { return }
            do {
                let saved = try environment.replaceProductImage(id: itemID, image: image, productURL: url.absoluteString)
                if saved {
                    onDone()
                } else {
                    controller.message = "The product image could not be saved."
                    controller.step = .entry
                }
            } catch {
                controller.message = "The product image could not be saved."
                controller.step = .entry
            }
        } onCancel: {
            onCancel()
        }
        .onAppear {
            guard !prepared else { return }
            prepared = true
            controller.prepare(source: .productLink)
        }
    }
}

struct ProductConfirmationView: View {
    let item: ClothingItem
    let image: UIImage?
    var onEdit: () -> Void
    var onSave: () -> Void

    private var canSave: Bool {
        !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                Text("Confirm")
                    .font(RotationFont.display)
                    .foregroundStyle(RotationColor.ink)
                Text("Retailer details stay as they were on the page. You can edit anything before saving.")
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 280)
                        .frame(maxWidth: .infinity)
                        .background(RotationColor.well)
                }
                VStack(alignment: .leading, spacing: RotationSpace.xs) {
                    line("Name", item.name.isEmpty ? "Add a name" : item.name)
                    if let brand = item.brand, !brand.isEmpty { line("Brand", brand) }
                    if let color = item.primaryColor, !color.isEmpty { line("Color", color) }
                    if let price = item.purchasePrice {
                        line("Price", price.formatted(.number.precision(.fractionLength(0...2))))
                    }
                    if let url = item.productURL, let link = URL(string: url) {
                        Link(link.host() ?? "Product page", destination: link)
                            .font(.subheadline)
                    }
                }
                if let description = item.visualDescription, !description.isEmpty {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(RotationColor.ink)
                        .lineLimit(4)
                }
                if !item.inferredFields.isEmpty {
                    Text("Styling details were read from the photograph once.")
                        .font(.subheadline)
                        .foregroundStyle(RotationColor.secondary)
                }
                if !canSave {
                    Text("Add a name before saving.")
                        .font(.subheadline)
                        .foregroundStyle(RotationColor.secondary)
                }
                Button("Save to wardrobe", action: onSave)
                    .buttonStyle(RotationPrimaryButton())
                    .disabled(!canSave)
                Button("Edit details", action: onEdit)
                    .buttonStyle(RotationQuietButton())
            }
            .padding(RotationSpace.lg)
        }
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(RotationColor.secondary)
            Spacer(minLength: RotationSpace.md)
            Text(value)
                .foregroundStyle(RotationColor.ink)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}
