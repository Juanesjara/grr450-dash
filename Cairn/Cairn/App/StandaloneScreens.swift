import SwiftUI

// ── Garage ──────────────────────────────────────────────────────────────────
struct GarageView: View {
    @EnvironmentObject var data: AppData
    @State private var showAdd = false
    @State private var editing: Vehicle?
    @State private var pendingDeleteIDs: [UUID]?

    private var activeOdometer: Double { data.vehicles.map(\.odometerKm).max() ?? 0 }

    var body: some View {
        NavigationStack {
            List {
                Section("Vehicles") {
                    ForEach(data.vehicles) { v in
                        Button { editing = v } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(v.name).foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(Int(v.odometerKm)) km").foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right")
                                        .font(.caption).foregroundStyle(.tertiary)
                                }
                                ComplianceLabel(kind: "Tecnomecánica", date: v.pucExpiry)
                                ComplianceLabel(kind: "SOAT", date: v.insuranceExpiry)
                            }
                        }
                    }
                }
                if !data.plan.isEmpty {
                    Section("Maintenance plan") {
                        ForEach(data.plan.sorted { $0.km < $1.km }) { s in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(s.name)
                                    Spacer()
                                    Text("≈ " + s.cost.formatted(.currency(code: "COP").precision(.fractionLength(0))))
                                        .foregroundStyle(.secondary)
                                }
                                Text(s.items.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                                if let done = s.done {
                                    Label("Done \(done.formatted(date: .abbreviated, time: .omitted))", systemImage: "checkmark.circle.fill")
                                        .font(DesignTokens.Typography.status).foregroundStyle(DesignTokens.Colour.success)
                                } else if s.id == data.nextService?.id {
                                    let left = s.km - activeOdometer
                                    Label(left > 0 ? "Next · \(Int(left)) km left" : "Due now (\(Int(-left)) km past)",
                                          systemImage: left > 100 ? "wrench.and.screwdriver" : "exclamationmark.triangle.fill")
                                        .font(DesignTokens.Typography.status)
                                        .foregroundStyle(left > 100 ? DesignTokens.Colour.accent : DesignTokens.Colour.warning)
                                }
                            }
                            .swipeActions {
                                Button(s.done == nil ? "Done" : "Undo") {
                                    if let i = data.plan.firstIndex(where: { $0.id == s.id }) {
                                        data.plan[i].done = data.plan[i].done == nil ? Date() : nil
                                    }
                                }
                                .tint(.green)
                            }
                        }
                    }
                }
                Section("Maintenance log") {
                    if data.maintenance.isEmpty {
                        Label("No maintenance logged yet — tap + after your first service.",
                              systemImage: "wrench.and.screwdriver")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(data.maintenance.sorted { $0.date > $1.date }) { m in
                        VStack(alignment: .leading) {
                            Text(m.item)
                            Text("\(Int(m.odometerKm)) km · \(m.date.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption).foregroundStyle(.secondary)
                            if let interval = m.intervalKm {
                                let due = m.odometerKm + interval
                                let overdue = activeOdometer >= due
                                Label(overdue ? "Service due (was \(Int(due)) km)" : "Next at \(Int(due)) km",
                                      systemImage: overdue ? "exclamationmark.triangle.fill" : "wrench.and.screwdriver")
                                    .font(DesignTokens.Typography.status)
                                    .foregroundStyle(overdue ? DesignTokens.Colour.warning : .secondary)
                            }
                            if !m.notes.isEmpty { Text(m.notes).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .onDelete { idx in
                        let sorted = data.maintenance.sorted { $0.date > $1.date }
                        pendingDeleteIDs = idx.map { sorted[$0].id }
                    }
                }
            }
            .navigationTitle("Garage")
            .toolbar {
                Button { showAdd = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Log maintenance")
            }
            .sheet(isPresented: $showAdd) { AddMaintenanceSheet() }
            .sheet(item: $editing) { v in VehicleEditSheet(vehicle: v) }
            .confirmationDialog("Delete maintenance entry?",
                                isPresented: Binding(
                                    get: { pendingDeleteIDs != nil },
                                    set: { if !$0 { pendingDeleteIDs = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let ids = pendingDeleteIDs {
                        data.maintenance.removeAll { ids.contains($0.id) }
                    }
                    pendingDeleteIDs = nil
                }
                Button("Cancel", role: .cancel) { pendingDeleteIDs = nil }
            } message: {
                Text("This maintenance entry will be permanently deleted.")
            }
        }
    }
}

struct ComplianceLabel: View {
    let kind: String
    let date: Date?
    var body: some View {
        if let date {
            let days = Calendar.current.dateComponents([.day], from: Date(), to: date).day ?? 0
            let urgent = days <= 14
            Label("\(kind): \(date.formatted(date: .abbreviated, time: .omitted))"
                  + (days < 0 ? " (expired)" : days <= 14 ? " (in \(days)d)" : ""),
                  systemImage: urgent ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(DesignTokens.Typography.status)
                .foregroundStyle(days < 0 ? DesignTokens.Colour.error
                                 : urgent ? DesignTokens.Colour.warning : .secondary)
        } else {
            // Untracked must not look identical to compliant (audit P2-5).
            Text("\(kind): not set")
                .font(DesignTokens.Typography.status).foregroundStyle(.secondary)
        }
    }
}

struct VehicleEditSheet: View {
    @EnvironmentObject var data: AppData
    @Environment(\.dismiss) private var dismiss
    @State var vehicle: Vehicle
    @State private var odo: String
    @State private var hasPUC: Bool
    @State private var hasIns: Bool

    init(vehicle: Vehicle) {
        _vehicle = State(initialValue: vehicle)
        _odo = State(initialValue: String(Int(vehicle.odometerKm)))
        _hasPUC = State(initialValue: vehicle.pucExpiry != nil)
        _hasIns = State(initialValue: vehicle.insuranceExpiry != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $vehicle.name)
                TextField("Odometer (km)", text: $odo).keyboardType(.numberPad)
                Toggle("Track Tecnomecánica", isOn: $hasPUC)
                if hasPUC {
                    DatePicker("Tecnomecánica expires", selection: Binding(
                        get: { vehicle.pucExpiry ?? Date() },
                        set: { vehicle.pucExpiry = $0 }), displayedComponents: .date)
                    Text("First one 2 years after the bike's registration, then every year.")
                        .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                }
                Toggle("Track SOAT", isOn: $hasIns)
                if hasIns {
                    DatePicker("SOAT expires", selection: Binding(
                        get: { vehicle.insuranceExpiry ?? Date() },
                        set: { vehicle.insuranceExpiry = $0 }), displayedComponents: .date)
                    Text("Renews every year; the date is on your SOAT.")
                        .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(vehicle.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let parsed = NumberParsing.nonNegativeDouble(odo) {
                            vehicle.odometerKm = parsed
                        }
                        if !hasPUC { vehicle.pucExpiry = nil }
                        if !hasIns { vehicle.insuranceExpiry = nil }
                        data.updateVehicle(vehicle)
                        ReminderService.shared.reschedule(vehicles: data.vehicles)
                        dismiss()
                    }.disabled(NumberParsing.nonNegativeDouble(odo) == nil)
                }
            }
        }
    }
}

struct AddMaintenanceSheet: View {
    @EnvironmentObject var data: AppData
    @Environment(\.dismiss) private var dismiss
    @State private var item = "Chain lube"
    @State private var odo = ""
    @State private var notes = ""
    @State private var hasInterval = false
    @State private var interval = "5000"
    @FocusState private var odoFocused: Bool

    private var parsedOdo: Double? { NumberParsing.nonNegativeDouble(odo) }
    private var parsedInterval: Double? { hasInterval ? NumberParsing.positiveDouble(interval) : 0 }
    private var isValid: Bool { parsedOdo != nil && (!hasInterval || parsedInterval != nil) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Item (e.g. Oil change)", text: $item)
                TextField("Odometer (km)", text: $odo).keyboardType(.numberPad).focused($odoFocused)
                if !odo.isEmpty && parsedOdo == nil {
                    Label("Enter a valid odometer reading.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(DesignTokens.Colour.error).font(DesignTokens.Typography.status)
                }
                TextField("Notes", text: $notes)
                Toggle("Repeat at interval", isOn: $hasInterval)
                if hasInterval {
                    TextField("Interval (km)", text: $interval).keyboardType(.numberPad)
                    if parsedInterval == nil {
                        Label("Interval must be greater than 0.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(DesignTokens.Colour.error).font(DesignTokens.Typography.status)
                    }
                }
            }
            .navigationTitle("Log maintenance")
            .interactiveDismissDisabled(!odo.isEmpty)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let parsedOdo else { return }
                        data.maintenance.append(MaintenanceLog(
                            item: item, odometerKm: parsedOdo, notes: notes,
                            intervalKm: hasInterval ? parsedInterval : nil))
                        dismiss()
                    }.disabled(item.isEmpty || !isValid)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { odoFocused = false }
                }
            }
        }
    }
}

