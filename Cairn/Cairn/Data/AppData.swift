import Foundation
import Security
import UIKit

// ── Standalone-feature models (OpenDash parity, no bike dependency) ──────────
struct Vehicle: Codable, Identifiable {
    var id = UUID()
    var name: String
    var odometerKm: Double = 0
    var pucExpiry: Date? = nil
    var insuranceExpiry: Date? = nil
}

struct MaintenanceLog: Codable, Identifiable {
    var id = UUID()
    var item: String
    var odometerKm: Double
    var date: Date = Date()
    var notes: String = ""
    var intervalKm: Double? = nil      // if set, next service due at odometerKm + intervalKm
}

struct FuelEntry: Codable, Identifiable {
    var id = UUID()
    var date: Date = Date()
    var liters: Double
    var cost: Double
    var odometerKm: Double
}

/// A service from the dealer's plan (km, what it includes, approximate price); `done` once it was made.
struct PlannedService: Codable, Identifiable {
    var id = UUID()
    var km: Double
    var name: String
    var items: [String]
    var cost: Double
    var done: Date? = nil
}

struct Ride: Codable, Identifiable {
    var id = UUID()
    var date: Date = Date()
    var distanceKm: Double
    var durationMin: Double
}

enum ExpenseCategory: String, Codable, CaseIterable, Identifiable {
    case fuel, repairs, accessories, gear, food, stays, transport, other
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .fuel: return "fuelpump"
        case .repairs: return "wrench.and.screwdriver"
        case .accessories: return "bag"
        case .gear: return "helmet"            // falls back to a generic glyph if unavailable
        case .food: return "fork.knife"
        case .stays: return "bed.double"
        case .transport: return "car"
        case .other: return "ellipsis.circle"
        }
    }
}

struct Expense: Codable, Identifiable {
    var id = UUID()
    var date: Date = Date()
    var category: ExpenseCategory
    var amount: Double
    var note: String = ""
}

/// Local-first store: JSON in Documents, shared in the Files app (and over USB) so it can be
/// read or filled from outside; reloaded each time the app comes back. Reinstalling on top
/// keeps Documents; a copy in the Keychain also survives deleting the app.
final class AppData: ObservableObject {
    @Published var vehicles: [Vehicle] { didSet { save() } }
    @Published var maintenance: [MaintenanceLog] { didSet { save() } }
    @Published var fuel: [FuelEntry] { didSet { save() } }
    @Published var rides: [Ride] { didSet { save() } }
    @Published var expenses: [Expense] { didSet { save() } }
    @Published var plan: [PlannedService] { didSet { save() } }

    private struct Container: Codable {
        var vehicles: [Vehicle] = []
        var maintenance: [MaintenanceLog] = []
        var fuel: [FuelEntry] = []
        var rides: [Ride] = []
        var expenses: [Expense] = []
        var plan: [PlannedService]? = nil   // optional: files written before it existed still decode
    }

