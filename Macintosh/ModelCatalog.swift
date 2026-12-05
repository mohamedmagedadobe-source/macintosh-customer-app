import Foundation

// MARK: - Full model catalog — iPhone / iPad / Mac
// Source: Apple public model line-up. The app CANNOT auto-read the exact model
// on iOS (no public API for model identifier / serial) — the employee or the
// customer picks it here, or types the serial / model number manually.
// On macOS the DiagnosticsReader fills modelIdentifier from system_profiler
// and this catalog is used to match it to a friendly name.

enum ModelCatalog {
    static let iPhones: [DeviceModel] = [
        .init(id: "iphone-8", family: .iPhone, name: "iPhone 8", chip: "A11 Bionic", year: 2017),
        .init(id: "iphone-8-plus", family: .iPhone, name: "iPhone 8 Plus", chip: "A11 Bionic", year: 2017),
        .init(id: "iphone-x", family: .iPhone, name: "iPhone X", chip: "A11 Bionic", year: 2017),
        .init(id: "iphone-xr", family: .iPhone, name: "iPhone XR", chip: "A12 Bionic", year: 2018),
        .init(id: "iphone-xs", family: .iPhone, name: "iPhone XS", chip: "A12 Bionic", year: 2018),
        .init(id: "iphone-xs-max", family: .iPhone, name: "iPhone XS Max", chip: "A12 Bionic", year: 2018),
        .init(id: "iphone-11", family: .iPhone, name: "iPhone 11", chip: "A13 Bionic", year: 2019),
        .init(id: "iphone-11-pro", family: .iPhone, name: "iPhone 11 Pro", chip: "A13 Bionic", year: 2019),
        .init(id: "iphone-11-pro-max", family: .iPhone, name: "iPhone 11 Pro Max", chip: "A13 Bionic", year: 2019),
        .init(id: "iphone-se-2", family: .iPhone, name: "iPhone SE (2nd generation)", chip: "A13 Bionic", year: 2020),
        .init(id: "iphone-12-mini", family: .iPhone, name: "iPhone 12 mini", chip: "A14 Bionic", year: 2020),
        .init(id: "iphone-12", family: .iPhone, name: "iPhone 12", chip: "A14 Bionic", year: 2020),
        .init(id: "iphone-12-pro", family: .iPhone, name: "iPhone 12 Pro", chip: "A14 Bionic", year: 2020),
        .init(id: "iphone-12-pro-max", family: .iPhone, name: "iPhone 12 Pro Max", chip: "A14 Bionic", year: 2020),
        .init(id: "iphone-13-mini", family: .iPhone, name: "iPhone 13 mini", chip: "A15 Bionic", year: 2021),
        .init(id: "iphone-13", family: .iPhone, name: "iPhone 13", chip: "A15 Bionic", year: 2021),
        .init(id: "iphone-13-pro", family: .iPhone, name: "iPhone 13 Pro", chip: "A15 Bionic", year: 2021),
        .init(id: "iphone-13-pro-max", family: .iPhone, name: "iPhone 13 Pro Max", chip: "A15 Bionic", year: 2021),
        .init(id: "iphone-se-3", family: .iPhone, name: "iPhone SE (3rd generation)", chip: "A15 Bionic", year: 2022),
        .init(id: "iphone-14", family: .iPhone, name: "iPhone 14", chip: "A15 Bionic", year: 2022),
        .init(id: "iphone-14-plus", family: .iPhone, name: "iPhone 14 Plus", chip: "A15 Bionic", year: 2022),
        .init(id: "iphone-14-pro", family: .iPhone, name: "iPhone 14 Pro", chip: "A16 Bionic", year: 2022),
        .init(id: "iphone-14-pro-max", family: .iPhone, name: "iPhone 14 Pro Max", chip: "A16 Bionic", year: 2022),
        .init(id: "iphone-15", family: .iPhone, name: "iPhone 15", chip: "A16 Bionic", year: 2023),
        .init(id: "iphone-15-plus", family: .iPhone, name: "iPhone 15 Plus", chip: "A16 Bionic", year: 2023),
        .init(id: "iphone-15-pro", family: .iPhone, name: "iPhone 15 Pro", chip: "A17 Pro", year: 2023),
        .init(id: "iphone-15-pro-max", family: .iPhone, name: "iPhone 15 Pro Max", chip: "A17 Pro", year: 2023),
        .init(id: "iphone-16", family: .iPhone, name: "iPhone 16", chip: "A18", year: 2024),
        .init(id: "iphone-16-plus", family: .iPhone, name: "iPhone 16 Plus", chip: "A18", year: 2024),
        .init(id: "iphone-16-pro", family: .iPhone, name: "iPhone 16 Pro", chip: "A18 Pro", year: 2024),
        .init(id: "iphone-16-pro-max", family: .iPhone, name: "iPhone 16 Pro Max", chip: "A18 Pro", year: 2024),
        .init(id: "iphone-16e", family: .iPhone, name: "iPhone 16e", chip: "A18", year: 2025),
        .init(id: "iphone-17", family: .iPhone, name: "iPhone 17", chip: "A19", year: 2025),
        .init(id: "iphone-17-air", family: .iPhone, name: "iPhone Air", chip: "A19 Pro", year: 2025),
        .init(id: "iphone-17-pro", family: .iPhone, name: "iPhone 17 Pro", chip: "A19 Pro", year: 2025),
        .init(id: "iphone-17-pro-max", family: .iPhone, name: "iPhone 17 Pro Max", chip: "A19 Pro", year: 2025),
    ]

