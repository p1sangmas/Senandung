//  TripsView.swift
//  Every trip, to look back at or to delete.

import SwiftUI

struct TripsView: View {
    @ObservedObject var engine: LyricsEngine
    @State private var editMode = EditMode.inactive
    @State private var selection = Set<Trip.ID>()
    @State private var isAskingToDelete = false

    /// All but the trip that is going on. It may have begun, or gone on, after it was selected.
    private var deletable: Set<Trip.ID> { Set(engine.trips.filter { !engine.isGoingOn($0) }.map(\.id)) }
    private var chosen: Set<Trip.ID> { selection.intersection(deletable) }

    var body: some View {
        List(selection: $selection) {
            ForEach(engine.trips.reversed(), content: row)
        }
        .environment(\.editMode, $editMode)
        .navigationTitle("All Trips")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(editMode.isEditing)
        .toolbar {
            if editMode.isEditing {
                ToolbarItem(placement: .topBarLeading) {
                    let isAll = chosen == deletable
                    Button(isAll ? "Deselect All" : "Select All") { selection = isAll ? [] : deletable }
                }
                ToolbarItem { Button("Cancel", role: .cancel) { select(false) } }
                ToolbarItem(placement: .bottomBar) {
                    Button(deleteTitle, role: .destructive) { isAskingToDelete = true }
                        .disabled(chosen.isEmpty)
                        // Not a confirmation dialog, which shows no Cancel button on iOS 27.
                        .alert("\(deleteTitle)?", isPresented: $isAskingToDelete) {
                            Button("Delete", role: .destructive) {
                                engine.deleteTrips(chosen)
                                select(false)
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("This can't be undone.")
                        }
                }
            } else {
                ToolbarItem { Button("Select") { select(true) }.disabled(deletable.isEmpty) }
            }
        }
    }

    /// "Delete 3 Trips". An alert's title doesn't do the plural by itself.
    private var deleteTitle: String {
        chosen.isEmpty ? "Delete" : String(AttributedString(localized: "Delete ^[\(chosen.count) Trip](inflect: true)").characters)
    }

    private func select(_ isSelecting: Bool) {
        selection = []
        withAnimation { editMode = isSelecting ? .active : .inactive }
    }

    private func row(_ trip: Trip) -> some View {
        let isGoingOn = engine.isGoingOn(trip)
        return Group {
            // Not a link while selecting: it would be gray, and back from a recap the list wouldn't show its circles.
            if editMode.isEditing {
                TripRow(trip: trip, isGoingOn: isGoingOn).accessibilityElement(children: .combine)
            } else {
                NavigationLink {
                    TripRecap(trip: trip, title: trip.formatted(.dateTime.day().month(.wide)),
                              when: isGoingOn ? "So far" : trip.date.formatted(.dateTime.weekday(.wide).hour().minute()))
                } label: {
                    TripRow(trip: trip, isGoingOn: isGoingOn)
                }
            }
        }
        .selectionDisabled(isGoingOn)
        .swipeActions {
            if !isGoingOn { Button("Delete", role: .destructive) { engine.deleteTrips([trip.id]) } }
        }
    }
}

private struct TripRow: View {
    var trip: Trip
    var isGoingOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // With the time, because many people drive twice a day.
            Text(isGoingOn ? "So far" : trip.formatted(.dateTime.weekday().day().month(.wide).hour().minute()))
            Group {
                Text("^[\(trip.plays.count) song](inflect: true) · \(trip.length)")
                Text(trip.topPlays.first?.title ?? "")
            }
            .font(.footnote).foregroundStyle(Color.quiet)
        }
    }
}