    private static var url: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("appdata.json")
    }

    init() {
        let c = Self.loadContainer()
        vehicles = c.vehicles
        maintenance = c.maintenance
        fuel = c.fuel
        rides = c.rides
        expenses = c.expenses
        plan = c.plan ?? []
        if vehicles.isEmpty {
            vehicles = [Vehicle(name: "Himalayan 450"), Vehicle(name: "Guerrilla 450")]
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.reload() }
    }

    /// Picks up edits made to the file while the app was away.
    private func reload() {
        guard let data = try? Data(contentsOf: Self.url),
              let c = try? JSONDecoder().decode(Container.self, from: data) else { return }
        vehicles = c.vehicles; maintenance = c.maintenance; fuel = c.fuel; rides = c.rides; expenses = c.expenses; plan = c.plan ?? []
        ReminderService.shared.reschedule(vehicles: vehicles)   // dates edited outside the app
    }

    /// GPS distance while riding. A ride last updated under 10 min ago continues
    /// (the dash Wi-Fi drops now and then); otherwise a new one starts.
    func logRide(addingKm km: Double, at now: Date = Date()) {
        Self.logRide(&rides, addingKm: km, at: now)
        // The bike being ridden: the one with the most km (the others stay as they are).
        if let i = vehicles.indices.max(by: { vehicles[$0].odometerKm < vehicles[$1].odometerKm }) {
            vehicles[i].odometerKm += km
            // One heads-up when the next service is 100 km away (outside its km the warranty is lost).
            let odo = vehicles[i].odometerKm
            if let next = nextService, odo >= next.km - 100, odo - km < next.km - 100 {
                ReminderService.shared.notify(title: "\(next.name) in \(Int(next.km - odo)) km",
                                              body: next.items.joined(separator: ", "))
            }
        }
    }

    /// The first service of the plan not done yet.
    var nextService: PlannedService? { plan.filter { $0.done == nil }.min { $0.km < $1.km } }

    static func logRide(_ rides: inout [Ride], addingKm km: Double, at now: Date) {
        if let i = rides.indices.last, now.timeIntervalSince(rides[i].date) / 60 - rides[i].durationMin < 10 {
            rides[i].distanceKm += km
            rides[i].durationMin = now.timeIntervalSince(rides[i].date) / 60
        } else {
            rides.append(Ride(date: now, distanceKm: km, durationMin: 0))
        }
    }

    // ── Helpers ────────────────────────────────────────────────────────────
    func updateVehicle(_ v: Vehicle) {
        if let i = vehicles.firstIndex(where: { $0.id == v.id }) { vehicles[i] = v }
    }

    /// Mileage (km/l) between consecutive fill-ups, latest first.
    func mileages() -> [(date: Date, kmPerL: Double)] {
        let sorted = fuel.sorted { $0.odometerKm < $1.odometerKm }
        var out: [(Date, Double)] = []
        guard sorted.count > 1 else { return [] }
        for i in 1..<sorted.count {
            let dist = sorted[i].odometerKm - sorted[i - 1].odometerKm
            if dist > 0, sorted[i].liters > 0 { out.append((sorted[i].date, dist / sorted[i].liters)) }
        }
        return out.reversed()
    }

    /// Expenses, optionally limited to the current calendar month.
    func expenseList(thisMonthOnly: Bool) -> [Expense] {
        guard thisMonthOnly else { return expenses.sorted { $0.date > $1.date } }
        let cal = Calendar.current
        return expenses
            .filter { cal.isDate($0.date, equalTo: Date(), toGranularity: .month) }
            .sorted { $0.date > $1.date }
    }

    func expenseTotal(thisMonthOnly: Bool) -> Double {
        expenseList(thisMonthOnly: thisMonthOnly).reduce(0) { $0 + $1.amount }
    }

    func expenseByCategory(thisMonthOnly: Bool) -> [(ExpenseCategory, Double)] {
        let list = expenseList(thisMonthOnly: thisMonthOnly)
        return ExpenseCategory.allCases.compactMap { cat in
            let total = list.filter { $0.category == cat }.reduce(0) { $0 + $1.amount }
            return total > 0 ? (cat, total) : nil
        }
    }

    private func save() {
        let c = Container(vehicles: vehicles, maintenance: maintenance, fuel: fuel, rides: rides, expenses: expenses, plan: plan)
        guard let data = try? JSONEncoder().encode(c) else { return }
        try? data.write(to: Self.url, options: .atomic)
        Self.backUp(data)
    }

    private static func loadContainer() -> Container {
        for data in [try? Data(contentsOf: url), backup()].compactMap({ $0 }) {
            if let c = try? JSONDecoder().decode(Container.self, from: data) { return c }
        }
        return Container()
    }

    // ── Keychain copy (kept when the app is deleted) ─────────────────────────
    private static let keychainItem: [CFString: Any] = [kSecClass: kSecClassGenericPassword,
                                                        kSecAttrService: "app-data"]

    private static func backUp(_ data: Data) {
        let update: [CFString: Any] = [kSecValueData: data]
        if SecItemUpdate(keychainItem as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var item = keychainItem
            item[kSecValueData] = data
            item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly   // rides save with the phone locked
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    private static func backup() -> Data? {
        var query = keychainItem
        query[kSecReturnData] = true
        var result: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess ? result as? Data : nil
    }
}
