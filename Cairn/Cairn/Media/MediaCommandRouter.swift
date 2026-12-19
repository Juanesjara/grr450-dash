import Foundation

/// A music-transport action the dash joystick can trigger.
enum MediaCommand: Equatable {
    case togglePlayPause
    case nextTrack
    case previousTrack
    case volumeUp
    case volumeDown
}

/// Maps dash joystick button codes (`09 00 0001 XX` on UDP :2002) to media commands.
///
/// Codes 0x13/0x14/0x15/0x18 are from on-bike captures in better-dash
/// (RIGHT/LEFT/DOWN/CLICK). CLICK is left unmapped: it also opens the dash's own menus,
/// so mapping it paused the music on the way into the music menu. The UP code for
/// volume on the dash's own music screen is not yet captured — unknown codes return nil and are logged by the
/// caller so a single captured ride can complete this table. Pure & unit-tested.
enum MediaCommandRouter {
    static func command(forButtonCode code: UInt8) -> MediaCommand? {
        switch code {
        case DashCommands.btnRight: return .nextTrack
        case DashCommands.btnLeft: return .previousTrack
        case DashCommands.btnDown: return .togglePlayPause
        default: return nil
        }
    }
}
