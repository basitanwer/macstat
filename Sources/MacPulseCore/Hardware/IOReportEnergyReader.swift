import Darwin
import Foundation

/// Reads chip energy counters through IOReport, an undocumented macOS library loaded at runtime.
///
/// Returns `nil` from `init` if the library, its symbols or the "Energy Model" channels are missing,
/// so the app keeps running and shows power as unavailable.
public final class IOReportEnergyReader: EnergyReading, @unchecked Sendable {
    // Immutable after init. IOReport sampling of one subscription is only driven by the Sampler actor.
    private let api: IOReportAPI
    private let subscription: CFTypeRef
    private let channels: CFMutableDictionary

    public init?() {
        guard let api = IOReportAPI.load(),
              let all = api.copyChannelsInGroup("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue(),
              let wanted = Self.filtered(all, api: api) else { return nil }

        var subscribed: Unmanaged<CFMutableDictionary>?
        guard let subscription = api.createSubscription(nil, wanted, &subscribed, 0, nil)?.takeRetainedValue(),
              let channels = subscribed?.takeRetainedValue() else { return nil }

        self.api = api
        self.subscription = subscription
        self.channels = channels
    }

    public func energyCounters() throws -> EnergyCounters {
        guard let samples = api.createSamples(subscription, channels, nil)?.takeRetainedValue(),
              let entries = (samples as NSDictionary)["IOReportChannels"] as? [NSDictionary] else {
            throw HardwareError.ioReport("IOReportCreateSamples returned no data")
        }

        var totals: [PowerComponent: Int64] = [:]
        for entry in entries {
            let channel = entry as CFDictionary
            guard let name = api.channelName(channel)?.takeUnretainedValue() as String?,
                  let component = EnergyChannel.component(forChannel: name),
                  let unit = api.unitLabel(channel)?.takeUnretainedValue() as String?,
                  let scale = EnergyChannel.nanojoulesPerUnit(unit) else { continue }
            totals[component, default: 0] += api.integerValue(channel, 0) * scale
        }
        return EnergyCounters(nanojoules: totals)
    }

    /// A copy of the channel dictionary keeping only channels MacPulse uses, so each sample stays small.
    private static func filtered(_ all: CFDictionary, api: IOReportAPI) -> CFMutableDictionary? {
        let copy = NSMutableDictionary(dictionary: all as NSDictionary)
        guard let entries = copy["IOReportChannels"] as? [NSDictionary] else { return nil }
        let kept = entries.filter { entry in
            guard let name = api.channelName(entry as CFDictionary)?.takeUnretainedValue() as String? else { return false }
            return EnergyChannel.component(forChannel: name) != nil
        }
        guard !kept.isEmpty else { return nil }
        copy["IOReportChannels"] = kept
        return copy as CFMutableDictionary
    }
}

/// Function pointers resolved from libIOReport with `dlsym`.
struct IOReportAPI {
    typealias CopyChannelsInGroup = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
    typealias CreateSubscription = @convention(c) (
        UnsafeMutableRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?
    ) -> Unmanaged<CFTypeRef>?
    typealias CreateSamples = @convention(c) (CFTypeRef, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    typealias ChannelString = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    typealias IntegerValue = @convention(c) (CFDictionary, Int32) -> Int64

    let copyChannelsInGroup: CopyChannelsInGroup
    let createSubscription: CreateSubscription
    let createSamples: CreateSamples
    let channelName: ChannelString
    let unitLabel: ChannelString
    let integerValue: IntegerValue

    static func load() -> IOReportAPI? {
        // Lives in the dyld shared cache, so the path has no file on disk.
        guard let handle = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY) else { return nil }
        func symbol<T>(_ name: String, as type: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: type) }
        }
        guard let copyChannelsInGroup = symbol("IOReportCopyChannelsInGroup", as: CopyChannelsInGroup.self),
              let createSubscription = symbol("IOReportCreateSubscription", as: CreateSubscription.self),
              let createSamples = symbol("IOReportCreateSamples", as: CreateSamples.self),
              let channelName = symbol("IOReportChannelGetChannelName", as: ChannelString.self),
              let unitLabel = symbol("IOReportChannelGetUnitLabel", as: ChannelString.self),
              let integerValue = symbol("IOReportSimpleGetIntegerValue", as: IntegerValue.self) else { return nil }
        return IOReportAPI(
            copyChannelsInGroup: copyChannelsInGroup, createSubscription: createSubscription,
            createSamples: createSamples, channelName: channelName, unitLabel: unitLabel, integerValue: integerValue
        )
    }
}
