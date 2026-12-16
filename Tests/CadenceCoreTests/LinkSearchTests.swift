import Foundation
import Testing
@testable import CadenceCore

struct LinkSearchTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func search(addresses: Int = 2, network: Bool = true, bluetooth: Bool = true) -> LinkSearch {
        var s = LinkSearch()
        s.addressCount = addresses
        s.networkUsable = network
        s.bluetoothUsable = bluetooth
        return s
    }

    @Test func oneCycleGoesNearbyThenAddressesThenBluetooth() {
        var s = search()
        s.start(now: t0)
        #expect(s.phase == .nearby && s.cycle == 1)
        #expect(s.until == t0.addingTimeInterval(LinkSearch.nearbyFor))
        s.advance(now: t0)
        #expect(s.phase == .addresses)
        #expect(s.until == t0.addingTimeInterval(LinkSearch.perAddress * 2 + 1))
        s.advance(now: t0)
        #expect(s.phase == .bluetooth)
        s.advance(now: t0)
        #expect(s.phase == .nearby && s.cycle == 2)
    }

    @Test func restsAfterThreeCyclesThenStartsAgain() {
        var s = search()
        s.start(now: t0)
        for _ in 0..<(3 * LinkSearch.cycles - 1) { s.advance(now: t0) }
        #expect(s.phase == .bluetooth && s.cycle == LinkSearch.cycles)
        s.advance(now: t0)
        #expect(s.phase == .resting)
        #expect(s.until == t0.addingTimeInterval(LinkSearch.restFor))
        s.advance(now: t0.addingTimeInterval(LinkSearch.restFor))
        #expect(s.phase == .nearby && s.cycle == 1)
    }

    @Test func tryingAgainWhileRestingStartsFromTheTop() {
        var s = search()
        s.rest(now: t0)
        s.start(now: t0.addingTimeInterval(5))
        #expect(s.phase == .nearby && s.cycle == 1)
    }

    @Test func phasesWithNothingToTryAreSkipped() {
        var noAddresses = search(addresses: 0)
        noAddresses.start(now: t0)
        noAddresses.advance(now: t0)
        #expect(noAddresses.phase == .bluetooth)

        var noBluetooth = search(bluetooth: false)
        noBluetooth.start(now: t0)
        noBluetooth.advance(now: t0)
        noBluetooth.advance(now: t0)
        #expect(noBluetooth.phase == .nearby && noBluetooth.cycle == 2)

        var noNetwork = search(network: false)
        noNetwork.start(now: t0)
        #expect(noNetwork.phase == .bluetooth)
    }

    @Test func nothingUsableRestsRatherThanSpinning() {
        var s = search(network: false, bluetooth: false)
        s.start(now: t0)
        #expect(s.phase == .resting)
    }

    @Test func connectingStopsTheSearchAndItStaysPut() {
        var s = search()
        s.start(now: t0)
        s.advance(now: t0)
        s.advance(now: t0)
        s.connected(.bluetooth)
        #expect(s.phase == .connected(.bluetooth) && s.until == nil)
        s.advance(now: t0.addingTimeInterval(3600))
        #expect(s.phase == .connected(.bluetooth))
    }

    @Test func theNetworkTakesOverFromBluetoothNotTheReverse() {
        var s = search()
        s.start(now: t0)
        s.connected(.bluetooth)
        s.connected(.network)
        #expect(s.phase == .connected(.network))
        s.connected(.bluetooth)
        #expect(s.phase == .connected(.network))
    }

    @Test func losingTheLinkStartsAgainFromTheTop() {
        var s = search()
        s.start(now: t0)
        s.connected(.network)
        s.disconnected(.network, now: t0)
        #expect(s.phase == .nearby && s.cycle == 1)
    }

    @Test func losingOneOfTwoChannelsStaysOnTheOther() {
        var s = search()
        s.start(now: t0)
        s.connected(.network)
        s.disconnected(.network, remaining: .bluetooth, now: t0)
        #expect(s.phase == .connected(.bluetooth))
        // A channel that wasn't the one in use going changes nothing.
        s.disconnected(.network, now: t0)
        #expect(s.phase == .connected(.bluetooth))
    }

    @Test func stoppedIgnoresConnections() {
        var s = search()
        s.connected(.network)
        #expect(s.phase == .idle)
    }
}
