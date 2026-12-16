import Foundation

/// Display units. Values are always stored in SI (m, m/s, kg, °C) and
/// converted only for display and export. Watts, bpm and rpm are unit-free.
public enum UnitSystem: String, CaseIterable, Identifiable {
    case imperial, metric
    public var id: String { rawValue }
    public var label: String { self == .imperial ? "Imperial (mi, mph, lb, °F)" : "Metric (km, km/h, kg, °C)" }

    public func speed(metersPerSecond v: Double) -> Measurement<UnitSpeed> {
        Measurement(value: v, unit: UnitSpeed.metersPerSecond)
            .converted(to: self == .imperial ? .milesPerHour : .kilometersPerHour)
    }

    public func distance(meters v: Double) -> Measurement<UnitLength> {
        Measurement(value: v, unit: UnitLength.meters)
            .converted(to: self == .imperial ? .miles : .kilometers)
    }

    public func elevation(meters v: Double) -> Measurement<UnitLength> {
        Measurement(value: v, unit: UnitLength.meters)
            .converted(to: self == .imperial ? .feet : .meters)
    }

    public func weight(kilograms v: Double) -> Measurement<UnitMass> {
        Measurement(value: v, unit: UnitMass.kilograms)
            .converted(to: self == .imperial ? .pounds : .kilograms)
    }

    public func temperature(celsius v: Double) -> Measurement<UnitTemperature> {
        Measurement(value: v, unit: UnitTemperature.celsius)
            .converted(to: self == .imperial ? .fahrenheit : .celsius)
    }
}
