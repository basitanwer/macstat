/// How much to trust where a reading comes from.
public enum SourceKind: String, Sendable, CaseIterable {
    /// A documented Apple API.
    case official = "Official"
    /// Works today but Apple doesn't document it (SMC keys, IOReport, nettop's output); may change with macOS.
    case undocumented = "Undocumented"
    /// Calculated by MacPulse from other readings.
    case derived = "Derived"
    /// Fetched from an outside service.
    case thirdParty = "Third party"
}

/// Where one reading comes from: the API or key, how trustworthy that is, and a note.
public struct Provenance: Sendable, Equatable {
    public var source: String
    public var kind: SourceKind
    public var detail: String

    public init(source: String, kind: SourceKind, detail: String) {
        self.source = source
        self.kind = kind
        self.detail = detail
    }
}
