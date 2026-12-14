import Foundation
import IOKit.pwr_mgt

/// Stops the Mac (and its display) from sleeping while on, using the same
/// system power assertion video players use. Costs nothing when off.
/// Always starts off when the app launches.
@MainActor
final class KeepAwake: ObservableObject {
    @Published private(set) var isOn = false
    private var assertionID: IOPMAssertionID = 0

    func toggle() {
        isOn ? turnOff() : turnOn()
    }

    private func turnOn() {
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Personal Notch: Keep Awake" as CFString,
            &assertionID
        )
        isOn = result == kIOReturnSuccess
    }

    private func turnOff() {
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        isOn = false
    }
}
