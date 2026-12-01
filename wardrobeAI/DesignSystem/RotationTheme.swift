import SwiftUI
import UIKit

enum RotationPalette {
    static let canvas = UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.078, green: 0.075, blue: 0.071, alpha: 1)
            : UIColor(red: 0.965, green: 0.953, blue: 0.925, alpha: 1)
    }

    static let ink = UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.953, green: 0.937, blue: 0.910, alpha: 1)
            : UIColor(red: 0.110, green: 0.106, blue: 0.098, alpha: 1)
    }

    static let secondary = UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.694, green: 0.667, blue: 0.635, alpha: 1)
            : UIColor(red: 0.435, green: 0.416, blue: 0.392, alpha: 1)
    }

    static let tertiary = UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.486, green: 0.463, blue: 0.435, alpha: 1)
            : UIColor(red: 0.604, green: 0.580, blue: 0.549, alpha: 1)
    }

    static let hairline = UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.165, green: 0.157, blue: 0.149, alpha: 1)
            : UIColor(red: 0.894, green: 0.875, blue: 0.839, alpha: 1)
    }

    static let well = UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.122, green: 0.118, blue: 0.110, alpha: 1)
            : UIColor(red: 0.910, green: 0.894, blue: 0.863, alpha: 1)
    }
}

enum RotationColor {
    static let canvas = Color(uiColor: RotationPalette.canvas)
    static let ink = Color(uiColor: RotationPalette.ink)
    static let secondary = Color(uiColor: RotationPalette.secondary)
    static let tertiary = Color(uiColor: RotationPalette.tertiary)
    static let hairline = Color(uiColor: RotationPalette.hairline)
    static let well = Color(uiColor: RotationPalette.well)
}

enum RotationFont {
    static let display = Font.system(.largeTitle, design: .serif)
    static let title = Font.system(.title, design: .serif)
    static let headline = Font.system(.title2, design: .serif)
    static let section = Font.system(.title3, design: .serif)
    static let body = Font.body
    static let meta = Font.caption
}

enum RotationSpace {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 48
}

enum RotationRadius {
    static let hairline: CGFloat = 2
    static let small: CGFloat = 4
}

enum RotationImageRatio {
    static let clothing: CGFloat = 3.0 / 4.0
    static let editorial: CGFloat = 4.0 / 5.0
}

enum RotationTheme {
    static func applyChrome() {
        let navigation = UINavigationBarAppearance()
        navigation.configureWithOpaqueBackground()
        navigation.backgroundColor = RotationPalette.canvas
        navigation.shadowColor = .clear
        navigation.titleTextAttributes = [.foregroundColor: RotationPalette.ink]
        navigation.largeTitleTextAttributes = [.foregroundColor: RotationPalette.ink]

        let bar = UINavigationBar.appearance()
        bar.standardAppearance = navigation
        bar.scrollEdgeAppearance = navigation
        bar.compactAppearance = navigation
        bar.tintColor = RotationPalette.ink

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = RotationPalette.canvas
        tab.shadowColor = RotationPalette.hairline
        let tabBar = UITabBar.appearance()
        tabBar.standardAppearance = tab
        tabBar.scrollEdgeAppearance = tab
        tabBar.tintColor = RotationPalette.ink
        tabBar.unselectedItemTintColor = RotationPalette.secondary
    }
}