    static let iPads: [DeviceModel] = [
        .init(id: "ipad-9", family: .iPad, name: "iPad (9th generation)", chip: "A13 Bionic", year: 2021),
        .init(id: "ipad-10", family: .iPad, name: "iPad (10th generation)", chip: "A14 Bionic", year: 2022),
        .init(id: "ipad-11", family: .iPad, name: "iPad (11th generation)", chip: "A16", year: 2025),
        .init(id: "ipad-air-3", family: .iPad, name: "iPad Air (3rd generation)", chip: "A12 Bionic", year: 2019),
        .init(id: "ipad-air-4", family: .iPad, name: "iPad Air (4th generation)", chip: "A14 Bionic", year: 2020),
        .init(id: "ipad-air-5", family: .iPad, name: "iPad Air (5th generation)", chip: "M1", year: 2022),
        .init(id: "ipad-air-m2-11", family: .iPad, name: "iPad Air 11-inch (M2)", chip: "M2", year: 2024),
        .init(id: "ipad-air-m2-13", family: .iPad, name: "iPad Air 13-inch (M2)", chip: "M2", year: 2024),
        .init(id: "ipad-air-m3-11", family: .iPad, name: "iPad Air 11-inch (M3)", chip: "M3", year: 2025),
        .init(id: "ipad-air-m3-13", family: .iPad, name: "iPad Air 13-inch (M3)", chip: "M3", year: 2025),
        .init(id: "ipad-pro-11-1", family: .iPad, name: "iPad Pro 11-inch (1st generation)", chip: "A12X Bionic", year: 2018),
        .init(id: "ipad-pro-11-2", family: .iPad, name: "iPad Pro 11-inch (2nd generation)", chip: "A12Z Bionic", year: 2020),
        .init(id: "ipad-pro-11-3", family: .iPad, name: "iPad Pro 11-inch (3rd generation)", chip: "M1", year: 2021),
        .init(id: "ipad-pro-11-4", family: .iPad, name: "iPad Pro 11-inch (4th generation)", chip: "M2", year: 2022),
        .init(id: "ipad-pro-11-m4", family: .iPad, name: "iPad Pro 11-inch (M4)", chip: "M4", year: 2024),
        .init(id: "ipad-pro-129-3", family: .iPad, name: "iPad Pro 12.9-inch (3rd generation)", chip: "A12X Bionic", year: 2018),
        .init(id: "ipad-pro-129-4", family: .iPad, name: "iPad Pro 12.9-inch (4th generation)", chip: "A12Z Bionic", year: 2020),
        .init(id: "ipad-pro-129-5", family: .iPad, name: "iPad Pro 12.9-inch (5th generation)", chip: "M1", year: 2021),
        .init(id: "ipad-pro-129-6", family: .iPad, name: "iPad Pro 12.9-inch (6th generation)", chip: "M2", year: 2022),
        .init(id: "ipad-pro-13-m4", family: .iPad, name: "iPad Pro 13-inch (M4)", chip: "M4", year: 2024),
        .init(id: "ipad-mini-5", family: .iPad, name: "iPad mini (5th generation)", chip: "A12 Bionic", year: 2019),
        .init(id: "ipad-mini-6", family: .iPad, name: "iPad mini (6th generation)", chip: "A15 Bionic", year: 2021),
        .init(id: "ipad-mini-7", family: .iPad, name: "iPad mini (A17 Pro)", chip: "A17 Pro", year: 2024),
    ]

