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
            .onAppear { controller.location.refresh() }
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
                            if let m = metersAway(item) {
                                Text("\(dist(m)) away").font(.caption.bold())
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
        // A sheet, so it is visible from any row and the list keeps its place.
        .sheet(isPresented: Binding(get: { pendingItem != nil }, set: { if !$0 { pendingItem = nil } })) {
            if let item = pendingItem { preview(item) }
        }
    }

    private func preview(_ item: MKMapItem) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.tight) {
            PlaceMap(coordinate: item.placemark.coordinate)
                .accessibilityLabel("Map of \(item.name ?? "destination")")
            Group {
                Text(item.name ?? "Destination").font(.headline)
                if let whereText = item.placemark.title {
                    Text(whereText).font(.caption).foregroundStyle(.secondary)
                }
                if let m = metersAway(item) {
                    LabeledContent("Distance (straight-line)", value: dist(m))
                }
                Button { start(item) } label: {
                    Text("Start guidance").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                Button { pendingItem = nil } label: {
                    Text("Back").frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.screen)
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

    /// One search returns few places, so ask around the rider, in the wider area and in the
    /// whole country, and show them together, nearest first. Never outside Colombia.
    private func search() {
        searching = true
        searchedOnce = true
        searchError = nil
        let text = query
        controller.location.refresh()
        let here = controller.location.lastKnown?.coordinate
        Task { @MainActor in
            var regions: [(MKCoordinateRegion, Bool)] = [(Self.colombia, true)]
            if let here {
                regions += [5_000, 50_000].map {
                    (MKCoordinateRegion(center: here, latitudinalMeters: $0, longitudinalMeters: $0), false)
                }
            }
            var found: [MKMapItem] = [], seen = Set<String>(), counts: [Int] = [], failure: Error?
            for (region, strict) in regions {
                do {
                    let items = try await places(text, in: region, strict: strict)
                    counts.append(items.count)
                    for item in items {
                        let c = item.placemark.coordinate
                        let key = String(format: "%.4f,%.4f ", c.latitude, c.longitude) + (item.name ?? "")
                        if seen.insert(key).inserted { found.append(item) }
                    }
                } catch { failure = error }
            }
            DiagnosticsLog.shared.log("search", "located=\(here != nil) perRegion=\(counts) shown=\(found.count)")
            results = found.sorted { (metersAway($0) ?? 0) < (metersAway($1) ?? 0) }
            if found.isEmpty, let failure { searchError = "Search failed: \(failure.localizedDescription)" }
            searching = false
        }
    }

    private func metersAway(_ item: MKMapItem) -> Int? {
        guard let here = controller.location.lastKnown else { return nil }
        let c = item.placemark.coordinate
        return Int(here.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)))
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

/// The destination on a map the rider can pan and zoom, with their own position.
private struct PlaceMap: View {
    private struct Pin: Identifiable { let id = 0; let coordinate: CLLocationCoordinate2D }
    private let pin: Pin
    @State private var region: MKCoordinateRegion

    init(coordinate: CLLocationCoordinate2D) {
        pin = Pin(coordinate: coordinate)
        _region = State(initialValue: MKCoordinateRegion(center: coordinate, latitudinalMeters: 1_000, longitudinalMeters: 1_000))
    }

    var body: some View {
        Map(coordinateRegion: $region, showsUserLocation: true, annotationItems: [pin]) {
            MapMarker(coordinate: $0.coordinate)
        }
    }
}
