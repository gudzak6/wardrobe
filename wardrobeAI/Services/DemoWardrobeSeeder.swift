import Foundation
import SwiftData

@MainActor
struct DemoWardrobeSeeder {
    let context: ModelContext
    private let seededKey = "rotation.demoSeeded.v1"

    func seedIfNeeded() throws {
        let records = try context.fetch(FetchDescriptor<ClothingRecord>())
        if records.contains(where: \.isDemo) {
            UserDefaults.standard.set(true, forKey: seededKey)
            return
        }
        try insertCatalog()
        UserDefaults.standard.set(true, forKey: seededKey)
    }

    func resetDemo() throws {
        let catalog = try DemoCatalog.load()
        let catalogIDs = Set(catalog.items.map(\.id))
        let records = try context.fetch(FetchDescriptor<ClothingRecord>())
        for record in records where record.isDemo && !catalogIDs.contains(record.id) {
            context.delete(record)
        }
        let byID = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        let calendar = Calendar(identifier: .gregorian)
        let base = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)) ?? Date()
        for item in catalog.items {
            let domain = item.makeRecord(baseDate: base)
            if let record = byID[item.id] {
                record.apply(domain)
            } else {
                context.insert(makeRecord(domain))
            }
        }
        try context.save()
        UserDefaults.standard.set(true, forKey: seededKey)
    }

    private func insertCatalog() throws {
        let catalog = try DemoCatalog.load()
        let calendar = Calendar(identifier: .gregorian)
        let base = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)) ?? Date()
        for item in catalog.items {
            context.insert(makeRecord(item.makeRecord(baseDate: base)))
        }
        try context.save()
    }

    private func makeRecord(_ item: ClothingItem) -> ClothingRecord {
        ClothingRecord(
            id: item.id,
            ownerKey: item.ownerKey,
            name: item.name,
            categoryRaw: item.category.rawValue,
            subcategoryRaw: item.subcategory.rawValue,
            brand: item.brand,
            primaryColor: item.primaryColor,
            secondaryColors: item.secondaryColors,
            pattern: item.pattern,
            material: item.material,
            fit: item.fit,
            styleTags: item.styleTags,
            formalityRaw: item.formality?.rawValue,
            seasonsRaw: item.seasons.map(\.rawValue),
            warmthRaw: item.warmth?.rawValue,
            visualDescription: item.visualDescription,
            imageFilename: item.imageFilename,
            imagePath: item.imagePath,
            purchasePrice: item.purchasePrice,
            purchaseDate: item.purchaseDate,
            statusRaw: item.status.rawValue,
            wearCount: item.wearCount,
            sourceRaw: item.source.rawValue,
            isDemo: item.isDemo,
            createdAt: item.createdAt,
            updatedAt: item.updatedAt
        )
    }
}
