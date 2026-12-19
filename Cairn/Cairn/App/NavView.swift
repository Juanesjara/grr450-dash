import SwiftUI
import MapKit
import CoreLocation

/// Navigation UI with a parked/riding split (audit P0-3):
/// - Parked: search, pick a result, preview the route, confirm to start.
/// - Riding (`isNavigating`): giant glanceable guidance + ≥60 pt Stop behind a
///   confirmation dialog. Search/voice settings are unreachable while moving.
struct NavView: View {
    @EnvironmentObject var controller: DashController
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var searchedOnce = false
    @State private var searchError: String?
    @State private var pendingItem: MKMapItem?
    @State private var confirmStop = false

    var body: some View {
        NavigationStack {
            Group {
                if controller.nav.isNavigating {
                    ridingView
                } else {
                    parkedView
                }
            }
            .navigationTitle("Navigate")
        }
    }

    // ── Parked: search → preview → confirm ──────────────────────────────────
    private var parkedView: some View {
        Form {
            if let e = controller.navError {
                Section {
                    Label(e, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(DesignTokens.Colour.error).font(DesignTokens.Typography.status)
                }
            }

            if let item = pendingItem {
                Section("Route preview") {
                    Text(item.name ?? "Destination").font(.headline)
                    if let whereText = item.placemark.title {
                        Text(whereText).font(.caption).foregroundStyle(.secondary)
                    }
                    if let from = controller.location.location?.coordinate {
                        let d = CLLocation(latitude: item.placemark.coordinate.latitude,
                                           longitude: item.placemark.coordinate.longitude)
                            .distance(from: CLLocation(latitude: from.latitude, longitude: from.longitude))
                        LabeledContent("Distance (straight-line)", value: dist(Int(d)))
                    }
                    Button("Start guidance") {
                        start(item)
                    }
                    .font(.headline)
                    Button("Back", role: .cancel) { pendingItem = nil }
                }
            }

            Section("Destination") {
                HStack {
                    TextField("Search a place in Colombia", text: $query)
                        .onSubmit { search() }
                        .accessibilityLabel("Search destination")
                    Button("Search") { search() }.disabled(query.isEmpty)
                }
                if searching {
                    Label("Searching…", systemImage: "magnifyingglass")
                        .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                } else if let searchError {
                    Label(searchError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(DesignTokens.Colour.error).font(DesignTokens.Typography.status)
                } else if searchedOnce && results.isEmpty {
                    Label("No places found — try a nearby town name.", systemImage: "magnifyingglass")
                        .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                }
                ForEach(results, id: \.self) { item in
                    Button {
                        pendingItem = item
                    } label: {
                        VStack(alignment: .leading) {
                            Text(item.name ?? "Destination")
                            if let t = item.placemark.title {
                                Text(t).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityLabel("Preview route to \(item.name ?? "destination")")
                }
            }

            Section("Navigation preferences") {
                Picker("Voice", selection: voiceBinding) {
                    ForEach(VoiceManager.Mode.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }.pickerStyle(.segmented)
                .accessibilityLabel("Voice guidance mode")
            }

            Section {
                Text("Guidance shows on the dash when connected (auto-projects in navigation mode). "
                     + "The bike joystick zooms the dash map.")
                    .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
            }
        }
    }

    // ── Riding: glanceable only ─────────────────────────────────────────────
    private var ridingView: some View {
        VStack(spacing: DesignTokens.Spacing.large) {
            Text(controller.nav.instruction.isEmpty ? "Follow the route" : controller.nav.instruction)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .accessibilityLabel("Next instruction: \(controller.nav.instruction)")

            VStack(spacing: DesignTokens.Spacing.tight) {
                Text(dist(controller.nav.distanceToTurnM))
                    .font(.title2.bold())
                Text("then \(dist(controller.nav.remainingM)) to go · ETA \(prettyEta(controller.nav.etaHHMM))")
                    .font(.title3).foregroundStyle(.secondary)
            }

            if let e = controller.navError {
                Label(e, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(DesignTokens.Colour.error).font(DesignTokens.Typography.status)
            }

            Spacer()

            Button(role: .destructive) { confirmStop = true } label: {
                Text("Stop navigation")
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Stop navigation")
            Text("Guidance is on your dash — watch the TFT, not the phone.")
                .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
        }
        .padding(DesignTokens.Spacing.screen)
        .confirmationDialog("Stop navigation?",
                            isPresented: $confirmStop,
                            titleVisibility: .visible) {
            Button("Stop navigation", role: .destructive) { controller.stopNavigation() }
            Button("Keep riding", role: .cancel) {}
        } message: {
            Text("Guidance will end on the dash.")
        }
    }

    private var voiceBinding: Binding<VoiceManager.Mode> {
        Binding(get: { controller.voice.mode }, set: { controller.voice.mode = $0 })
    }

    /// The whole country, San Andrés included.
    private static let colombia = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 4.6, longitude: -74.3),
        span: MKCoordinateSpan(latitudeDelta: 17.9, longitudeDelta: 15.1))

    /// Near the rider first, then the whole country. Never outside Colombia.
    private func search() {
        searching = true
        searchedOnce = true
        searchError = nil
        let text = query
        // GPS only runs while projecting; otherwise the last position iOS knows is enough.
        let here = controller.location.location?.coordinate ?? CLLocationManager().location?.coordinate
        Task { @MainActor in
            do {
                var found: [MKMapItem] = []
                if let here {
                    found = try await places(text, in: MKCoordinateRegion(
                        center: here, latitudinalMeters: 50_000, longitudinalMeters: 50_000), strict: false)
                }
                if found.isEmpty { found = try await places(text, in: Self.colombia, strict: true) }
                results = found
            } catch {
                searchError = "Search failed: \(error.localizedDescription)"
                results = []
            }
            searching = false
        }
    }

    private func places(_ text: String, in region: MKCoordinateRegion, strict: Bool) async throws -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = region
        if strict, #available(iOS 18.0, *) { request.regionPriority = .required }
        do {
            return try await MKLocalSearch(request: request).start().mapItems
                .filter { $0.placemark.isoCountryCode == "CO" }
        } catch let error as MKError where error.code == .placemarkNotFound {
            return []
        }
    }

    private func start(_ item: MKMapItem) {
        pendingItem = nil
        results = []
        query = ""
        controller.startNavigation(to: item.placemark.coordinate, name: item.name ?? "Destination")
    }

    private func dist(_ m: Int) -> String { m < 1000 ? "\(m) m" : String(format: "%.1f km", Double(m) / 1000) }
    private func prettyEta(_ s: String) -> String {
        guard s.count == 4 else { return s.isEmpty ? "—" : s }
        let i = s.index(s.startIndex, offsetBy: 2)
        return "\(s[..<i]):\(s[i...])"
    }
}
