import FlumeKit

extension IRCBuffer {
    var systemImageName: String {
        switch kind {
        case .status:
            "waveform.path.ecg"
        case .channel:
            "number"
        case .query:
            "person.crop.circle"
        }
    }
}