// ── Fuel ────────────────────────────────────────────────────────────────────
struct FuelView: View {
    @EnvironmentObject var data: AppData
    @State private var showAdd = false
    @State private var pendingDeleteIDs: [UUID]?

    var body: some View {
        NavigationStack {
            List {
                if let latest = data.mileages().first {
                    Section("Latest mileage") {
                        Text(String(format: "%.1f km/l", latest.kmPerL)).font(.title2.bold())
                    }
                }
                Section("Fill-ups") {
                    if data.fuel.isEmpty {
                        Label("No fill-ups yet — tap + after your next fill-up.", systemImage: "fuelpump")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(data.fuel.sorted { $0.date > $1.date }) { f in
                        HStack {
                            VStack(alignment: .leading) {
                                // Km ridden on the tank this fill-up ended; liters only when known.
                                let previous = data.fuel.filter { $0.odometerKm < f.odometerKm }.map(\.odometerKm).max()
                                Text([previous.map { "+\(Int(f.odometerKm - $0)) km" } ?? "First fill-up",
                                      f.liters > 0 ? String(format: "%.2f L", f.liters) : nil]
                                    .compactMap { $0 }.joined(separator: " · "))
                                Text("\(Int(f.odometerKm)) km · \(f.date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(f.cost.formatted(.currency(code: "COP"))).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { idx in
                        let sorted = data.fuel.sorted { $0.date > $1.date }
                        pendingDeleteIDs = idx.map { sorted[$0].id }
                    }
                }
            }
            .navigationTitle("Fuel")
            .toolbar {
                Button { showAdd = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add fill-up")
            }
            .sheet(isPresented: $showAdd) { AddFuelSheet() }
            .confirmationDialog("Delete fill-up?",
                                isPresented: Binding(
                                    get: { pendingDeleteIDs != nil },
                                    set: { if !$0 { pendingDeleteIDs = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let ids = pendingDeleteIDs {
                        data.fuel.removeAll { ids.contains($0.id) }
                    }
                    pendingDeleteIDs = nil
                }
                Button("Cancel", role: .cancel) { pendingDeleteIDs = nil }
            } message: {
                Text("This fill-up will be permanently deleted. Mileage history will be recalculated.")
            }
        }
    }
}

struct AddFuelSheet: View {
    @EnvironmentObject var data: AppData
    @Environment(\.dismiss) private var dismiss
    @State private var liters = ""
    @State private var cost = ""
    @State private var odo = ""
    @FocusState private var litersFocused: Bool

    private var parsedLiters: Double? { NumberParsing.positiveDouble(liters) }
    private var parsedCost: Double? { NumberParsing.positiveDouble(cost) }
    private var parsedOdo: Double? { NumberParsing.nonNegativeDouble(odo) }
    private var isValid: Bool { parsedLiters != nil && parsedCost != nil && parsedOdo != nil }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Litres", text: $liters).keyboardType(.decimalPad).focused($litersFocused)
                TextField("Cost (₹)", text: $cost).keyboardType(.decimalPad)
                TextField("Odometer (km)", text: $odo).keyboardType(.numberPad)
                if !isValid && (!liters.isEmpty || !cost.isEmpty || !odo.isEmpty) {
                    Label("Enter litres and cost above 0, and a valid odometer reading.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(DesignTokens.Colour.error).font(DesignTokens.Typography.status)
                }
            }
            .navigationTitle("Add fill-up")
            .interactiveDismissDisabled(!liters.isEmpty)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let parsedLiters, let parsedCost, let parsedOdo else { return }
                        data.fuel.append(FuelEntry(liters: parsedLiters,
                                                   cost: parsedCost,
                                                   odometerKm: parsedOdo))
                        dismiss()
                    }.disabled(!isValid)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { litersFocused = false }
                }
            }
        }
    }
}

// ── Rides ───────────────────────────────────────────────────────────────────
struct RidesView: View {
    @EnvironmentObject var data: AppData
    var body: some View {
        NavigationStack {
            List {
                if data.rides.isEmpty {
                    Label("No rides recorded yet — rides save themselves while the phone is connected to the dash.",
                          systemImage: "map")
                        .foregroundStyle(.secondary)
                }
                ForEach(data.rides.sorted { $0.date > $1.date }) { r in
                    VStack(alignment: .leading) {
                        Text(String(format: "%.1f km · %.0f min", r.distanceKm, r.durationMin))
                        Text(r.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Rides")
        }
    }
}

// ── Settings ────────────────────────────────────────────────────────────────
struct SettingsView: View {
    @EnvironmentObject var data: AppData
    @AppStorage("appAppearance") private var appearanceRaw = AppAppearance.system.rawValue
    @State private var googleKey = ""
    @State private var hasGoogleKey = GooglePlacesSearch.apiKey != nil
    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $appearanceRaw) {
                        ForEach(AppAppearance.allCases, id: \.self) { appearance in
                            Text(appearance.displayName).tag(appearance.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .tint(DesignTokens.Colour.accent)
                    Text("System follows your iPhone's Dark Mode setting. Dark is easier on the eyes (and battery) on night rides.")
                        .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                }
                Section("Reminders") {
                    Button("Enable expiry reminders") {
                        ReminderService.shared.requestAuthorization()
                        ReminderService.shared.reschedule(vehicles: data.vehicles)
                    }
                    Text("Get notified 7 days before the SOAT or Tecnomecánica expires (set the dates per vehicle in Garage).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Google search") {
                    if hasGoogleKey {
                        Label("Key saved", systemImage: "checkmark.circle.fill")
                        Button("Remove key", role: .destructive) {
                            GooglePlacesSearch.setAPIKey(nil); hasGoogleKey = false
                        }
                    } else {
                        SecureField("Places API key", text: $googleKey)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Save key") {
                            GooglePlacesSearch.setAPIKey(googleKey.trimmingCharacters(in: .whitespacesAndNewlines))
                            googleKey = ""; hasGoogleKey = GooglePlacesSearch.apiKey != nil
                        }
                        .disabled(googleKey.isEmpty)
                    }
                    Text("Adds Google Maps places to Navigate search. Stored in this iPhone's Keychain only.")
                        .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                }
                Section("About") {
                    LabeledContent("App", value: "juanesjarar")
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                    LabeledContent("Dash", value: "RE Tripper (Himalayan/Guerrilla 450)")
                }
                Section("Connectivity (free Apple team)") {
                    Text("Control plane uses unicast to 192.168.1.1:2000. Auto Wi-Fi join and "
                         + "broadcast need the paid Apple Developer Program (Hotspot + Multicast entitlements).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Diagnostics") {
                    NavigationLink("Logs & stream diagnostics") { LogsView() }
                    NavigationLink("Background keep-alive test") { KeepAliveView() }
                    Text("Developer tools: protocol log, stream counters, test pattern, and the screen-off survival test.")
                        .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }
}
