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
/// The joystick sends one set of codes inside the dash's music menu and another over the
/// video. The video CLICK (0x18) is left unmapped: it also opens the dash's own menus, so
/// mapping it paused the music on the way in. Pure & unit-tested.
enum MediaCommandRouter {
    static func command(forButtonCode code: UInt8) -> MediaCommand? {
        switch code {
        case DashCommands.btnMusicRight, DashCommands.btnRight: return .nextTrack
        case DashCommands.btnMusicLeft, DashCommands.btnLeft: return .previousTrack
        case DashCommands.btnMusicClick, DashCommands.btnDown: return .togglePlayPause
        case DashCommands.btnMusicUp: return .volumeUp
        case DashCommands.btnMusicDown: return .volumeDown
        default: return nil
        }
    }
}
