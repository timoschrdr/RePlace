import Testing
@testable import RePlace

@MainActor
struct DeviceErrorTests {
    @Test func recognisesTheCommonCauses() {
        // The kind and not the message, which depends on the language of the Mac.
        #expect(DeviceError.kind(for: "Developer Mode is disabled on the device") == .developerMode)
        #expect(DeviceError.kind(for: "The device is locked.") == .locked)
        let off = "The simulator must be booted to use this capability. (com.apple.dt.CoreDeviceError error 1001 (0x3E9))"
        #expect(DeviceError.kind(for: off) == .simulatorOff)
        #expect(!DeviceError.mayRecover(off) && !DeviceError.isConnectionLoss(off))
        #expect(!DeviceError.message(for: off).contains("1001"))
        #expect(DeviceError.kind(for: "A connection to a remote process could not be established. target = remoteService") == .connection)
        #expect(DeviceError.kind(for: "The operation timed out") == .timeout)
    }

    @Test func unknownErrorsShowTheLastLine() {
        let message = DeviceError.message(for: "first line\n  something odd happened  \n\n")
        #expect(message.contains("something odd happened"))
        #expect(!message.contains("first line"))
    }
}

@MainActor
struct DeviceTransportTests {
    @Test func mapsTheValuesOfDevicectl() {
        #expect(Device.Transport(devicectlValue: "wired") == .wired)
        #expect(Device.Transport(devicectlValue: "localNetwork") == .network)
        #expect(Device.Transport(devicectlValue: nil) == .unknown)
        #expect(Device.Transport(devicectlValue: "somethingNew") == .unknown)
    }

    @Test func eachKnownTransportHasASymbolAndAnExplanation() {
        #expect(Device.Transport.wired.symbol == "cable.connector")
        #expect(Device.Transport.network.symbol == "wifi")
        #expect(Device.Transport.unknown.symbol == nil && Device.Transport.unknown.explanation == nil)
        #expect(Device.Transport.wired.explanation != nil && Device.Transport.network.explanation != nil)
    }
}

@MainActor
struct DeviceErrorKindTests {
    @Test func onlyAGoneConnectionCountsAsALoss() {
        #expect(DeviceError.isConnectionLoss("A connection to a remote process could not be established"))
        #expect(DeviceError.isConnectionLoss("The operation timed out"))
        #expect(!DeviceError.isConnectionLoss("The device is locked"))
        #expect(!DeviceError.isConnectionLoss("Developer Mode is disabled"))
        #expect(!DeviceError.isConnectionLoss("something odd"))
    }
}