    static let macs: [DeviceModel] = [
        .init(id: "mba-m1", family: .mac, name: "MacBook Air 13-inch (M1)", chip: "M1", year: 2020),
        .init(id: "mba-m2-13", family: .mac, name: "MacBook Air 13-inch (M2)", chip: "M2", year: 2022),
        .init(id: "mba-m2-15", family: .mac, name: "MacBook Air 15-inch (M2)", chip: "M2", year: 2023),
        .init(id: "mba-m3-13", family: .mac, name: "MacBook Air 13-inch (M3)", chip: "M3", year: 2024),
        .init(id: "mba-m3-15", family: .mac, name: "MacBook Air 15-inch (M3)", chip: "M3", year: 2024),
        .init(id: "mba-m4-13", family: .mac, name: "MacBook Air 13-inch (M4)", chip: "M4", year: 2025),
        .init(id: "mba-m4-15", family: .mac, name: "MacBook Air 15-inch (M4)", chip: "M4", year: 2025),
        .init(id: "mbp-13-m1", family: .mac, name: "MacBook Pro 13-inch (M1)", chip: "M1", year: 2020),
        .init(id: "mbp-13-m2", family: .mac, name: "MacBook Pro 13-inch (M2)", chip: "M2", year: 2022),
        .init(id: "mbp-14-m1pro", family: .mac, name: "MacBook Pro 14-inch (M1 Pro / M1 Max)", chip: "M1 Pro / M1 Max", year: 2021),
        .init(id: "mbp-16-m1pro", family: .mac, name: "MacBook Pro 16-inch (M1 Pro / M1 Max)", chip: "M1 Pro / M1 Max", year: 2021),
        .init(id: "mbp-14-m2pro", family: .mac, name: "MacBook Pro 14-inch (M2 Pro / M2 Max)", chip: "M2 Pro / M2 Max", year: 2023),
        .init(id: "mbp-16-m2pro", family: .mac, name: "MacBook Pro 16-inch (M2 Pro / M2 Max)", chip: "M2 Pro / M2 Max", year: 2023),
        .init(id: "mbp-14-m3", family: .mac, name: "MacBook Pro 14-inch (M3 / M3 Pro / M3 Max)", chip: "M3 family", year: 2023),
        .init(id: "mbp-16-m3", family: .mac, name: "MacBook Pro 16-inch (M3 Pro / M3 Max)", chip: "M3 Pro / M3 Max", year: 2023),
        .init(id: "mbp-14-m4", family: .mac, name: "MacBook Pro 14-inch (M4 / M4 Pro / M4 Max)", chip: "M4 family", year: 2024),
        .init(id: "mbp-16-m4", family: .mac, name: "MacBook Pro 16-inch (M4 Pro / M4 Max)", chip: "M4 Pro / M4 Max", year: 2024),
        .init(id: "mbp-14-m5", family: .mac, name: "MacBook Pro 14-inch (M5)", chip: "M5", year: 2025),
        .init(id: "imac-m1", family: .mac, name: "iMac 24-inch (M1)", chip: "M1", year: 2021),
        .init(id: "imac-m3", family: .mac, name: "iMac 24-inch (M3)", chip: "M3", year: 2023),
        .init(id: "imac-m4", family: .mac, name: "iMac 24-inch (M4)", chip: "M4", year: 2024),
        .init(id: "mac-mini-m1", family: .mac, name: "Mac mini (M1)", chip: "M1", year: 2020),
        .init(id: "mac-mini-m2", family: .mac, name: "Mac mini (M2 / M2 Pro)", chip: "M2 / M2 Pro", year: 2023),
        .init(id: "mac-mini-m4", family: .mac, name: "Mac mini (M4 / M4 Pro)", chip: "M4 / M4 Pro", year: 2024),
        .init(id: "mac-studio-m1", family: .mac, name: "Mac Studio (M1 Max / M1 Ultra)", chip: "M1 Max / M1 Ultra", year: 2022),
        .init(id: "mac-studio-m2", family: .mac, name: "Mac Studio (M2 Max / M2 Ultra)", chip: "M2 Max / M2 Ultra", year: 2023),
        .init(id: "mac-studio-m3u", family: .mac, name: "Mac Studio (M3 Ultra)", chip: "M3 Ultra", year: 2025),
        .init(id: "mac-studio-m4m", family: .mac, name: "Mac Studio (M4 Max)", chip: "M4 Max", year: 2025),
        .init(id: "mac-pro-m2u", family: .mac, name: "Mac Pro (M2 Ultra)", chip: "M2 Ultra", year: 2023),
    ]

