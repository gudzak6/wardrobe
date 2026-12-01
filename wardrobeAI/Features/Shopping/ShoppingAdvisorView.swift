import PhotosUI
import SwiftUI
import UIKit

struct ShoppingAdvisorView: View {
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var profile: ProfileStore

    var initialURL: String?
    var onClose: () -> Void

    @State private var urlText = ""
    @State private var budgetText = ""
    @State private var intent: PurchaseIntent = .unspecified
    @State private var stage: Stage = .entry
    @State private var product = ProspectiveProduct()
    @State private var localImage: UIImage?
    @State private var screenshotItem: PhotosPickerItem?
    @State private var message: String?
    @State private var similar: [SimilarityMatch] = []
    @State private var compatible: [ClothingItem] = []
    @State private var analysis: PurchaseAnalysis?
    @State private var priceText = ""

    var body: some View {
        Group {
            switch stage {
            case .entry:
                entry
            case .working(let title, let step):
                working(title, step: step)
            case .preview:
                preview
            case .result:
                if let analysis {
                    PurchaseAnalysisView(
                        product: product,
                        image: localImage,
                        analysis: analysis,
                        similar: similar,
                        compatible: compatible,
                        wardrobe: closet.visible(to: session)
                    )
                }
            }
        }
        .background(RotationColor.canvas)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", action: onClose)
            }
        }
        .onAppear {
            if urlText.isEmpty, let initialURL {
                urlText = initialURL
            }
        }
        .task(id: initialURL) {
            guard let initialURL, !initialURL.isEmpty, stage == .entry else { return }
            urlText = initialURL
            await retrieve()
        }
        .onChange(of: screenshotItem) { _, item in
            guard let item else { return }
            Task { await readScreenshot(item) }
        }
    }

    private var entry: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                VStack(alignment: .leading, spacing: RotationSpace.xs) {
                    Text("Shopping advisor")
                        .font(RotationFont.display)
                        .foregroundStyle(RotationColor.ink)
                    Text("Upload a photo or screenshot. Rotation reads the piece, compares it with clothes you own, and says whether to buy it.")
                        .font(RotationFont.body)
                        .foregroundStyle(RotationColor.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                PhotosPicker(selection: $screenshotItem, matching: .images) {
                    Text("Upload photo or screenshot")
                }
                .buttonStyle(RotationPrimaryButton())
                if let message {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(RotationColor.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: RotationSpace.sm) {
                    Text("Or paste a product link")
                        .font(RotationFont.meta)
                        .foregroundStyle(RotationColor.secondary)
                    TextField("Product URL", text: $urlText)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .font(.body)
                    HStack {
                        Button("Paste") { paste() }
                            .buttonStyle(RotationQuietButton())
                        Button("Analyze purchase") { Task { await retrieve() } }
                            .buttonStyle(RotationQuietButton())
                            .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                optionalContext
            }
            .padding(RotationSpace.lg)
        }
    }

    private var optionalContext: some View {
        VStack(alignment: .leading, spacing: RotationSpace.sm) {
            Text("Optional")
                .font(RotationFont.meta)
                .foregroundStyle(RotationColor.secondary)
            TextField("Budget", text: $budgetText)
                .keyboardType(.decimalPad)
            Picker("Intent", selection: $intent) {
                ForEach(PurchaseIntent.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .pickerStyle(.menu)
        }
    }

    private func working(_ title: String, step: Int) -> some View {
        VStack(alignment: .leading, spacing: RotationSpace.lg) {
            Text(title)
                .font(RotationFont.display)
                .foregroundStyle(RotationColor.ink)
            VStack(alignment: .leading, spacing: RotationSpace.sm) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, label in
                    Text(label)
                        .font(.body.weight(index == step ? .medium : .regular))
                        .foregroundStyle(index == step ? RotationColor.ink : RotationColor.tertiary)
                }
            }
            Spacer()
        }
        .padding(RotationSpace.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var preview: some View {
        Form {
            Section {
                productImage
                if product.variants.count > 1 {
                    ForEach(product.variants) { variant in
                        Button(variant.color ?? variant.name ?? "Option") {
                            product = product.selecting(variant)
                        }
                    }
                }
                TextField("Name", text: $product.name)
                TextField("Brand", text: $product.brand)
                TextField("Price", text: $priceText)
                    .keyboardType(.decimalPad)
                    .onChange(of: priceText) { _, value in
                        let cleaned = value.replacingOccurrences(of: "[^0-9.]", with: "", options: .regularExpression)
                        product.price = cleaned.isEmpty ? nil : Double(cleaned)
                    }
                TextField("Currency", text: currencyBinding)
                TextField("Color", text: $product.color)
            }
            Section("Type") {
                Picker("Category", selection: $product.category) {
                    Text("Not set").tag(Optional<ClothingCategory>.none)
                    ForEach(ClothingCategory.allCases) { category in
                        Text(category.title).tag(Optional(category))
                    }
                }
                if let category = product.category {
                    Picker("Subcategory", selection: $product.subcategory) {
                        Text("Not set").tag(Optional<ClothingSubcategory>.none)
                        ForEach(ClothingSubcategory.options(for: category)) { subcategory in
                            Text(subcategory.title).tag(Optional(subcategory))
                        }
                    }
                }
                TextField("Material", text: $product.material)
                TextField("Fit", text: $product.fit)
                TextField("Silhouette", text: $product.silhouette)
            }
            Section("Notes") {
                TextField("Description", text: $product.summary, axis: .vertical)
            }
            if let message {
                Section {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(RotationColor.secondary)
                }
            }
            Section {
                Button("Analyze purchase") { Task { await recommend() } }
                    .buttonStyle(RotationPrimaryButton())
            }
        }
        .onChange(of: product.category) { _, category in
            guard let subcategory = product.subcategory else { return }
            if category == nil || (subcategory != .other && subcategory.category != category) {
                product.subcategory = nil
            }
        }
    }

    private var productImage: some View {
        Group {
            if let localImage {
                Image(uiImage: localImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 280)
            } else {
                RemoteProductImage(urlString: product.imageURL, name: product.name)
                    .frame(maxHeight: 280)
            }
        }
    }

    private var currencyBinding: Binding<String> {
        Binding(
            get: { product.currency ?? "" },
            set: { product.currency = $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        )
    }

    private var steps: [String] {
        [
            localImage == nil ? "Retrieving the product" : "Reading the photo",
            "Comparing your wardrobe",
            "Writing the recommendation"
        ]
    }

    private func paste() {
        let pasted = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if pasted.isEmpty {
            message = "The clipboard has no link."
        } else {
            urlText = pasted
            message = nil
        }
    }

    private func retrieve() async {
        message = nil
        stage = .working("Retrieving the product", 0)
        switch await ShoppingAdvisorService.extract(urlText) {
        case .success(let extracted):
            product = extracted
            priceText = extracted.price.map { String($0) } ?? ""
            localImage = nil
            if extracted.recoveredFromLink {
                message = "The product page blocked the full details. The name comes from the link. Add the color and price, then analyze the purchase."
                stage = .preview
            } else if extracted.needsReview {
                stage = .preview
            } else {
                await recommend()
            }
        case .failure(let failure):
            message = failure.message
            stage = .entry
        }
    }

    private func recommend() async {
        message = nil
        let wardrobe = closet.visible(to: session)
        stage = .working("Comparing your wardrobe", 1)
        await Task.yield()
        similar = WardrobeSimilarity.similar(to: product, in: wardrobe)
        compatible = WardrobeSimilarity.compatible(to: product, in: wardrobe, excluding: Set(similar.map(\.itemID)))
        let spread = WardrobeSimilarity.distribution(wardrobe)
        stage = .working("Writing the recommendation", 2)
        switch await ShoppingAdvisorService.analyze(
            product: product,
            similar: similar,
            compatible: compatible,
            distribution: spread,
            wardrobe: wardrobe,
            profile: profile.profile,
            budget: budgetText,
            intent: intent
        ) {
        case .success(let written):
            analysis = written
            stage = .result
        case .failure(let failure):
            message = failure.message
            stage = localImage == nil ? .preview : .entry
        }
    }

    private func readScreenshot(_ item: PhotosPickerItem) async {
        message = nil
        screenshotItem = nil
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            message = "That photo could not be opened."
            stage = .entry
            return
        }
        localImage = image
        stage = .working("Reading the photo", 0)
        let visible = ShoppingPhotoText.product(from: ShoppingPhotoText.lines(in: image))
        let draft = ClothingItem.draft(source: .screenshot)
        let analyzed = await readWithin(18) {
            await GeminiGateway.analyze(image: image, draft: draft, maxSide: 1280, quality: 0.72)
        }
        var read = analyzed.map { ProspectiveProduct.from(item: $0) } ?? ProspectiveProduct()
        if let visible, GarmentName.classify(visible.name) != nil {
            read.name = visible.name
            read.category = visible.category
            read.subcategory = visible.subcategory
        } else if read.name.isEmpty, let visible {
            read.name = visible.name
            read.category = visible.category
            read.subcategory = visible.subcategory
        }
        if read.color.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let color = visible?.colorName {
            read.color = color
        }
        if read.price == nil { read.price = visible?.price }
        product = read
        await recommend()
    }

    private func readWithin(_ seconds: Double, _ work: @escaping () async -> ClothingItem?) async -> ClothingItem? {
        await withTaskGroup(of: Optional<ClothingItem>.self) { group in
            group.addTask { await work() }
            group.addTask {
                try? await Task.sleep(for: .seconds(seconds))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private enum Stage: Equatable {
        case entry
        case working(String, Int)
        case preview
        case result
    }
}

struct RemoteProductImage: View {
    var urlString: String?
    var name: String

    var body: some View {
        ZStack {
            RotationColor.well
            if let urlString, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        monogram
                    }
                }
            } else {
                monogram
            }
        }
        .aspectRatio(RotationImageRatio.clothing, contentMode: .fit)
    }

    private var monogram: some View {
        Text(name.first.map { String($0).uppercased() } ?? "·")
            .font(RotationFont.headline)
            .foregroundStyle(RotationColor.tertiary)
    }
}
