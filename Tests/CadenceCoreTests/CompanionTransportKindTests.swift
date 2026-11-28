import CadenceCore
import Testing

@Suite struct CompanionTransportKindTests {
    @Test func noChannelsHasNoTransport() {
        #expect(CompanionTransportKind.active(among: []) == nil)
    }

    @Test func singleChannelIsItsOwnTransport() {
        #expect(CompanionTransportKind.active(among: [.network]) == .network)
        #expect(CompanionTransportKind.active(among: [.bluetooth]) == .bluetooth)
    }

    @Test func networkWinsOverBluetoothInAnyOrder() {
        #expect(CompanionTransportKind.active(among: [.network, .bluetooth]) == .network)
        // A late Bluetooth hello after the network one doesn't take over.
        #expect(CompanionTransportKind.active(among: [.bluetooth, .network]) == .network)
        #expect(CompanionTransportKind.active(among: [.bluetooth, .bluetooth]) == .bluetooth)
    }

    @Test func closingEitherChannelLeavesTheOther() {
        var open: [CompanionTransportKind] = [.network, .bluetooth]
        open.removeFirst()
        #expect(CompanionTransportKind.active(among: open) == .bluetooth)
        open = [.network, .bluetooth]
        open.removeLast()
        #expect(CompanionTransportKind.active(among: open) == .network)
    }

    @Test func labels() {
        #expect(CompanionTransportKind.network.label == "Network")
        #expect(CompanionTransportKind.bluetooth.label == "Bluetooth")
    }
}
