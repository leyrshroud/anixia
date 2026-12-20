import SwiftUI
import AnixCore

/// «Расписание»: weekday pill tabs (`Пн`–`Вс`, defaulting to today) and a 3-column grid per day.
struct ScheduleView: View {
    @EnvironmentObject private var appState: AppState

    @State private var schedule: ScheduleResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedDay: Int = ScheduleView.todayIndex

    private static let dayTitles = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
    private static let dayNames = ["Понедельник", "Вторник", "Среда", "Четверг", "Пятница", "Суббота", "Воскресенье"]

    /// `Calendar.weekday` is 1 = Sunday … 7 = Saturday; the schedule is Monday-first.
    private static var todayIndex: Int {
        let weekday = Calendar.current.component(.weekday, from: Date())
        return (weekday + 5) % 7
    }

    private var releases: [Release] {
        schedule?.releases(for: selectedDay) ?? []
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixNavHeader(title: "Расписание", subtitle: Self.dayNames[selectedDay])

            dayPicker
                .padding(.bottom, 12)

            ScrollView {
                Group {
                    if isLoading && schedule == nil {
                        SkeletonGrid(count: 9)
                    } else if let errorMessage, schedule == nil {
                        EmptyStateView.error(errorMessage) {
                            Task { await load() }
                        }
                    } else if releases.isEmpty {
                        EmptyStateView(systemImage: "calendar", title: "В этот день ничего не выходит")
                    } else {
                        LazyVGrid(columns: AnixLayout.posterColumns, spacing: AnixLayout.gridVerticalSpacing) {
                            ForEach(releases) { release in
                                ReleaseCardLink(release: release)
                            }
                        }
                        .padding(.horizontal, AnixLayout.horizontalPadding)
                    }
                }
                .padding(.bottom, 24)
            }
            .refreshable { await load() }
        }
        .task {
            if schedule == nil { await load() }
        }
    }

    private var dayPicker: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                let isSelected = index == selectedDay
                Button {
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.2)) { selectedDay = index }
                } label: {
                    VStack(spacing: 2) {
                        Text(Self.dayTitles[index])
                            .font(.system(size: 14, weight: .semibold))
                        if index == Self.todayIndex {
                            Circle()
                                .fill(isSelected ? AnixColors.indicatorLabel : AnixColors.badgeRed)
                                .frame(width: 4, height: 4)
                        }
                    }
                    .foregroundStyle(isSelected ? AnixColors.indicatorLabel : AnixColors.inactive)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(isSelected ? AnixColors.indicator : Color.clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(AnixColors.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
        .padding(.horizontal, AnixLayout.horizontalPadding)
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            schedule = try await appState.client.schedule()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
