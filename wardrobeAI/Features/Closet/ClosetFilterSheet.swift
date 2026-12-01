import SwiftUI

struct ClosetFilterSheet: View {
    @Binding var query: ClosetQuery
    let items: [ClothingItem]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Sort") {
                    Picker("Sort", selection: $query.sort) {
                        ForEach(ClosetSort.allCases) { sort in
                            Text(sort.title).tag(sort)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                if !colors.isEmpty {
                    Section("Color") {
                        optionalPicker(selection: $query.color, options: colors)
                    }
                }
                if !brands.isEmpty {
                    Section("Brand") {
                        optionalPicker(selection: $query.brand, options: brands)
                    }
                }
                if !styles.isEmpty {
                    Section("Style") {
                        optionalPicker(selection: $query.style, options: styles)
                    }
                }
                Section("Season") {
                    Picker("Season", selection: seasonBinding) {
                        Text("Any").tag(Optional<Season>.none)
                        ForEach(Season.allCases) { season in
                            Text(season.title).tag(Optional(season))
                        }
                    }
                }
                Section("Formality") {
                    Picker("Formality", selection: formalityBinding) {
                        Text("Any").tag(Optional<Formality>.none)
                        ForEach(Formality.allCases) { formality in
                            Text(formality.title).tag(Optional(formality))
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(RotationColor.canvas)
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") { query = ClosetQuery(text: query.text) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var colors: [String] {
        Array(Set(items.compactMap(\.primaryColor))).sorted()
    }

    private var brands: [String] {
        Array(Set(items.compactMap { brand in
            let trimmed = brand.brand?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        })).sorted()
    }

    private var styles: [String] {
        Array(Set(items.flatMap(\.styleTags))).sorted()
    }

    private var seasonBinding: Binding<Season?> {
        Binding(get: { query.season }, set: { query.season = $0 })
    }

    private var formalityBinding: Binding<Formality?> {
        Binding(get: { query.formality }, set: { query.formality = $0 })
    }

    private func optionalPicker(selection: Binding<String?>, options: [String]) -> some View {
        Picker("Choice", selection: selection) {
            Text("Any").tag(Optional<String>.none)
            ForEach(options, id: \.self) { option in
                Text(option).tag(Optional(option))
            }
        }
    }
}
