/// Names for CoreWLAN's raw enum values. Unknown values give `nil` (shown as "—"), never a guess.
public enum WiFiDescription {
    /// `CWPHYMode`.
    public static func standard(phyMode: Int) -> String? {
        switch phyMode {
        case 1: "802.11a"
        case 2: "802.11b"
        case 3: "802.11g"
        case 4: "802.11n (Wi-Fi 4)"
        case 5: "802.11ac (Wi-Fi 5)"
        case 6: "802.11ax (Wi-Fi 6)"
        case 7: "802.11be (Wi-Fi 7)"
        default: nil
        }
    }

    /// `CWChannelBand`.
    public static func band(_ band: Int) -> String? {
        switch band {
        case 1: "2.4 GHz"
        case 2: "5 GHz"
        case 3: "6 GHz"
        default: nil
        }
    }

    /// `CWChannelWidth`.
    public static func width(_ width: Int) -> String? {
        switch width {
        case 1: "20 MHz"
        case 2: "40 MHz"
        case 3: "80 MHz"
        case 4: "160 MHz"
        default: nil
        }
    }

    /// `CWSecurity`.
    public static func security(_ security: Int) -> String? {
        switch security {
        case 0: "Open"
        case 1: "WEP"
        case 2: "WPA Personal"
        case 3: "WPA/WPA2 Personal"
        case 4: "WPA2 Personal"
        case 5: "Personal"
        case 6: "Dynamic WEP"
        case 7: "WPA Enterprise"
        case 8: "WPA/WPA2 Enterprise"
        case 9: "WPA2 Enterprise"
        case 10: "Enterprise"
        case 11: "WPA3 Personal"
        case 12: "WPA3 Enterprise"
        case 13: "WPA2/WPA3 Personal"
        case 14: "Enhanced Open"
        case 15: "Enhanced Open (transition)"
        default: nil
        }
    }
}