    static func models(for family: DeviceFamily) -> [DeviceModel] {
        switch family {
        case .iPhone: return iPhones
        case .iPad: return iPads
        case .mac: return macs
        }
    }

    static var all: [DeviceModel] { iPhones + iPads + macs }

    /// Match a macOS model identifier such as "MacBookPro18,3" to a friendly name.
    /// This is a best-effort prefix map — the employee can always correct it.
    static func matchMacIdentifier(_ identifier: String) -> DeviceModel? {
        let map: [(prefix: String, id: String)] = [
            ("MacBookAir10,1", "mba-m1"), ("MacBookAir9,1", "mba-m1"),
            ("MacBookAir11", "mba-m2-13"), ("Mac14,2", "mba-m2-13"),
            ("Mac14,15", "mba-m2-15"), ("Mac15,3", "mba-m3-13"),
            ("MacBookPro17,1", "mbp-13-m1"), ("MacBookPro18,1", "mbp-16-m1pro"),
            ("MacBookPro18,3", "mbp-14-m1pro"), ("MacBookPro18,4", "mbp-14-m1pro"),
            ("Mac14,9", "mbp-14-m2pro"), ("Mac14,5", "mbp-16-m2pro"),
            ("Mac15,6", "mbp-14-m3"), ("Mac15,10", "mbp-16-m3"),
            ("Mac16,1", "mbp-14-m4"), ("Mac16,5", "mbp-16-m4"),
            ("iMac21,1", "imac-m1"), ("iMac21,2", "imac-m1"),
            ("MacMini9,1", "mac-mini-m1"), ("Mac14,3", "mac-mini-m2"),
            ("Mac16,10", "mac-mini-m4"), ("Mac13,1", "mac-studio-m1"),
            ("Mac13,2", "mac-studio-m1"), ("Mac14,13", "mac-studio-m2"),
            ("Mac14,14", "mac-studio-m2"), ("Mac15,14", "mac-studio-m3u"),
            ("Mac16,11", "mac-studio-m4m"), ("Mac14,8", "mac-pro-m2u"),
        ]
        for entry in map where identifier.hasPrefix(entry.prefix) {
            return macs.first { $0.id == entry.id }
        }
        return nil
    }
}
