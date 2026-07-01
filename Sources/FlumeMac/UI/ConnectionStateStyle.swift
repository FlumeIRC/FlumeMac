import FlumeKit
import SwiftUI

extension ConnectionState {
    var color: Color {
        switch self {
        case .connected: .green
        case .connecting: .yellow
        case .disconnected: .secondary
        }
    }
}
