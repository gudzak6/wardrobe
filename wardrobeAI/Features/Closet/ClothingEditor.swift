import SwiftUI
import UIKit

struct ClothingEditor: View {
    @State private var item: ClothingItem
    @State private var secondaryText: String
    @State private var styleText: String
    @State private var priceText: String
    @State private var includeDate: Bool
    let image: UIImage?
    var onSave: (ClothingItem) -> Void
    var onCancel: () -> Void

    init(item: ClothingItem, image: UIImage?, onSave: @escaping (ClothingItem) -> Void, onCancel: @escaping () -> Void) {
        _item = State(initialValue: item)
        _secondaryText = State(initialValue: item.secondaryColors.joined(separator: ", "))
        _styleText = State(initialValue: item.styleTags.joined(separator: ", "))
        _priceText = State(initialValue: item.purchasePrice.map { String($0) } ?? "")
        _includeDate = State(initialValue: item.purchaseDate != nil)
        self.image = image
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        Form {
            Section {
                preview
                TextField("Name", text: $item.name)
                    .textInputAutocapitalization(.words)
            }
            Section("Type") {
                Picker("Category", selection: $item.category) {
                    ForEach(ClothingCategory.allCases) { category in
                        Text(category.title).tag(category)
                    }
                }
                Picker("Subcategory", selection: $item.subcategory) {
                    ForEach(ClothingSubcategory.options(for: item.category)) { subcategory in
                        Text(subcategory.title).tag(subcategory)
                    }
                }
            }
            Section("Details") {
                TextField("Brand", text: optionalBinding(\.brand))
                TextField("Size", text: optionalBinding(\.size))
                TextField("Primary color", text: optionalBinding(\.primaryColor))
                TextField("Other colors, comma separated", text: $secondaryText)
                TextField("Material", text: optionalBinding(\.material))
                TextField("Pattern", text: optionalBinding(\.pattern))
                TextField("Fit", text: optionalBinding(\.fit))
                Picker("Formality", selection: formalityBinding) {
                    Text("Not set").tag(Optional<Formality>.none)
                    ForEach(Formality.allCases) { formality in
                        Text(formality.title).tag(Optional(formality))
                    }
                }
                Picker("Warmth", selection: warmthBinding) {
                    Text("Not set").tag(Optional<Warmth>.none)
                    ForEach(Warmth.allCases) { warmth in
                        Text(warmth.title).tag(Optional(warmth))
                    }
                }
                TextField("Style tags, comma separated", text: $styleText)
            }
            Section("Seasons") {
                ForEach(Season.allCases) { season in
                    Toggle(season.title, isOn: seasonBinding(season))
                }
            }
            Section("Notes") {
                TextField("Description", text: optionalBinding(\.visualDescription), axis: .vertical)
                    .lineLimit(3...6)
            }
            Section("Purchase") {
                TextField("Price", text: $priceText)
                    .keyboardType(.decimalPad)
                Toggle("Purchase date", isOn: $includeDate)
                if includeDate {
                    DatePicker(
                        "Date",
                        selection: dateBinding,
                        displayedComponents: .date
                    )
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(RotationColor.canvas)
        .navigationTitle(item.name.isEmpty ? "New piece" : "Edit")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: onCancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { commit() }
                    .disabled(item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onChange(of: item.category) { _, category in
            let options = ClothingSubcategory.options(for: category)
            if !options.contains(item.subcategory) {
                item.subcategory = options[0]
            }
        }
    }

    @ViewBuilder
    private var preview: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 280)
                .frame(maxWidth: .infinity)
                .background(RotationColor.well)
        } else if item.imageFilename != nil || item.imagePath != nil {
            GarmentImageView(item: item, maxPixel: 800, showsLabel: false, context: .detail)
                .frame(height: 280)
        }
    }

    private func commit() {
        var copy = item
        copy.name = copy.name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.secondaryColors = split(secondaryText)
        copy.styleTags = split(styleText)
        copy.brand = blankToNil(copy.brand)
        copy.size = blankToNil(copy.size)
        copy.primaryColor = blankToNil(copy.primaryColor)
        copy.material = blankToNil(copy.material)
        copy.pattern = blankToNil(copy.pattern)
        copy.fit = blankToNil(copy.fit)
        copy.visualDescription = blankToNil(copy.visualDescription)
        if let value = Double(priceText.replacingOccurrences(of: ",", with: "")) {
            copy.purchasePrice = value
        } else {
            copy.purchasePrice = nil
        }
        if !includeDate { copy.purchaseDate = nil }
        copy.updatedAt = .now
        onSave(copy)
    }

    private func split(_ text: String) -> [String] {
        text.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func blankToNil(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private func optionalBinding(_ keyPath: WritableKeyPath<ClothingItem, String?>) -> Binding<String> {
        Binding(
            get: { item[keyPath: keyPath] ?? "" },
            set: { item[keyPath: keyPath] = $0 }
        )
    }

    private var formalityBinding: Binding<Formality?> {
        Binding(get: { item.formality }, set: { item.formality = $0 })
    }

    private var warmthBinding: Binding<Warmth?> {
        Binding(get: { item.warmth }, set: { item.warmth = $0 })
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { item.purchaseDate ?? Date() },
            set: { item.purchaseDate = $0 }
        )
    }

    private func seasonBinding(_ season: Season) -> Binding<Bool> {
        Binding(
            get: { item.seasons.contains(season) },
            set: { isOn in
                if isOn {
                    if !item.seasons.contains(season) { item.seasons.append(season) }
                } else {
                    item.seasons.removeAll { $0 == season }
                }
            }
        )
    }
}
