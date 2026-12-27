import SwiftUI

// MARK: - Sorting

enum SolutionSortField: Hashable {
    case duration, price

    var title: LocalizedStringKey {
        switch self {
        case .duration: "Duration"
        case .price: "Cost"
        }
    }

    var icon: String {
        switch self {
        case .duration: "clock"
        case .price: "eurosign"
        }
    }

    /// For the toolbar button while this is the order.
    var selectedIcon: String {
        switch self {
        case .duration: "clock.fill"
        case .price: "eurosign.circle.fill"
        }
    }
}

/// Tapping a field cycles ascending → descending → off.
struct SolutionSort: Hashable {
    let field: SolutionSortField
    var isAscending: Bool

    var title: LocalizedStringKey {
        switch field {
        case .duration: isAscending ? "Fastest first" : "Slowest first"
        case .price: isAscending ? "Cheapest first" : "Most expensive first"
        }
    }
}

// MARK: - Filtering

struct SolutionFilters: Hashable {
    /// Number of changes; 3 stands for "3 or more".
    var changes: Set<Int> = []
    /// The longest to let through, in minutes.
    var maxDuration: Double?
    var maxPrice: Double?
    var isHighSpeedOnly = false

    var isActive: Bool { !changes.isEmpty || maxDuration != nil || maxPrice != nil || isHighSpeedOnly }
}

extension Solution {
    /// Frecciarossa or Italo all the way: a change onto a slower train doesn't count.
    var isHighSpeed: Bool {
        !trackableSegments.isEmpty && trackableSegments.allSatisfy { $0.isItalo || $0.logo == "FR" }
    }
}

// MARK: - Facets derived from the current results

/// The filter options actually worth offering for a given set of solutions: only the
/// change counts that occur, and limits between the lowest value and the highest.
struct SolutionFacets {
    let changeOptions: [Int]
    /// In minutes.
    let durationLimits: [Double]
    let priceLimits: [Double]
    /// Some are high-speed and some are not.
    let hasHighSpeed: Bool

    var isEmpty: Bool { changeOptions.count < 2 && durationLimits.isEmpty && priceLimits.isEmpty && !hasHighSpeed }

    init(solutions: [Solution]) {
        changeOptions = Set(solutions.map { min($0.changeCount, 3) }).sorted()
        durationLimits = Self.limits(for: solutions.map { Double($0.durationMinutes) }, steps: [15, 30, 60, 120, 240])
        priceLimits = Self.limits(for: solutions.compactMap(\.price), steps: [5, 10, 20, 50, 100])
        hasHighSpeed = Set(solutions.map(\.isHighSpeed)).count == 2
    }

    /// Round values to stop at, five at most: each lets through more than the one before
    /// it, and none lets everything through.
    private static func limits(for values: [Double], steps: [Double]) -> [Double] {
        guard let low = values.min(), let high = values.max(), let widest = steps.last else { return [] }
        let step = steps.first { (high - low) / $0 <= 5 } ?? widest
        var count = 0
        return stride(from: (low / step).rounded(.up) * step, to: high, by: step).filter { limit in
            let previous = count
            count = values.count { $0 <= limit }
            return count > previous
        }
    }
}

// MARK: - Applying search, filters and sort

enum SolutionQuery {
    static func apply(
        to solutions: [Solution],
        searchText: String,
        filters: SolutionFilters,
        sort: SolutionSort?
    ) -> [Solution] {
        var result = solutions.filter { matches($0, searchText: searchText) }
        result = result.filter { passes($0, filters: filters) }

        guard let sort else { return result }
        return result.sorted { lhs, rhs in
            let ordered: Bool
            switch sort.field {
            case .duration:
                ordered = lhs.durationMinutes == rhs.durationMinutes
                    ? lhs.departureTime < rhs.departureTime
                    : lhs.durationMinutes < rhs.durationMinutes
            case .price:
                // solutions without a fare sink to the bottom either way, by time
                guard let left = lhs.price, let right = rhs.price else {
                    return lhs.price == nil && rhs.price == nil ? lhs.departureTime < rhs.departureTime : lhs.price != nil
                }
                ordered = left == right ? lhs.departureTime < rhs.departureTime : left < right
            }
            return sort.isAscending ? ordered : !ordered
        }
    }

    static func passes(_ solution: Solution, filters: SolutionFilters) -> Bool {
        if !filters.changes.isEmpty, !filters.changes.contains(min(solution.changeCount, 3)) { return false }
        if filters.isHighSpeedOnly, !solution.isHighSpeed { return false }
        if let limit = filters.maxDuration, Double(solution.durationMinutes) > limit { return false }
        // without a fare there is no telling
        if let limit = filters.maxPrice { return solution.price.map { $0 <= limit } ?? false }
        return true
    }

    /// Substring match over stations, train numbers, times, duration and fare.
    static func matches(_ solution: Solution, searchText: String) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return true }

        var haystack: [String] = [
            journeyDuration(minutes: solution.durationMinutes),
            solution.departureTime.formatted(Date.FormatStyle.dateTime.hour().minute()),
            solution.arrivalTime.formatted(Date.FormatStyle.dateTime.hour().minute()),
        ]

        if let price = solution.price {
            haystack.append(String(format: "%.2f", price))
            haystack.append(String(format: "%.2f", price).replacingOccurrences(of: ".", with: ","))
            haystack.append("\(solution.currency)\(String(format: "%.2f", price))")
        }

        for segment in solution.segments {
            haystack.append(segment.origin)
            haystack.append(segment.destination)
            haystack.append(segment.number)
            haystack.append(segment.logo)
            haystack.append(segment.departureTime.formatted(Date.FormatStyle.dateTime.hour().minute()))
            haystack.append(segment.arrivalTime.formatted(Date.FormatStyle.dateTime.hour().minute()))
        }

        return haystack.contains { $0.lowercased().contains(query) }
    }
}

// MARK: - Options

extension Set {
    /// For a switch that puts a value in or takes it out.
    subscript(contains value: Element) -> Bool {
        get { contains(value) }
        set { if newValue { insert(value) } else { remove(value) } }
    }
}

func changeCountLabel(_ option: Int) -> LocalizedStringKey {
    option >= 3 ? "3+ changes" : "\(option) changes"
}
