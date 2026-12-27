import SwiftUI

/// Harita sekmesi: üstte tür seçimi, dokununca altta tek kart.
struct MapTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        MapCanvas(
            facilities: model.visibleFacilities,
            markers: markers,
            selectedID: model.selected?.facility?.id,
            focus: model.focus,
            onTap: { model.selected = model.selected == nil ? Place(coordinate: $0) : nil },
            onSelect: { model.select(facilityID: $0) }
        )
        .ignoresSafeArea()
        .safeAreaInset(edge: .top) {
            VStack(spacing: 10) {
                FilterBar(selection: $model.filter)
                OfflineNotice(mode: model.mapMode).padding(.horizontal, 16)
            }
            .padding(.vertical, 6)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                HStack(alignment: .bottom) {
                    MapCredit()
                    Spacer()
                    if model.canUseLocation {
                        Button { model.recenter() } label: {
                            Label("Konumum", systemImage: "location.fill").font(.body.weight(.semibold))
                                .padding(.horizontal, 18).frame(minHeight: 52).contentShape(Capsule())
                        }
                        .floatingControl()
                    }
                }
                if let place = model.selected { PlaceCard(place: place) }
            }
            .padding(.horizontal, 12).padding(.bottom, 10)
        }
        .animation(.snappy(duration: 0.3), value: model.selected?.id)
    }

    private var markers: [MapView.Marker] {
        var list: [MapView.Marker] = []
        if let o = model.origin { list.append(.init(coordinate: o.coordinate, title: "Çıkış")) }
        if let p = model.selected, p.facility == nil { list.append(.init(coordinate: p.coordinate, title: "Seçilen yer")) }
        return list
    }
}

private struct PlaceCard: View {
    @Environment(AppModel.self) private var model
    let place: Place

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                if let f = place.facility { SignPlate(category: f.category, size: 48) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.title).font(.title3.weight(.bold)).lineLimit(2)
                    if let f = place.facility, let d = model.detail(of: f) { Text(d).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            if model.start == nil {
                Button("Buradan çıkacağım") { model.setOrigin(place); model.selected = nil }.buttonStyle(PrimaryButton())
            } else {
                HStack(spacing: 10) {
                    Button("Buraya git") { model.go(to: place) }.buttonStyle(PrimaryButton())
                    if let f = place.facility { SaveButton(facility: f).buttonStyle(SecondaryButton()).frame(maxWidth: 146) }
                }
            }
        }
        .padding(18).panel().shadow(color: .black.opacity(0.16), radius: 16, y: 4)
    }
}
