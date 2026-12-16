import CadenceCore
import CoreBluetooth
import Foundation
import Network
import Observation
import UIKit

/// A Mac this phone paired with.
struct PairedMac: Codable, Equatable, Identifiable {
    var id: String
    /// The Mac's own computer name (often a serial number on managed laptops).
    var name: String
    /// What the user calls it on this phone ("Work laptop"). Nil = use `name`.
    var nickname: String? = nil
    /// LAN addresses and port from the pairing code, as saved before the address book. Only read to
    /// migrate older saves into `addresses`.
    var hosts: [String]? = nil
    var port: UInt16? = nil
    /// Every network's addresses the Mac has been seen at (pairing codes, and the Mac telling a
    /// connected phone), dialled in turn when Bonjour finds nothing.
    var addresses: CompanionAddressBook? = nil

    var displayName: String { nickname ?? name }

    /// The address book, seeded from the old single address set if this save predates it.
    func book(now: Date = Date()) -> CompanionAddressBook {
        if let addresses { return addresses }
        var book = CompanionAddressBook()
        book.learn(hosts: hosts ?? [], port: port, now: now, worked: false)
        return book
    }

    /// Addresses to dial directly, the most recently working network first.
    var directAddresses: [(host: String, port: UInt16)] { book().dialOrder }

    /// Where this Mac's link key lives in the Keychain (each Mac has its own).
    var keyAccount: String { CompanionClient.keyAccount(for: id) }
    /// Which of the Mac's keys that is (`CompanionKeys`); nil = the key older Macs shared with every phone.
    var keyID: String? = nil
}

/// The phone's links to every Mac it paired with, highest priority first. Each Mac has its own
/// key, addresses and connection (`MacLink`); this keeps the list, its order and the bits that are
/// the same for all of them (this phone's name, whether it's displaying).
@MainActor
@Observable
final class CompanionClient {
    enum Status: Equatable {
        case unpaired
        case off
        case searching
        case connecting
        case connected
        /// Local Network access is off for Cadence (Settings → Apps → Cadence), so Macs can't be found.
        case noLocalNetwork
        case failed(String)
    }

    private static let macsKey = "Cadence.companion.macs"
    /// Before several Macs: the one paired Mac, and its key under `legacyKeyAccount`.
    private static let legacyMacKey = "Cadence.companion.mac"
    private static let legacyKeyAccount = "companion.linkKey"
    private static let deviceNameKey = "Cadence.companion.deviceName"

    nonisolated static func keyAccount(for macID: String) -> String { "companion.linkKey.\(macID)" }

    /// Every paired Mac's link, in the user's priority order.
    private(set) var links: [MacLink] = []
    /// What's gone over the link with each Mac since the app opened (Settings → Mac → Advanced).
    let traffic = LinkTrafficStore()

    /// Paired Macs, highest priority first.
    var macs: [PairedMac] { links.map(\.mac) }
    /// Connected links, highest priority first.
    var connected: [MacLink] { links.filter(\.isConnected) }
    var isConnected: Bool { links.contains(where: \.isConnected) }

    /// The Mac to name when one name will do: the highest-priority connected one, else the first.
    var mac: PairedMac? { (connected.first ?? links.first)?.mac }

    /// One status for the whole list: connected if any Mac is, otherwise the first Mac's.
    var status: Status {
        if links.isEmpty { return .unpaired }
        if isConnected { return .connected }
        if let busy = links.first(where: { $0.status == .connecting }) { return busy.status }
        return links[0].status
    }

    /// Nothing connected and some Mac has been unreachable for a while: suggest scanning again.
    var needsRescan: Bool { !isConnected && links.contains(where: \.needsRescan) }

    func link(_ macID: String) -> MacLink? { links.first { $0.mac.id == macID } }

    /// Sent to every Mac whenever it changes. A Mac only goes quiet while this is true.
    var displaying = false {
        didSet { if displaying != oldValue { for link in links { link.displaying = displaying } } }
    }

    /// A message from the Mac with this id.
    @ObservationIgnored var onMessage: ((String, CompanionMessage) -> Void)?
    /// A Mac's live link dropped (it takes back anything waiting on the phone).
    @ObservationIgnored var onDisconnected: ((String) -> Void)?
    /// A Mac connected or dropped, or the list or its order changed.
    @ObservationIgnored var onLinksChanged: (() -> Void)?

    @ObservationIgnored private let deviceID = CompanionIdentity.deviceID("Cadence.companion.deviceID")
    /// Bluetooth LE, shared by every Mac's link: the last resort when the network can't reach a Mac.
    @ObservationIgnored let bluetooth = BluetoothScanner()
    /// Notices the phone joining a different network, so links that are looking start again.
    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    /// The Wi-Fi and wired interfaces last seen, to notice joining a different network.
    @ObservationIgnored private var pathSignature: String?
    /// The user's "Use Bluetooth when Wi-Fi can't connect" setting.
    var bluetoothEnabled = true {
        didSet { if bluetoothEnabled != oldValue { refreshBluetooth() } }
    }
    /// Whether Bluetooth can be used now, for the settings: nil = fine (or not asked yet).
    private(set) var bluetoothProblem: String?
    @ObservationIgnored private var helloResend: Timer?
    @ObservationIgnored private var running = false

    /// What this phone is called on the Macs. Blank = what iOS reports, which since iOS 16 is just
    /// "iPhone" (the Mac then shows the model, e.g. "iPhone 15 Pro") unless the app has Apple's
    /// user-assigned device name entitlement (Config/Cadence-DeviceName.entitlements).
    private(set) var deviceName: String = UserDefaults.standard.string(forKey: CompanionClient.deviceNameKey) ?? ""

    /// The name the Mac shows when the user hasn't set one.
    var defaultDeviceName: String {
        CompanionDeviceName.label(name: UIDevice.current.name, model: Self.modelIdentifier)
    }

    init() {
        var macs = UserDefaults.standard.data(forKey: Self.macsKey).flatMap { try? JSONDecoder().decode([PairedMac].self, from: $0) }
        if macs == nil, let old = UserDefaults.standard.data(forKey: Self.legacyMacKey).flatMap({ try? JSONDecoder().decode(PairedMac.self, from: $0) }) {
            // One paired Mac from before: it becomes the first in the list, and its key moves to its own slot.
            if let key = CompanionIdentity.storedKey(Self.legacyKeyAccount) {
                CompanionIdentity.store(key: key, old.keyAccount)
                CompanionIdentity.store(key: nil, Self.legacyKeyAccount)
            }
            macs = [old]
            UserDefaults.standard.removeObject(forKey: Self.legacyMacKey)
        }
        links = (macs ?? []).map { mac in
            // Move older saves (one address set) into the address book, and drop sets gone stale.
            var mac = mac
            var book = mac.book()
            book.prune(now: Date())
            mac.addresses = book
            mac.hosts = nil
            mac.port = nil
            return makeLink(mac)
        }
        save()
        bluetooth.onStateChanged = { [weak self] in self?.refreshBluetooth() }
        refreshBluetooth()
    }

    /// Re-checks the setting and the permission for every link. Once iOS has granted access the
    /// scanner is created straight away; before that, only pairing creates it (and so asks).
    private func refreshBluetooth() {
        let authorization = BluetoothScanner.authorization
        if bluetoothEnabled, authorization == .allowedAlways { bluetooth.activate() }
        let allowed = bluetoothEnabled && authorization == .allowedAlways
        bluetoothProblem = if !bluetoothEnabled || authorization == .notDetermined {
            nil
        } else if authorization != .allowedAlways {
            "Cadence isn't allowed to use Bluetooth: turn it on in Settings → Apps → Cadence."
        } else if bluetooth.isActivated, !bluetooth.isUsable {
            "Bluetooth is off on this iPhone."
        } else {
            nil
        }
        for link in links {
            link.bluetoothAllowed = allowed
            link.bluetoothStateChanged()
        }
    }

    private func makeLink(_ mac: PairedMac) -> MacLink {
        let link = MacLink(mac: mac)
        link.scanner = bluetooth
        link.bluetoothAllowed = bluetoothEnabled && BluetoothScanner.authorization == .allowedAlways
        link.traffic = traffic
        link.hello = { [weak self] in self?.hello ?? CompanionHello(deviceID: "", deviceName: "", displaying: false) }
        link.displaying = displaying
        let id = mac.id
        link.onMessage = { [weak self] message in self?.onMessage?(id, message) }
        link.onSaved = { [weak self] in self?.save() }
        link.onConnectionChanged = { [weak self] connected in
            guard let self else { return }
            if !connected { self.onDisconnected?(id) }
            self.onLinksChanged?()
        }
        return link
    }

    // MARK: Pairing

    /// Adds a Mac (to the end of the list), or refreshes one already paired: a code scanned on a
    /// second network adds that network's addresses rather than replacing, and the name the user
    /// gave it stays.
    func pair(_ invite: PairingInvite) {
        let existing = link(invite.macID)
        existing?.stop()
        var book = existing?.mac.book() ?? CompanionAddressBook()
        // The Mac is at these addresses right now (it's showing the code): dial them before older ones.
        book.learn(hosts: invite.hosts, port: invite.port, now: Date(), worked: true)
        let mac = PairedMac(id: invite.macID, name: invite.macName, nickname: existing?.mac.nickname, addresses: book,
                            keyID: invite.keyID)
        CompanionIdentity.store(key: invite.key, mac.keyAccount)
        if let existing {
            existing.replace(mac)
        } else {
            links.append(makeLink(mac))
        }
        save()
        onLinksChanged?()
        // Pairing happens in the app, so it's in the foreground: connect now.
        running = true
        link(invite.macID)?.start()
        // The end of pairing is when iOS asks about Bluetooth, not at launch.
        if bluetoothEnabled {
            bluetooth.activate()
            refreshBluetooth()
        }
    }

    /// Give a paired Mac a name of the user's own; blank goes back to the Mac's computer name.
    func rename(_ macID: String, _ nickname: String) {
        guard let link = link(macID) else { return }
        var updated = link.mac
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.nickname = trimmed.isEmpty || trimmed == updated.name ? nil : trimmed
        guard updated != link.mac else { return }
        link.replace(updated)
        save()
    }

    /// Reorder (Settings' list): the first Mac opens meetings that several Macs have.
    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        links.move(fromOffsets: source, toOffset: destination)
        save()
        onLinksChanged?()
    }

    func unpair(_ macID: String) {
        guard let link = link(macID) else { return }
        link.send(.bye(reason: "unpaired"))
        link.stop()
        CompanionIdentity.store(key: nil, link.mac.keyAccount)
        links.removeAll { $0.mac.id == macID }
        traffic.reset(macID)
        save()
        onLinksChanged?()
    }

    /// Name this phone for the Macs; blank goes back to what iOS reports. Connected Macs hear it shortly.
    func renameDevice(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != deviceName else { return }
        deviceName = trimmed
        if trimmed.isEmpty { UserDefaults.standard.removeObject(forKey: Self.deviceNameKey) }
        else { UserDefaults.standard.set(trimmed, forKey: Self.deviceNameKey) }
        // Typing sends a change per keystroke; tell the Macs once it settles.
        helloResend?.invalidate()
        helloResend = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for link in self.connected { link.sendHello() }
            }
        }
    }

    private var hello: CompanionHello {
        CompanionHello(deviceID: deviceID, deviceName: deviceName.isEmpty ? UIDevice.current.name : deviceName,
                       deviceModel: Self.modelIdentifier, displaying: displaying)
    }

    /// "iPhone17,1" (the simulator reports the model it's simulating).
    static let modelIdentifier: String = {
        if let sim = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return sim }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }()

    private func save() {
        if let data = try? JSONEncoder().encode(macs) { UserDefaults.standard.set(data, forKey: Self.macsKey) }
    }

    // MARK: Lifecycle

    /// Browse and connect to every paired Mac. Called when the app comes to the foreground.
    func start() {
        running = true
        for link in links { link.start() }
        startPathMonitor()
        // Macs paired before Bluetooth came along never saw the end-of-pairing prompt: ask once now.
        if bluetoothEnabled, !links.isEmpty, BluetoothScanner.authorization == .notDetermined {
            bluetooth.activate()
            refreshBluetooth()
        }
    }

    /// Joining a different network (or Wi-Fi coming back) starts a fresh round for each Mac that
    /// isn't connected: it may well be reachable now.
    private func startPathMonitor() {
        guard pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let local = path.availableInterfaces.filter { $0.type == .wifi || $0.type == .wiredEthernet }.map(\.name).sorted()
            let signature = path.status == .satisfied ? local.joined(separator: ",") : ""
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let old = self.pathSignature
                    self.pathSignature = signature
                    guard self.running, let old, old != signature, !signature.isEmpty else { return }
                    for link in self.links { link.networkChanged() }
                }
            }
        }
        monitor.start(queue: .main)
        pathMonitor = monitor
    }

    /// Say goodbye and drop every link. Called when the app leaves the foreground.
    func stop() {
        running = false
        for link in links { link.stop() }
        pathMonitor?.cancel()
        pathMonitor = nil
        pathSignature = nil
    }

    /// "Try Again Now": every Mac that isn't connected gets a fresh round of the search.
    func tryAgain() {
        for link in links where !link.isConnected { link.tryAgain() }
    }

    func send(_ message: CompanionMessage, to macID: String) { link(macID)?.send(message) }

    /// Sends to every connected Mac.
    func broadcast(_ message: CompanionMessage) {
        for link in connected { link.send(message) }
    }
}

/// The phone end of one Mac's link: looks for that Mac, connects with its link key, says hello, and
/// keeps it told whether the phone's displaying.
///
/// Finding the Mac follows `LinkSearch`, in cycles of:
/// 1. Bonjour with peer-to-peer allowed, so the two find each other directly, as AirDrop does,
///    even off the same Wi-Fi;
/// 2. the Mac's saved addresses on the network, one at a time;
/// 3. Bluetooth.
/// After three cycles without the Mac it rests for 30 s (or until "Try Again Now"), then starts
/// over. Once a channel is up it stays on it; Bonjour keeps listening while on Bluetooth, and a Mac
/// it finds takes over from Bluetooth. Opening the app, or a lost link, starts the search again.
@MainActor
@Observable
final class MacLink: Identifiable {
    typealias Status = CompanionClient.Status

    nonisolated var id: String { macID }
    private nonisolated let macID: String

    private(set) var mac: PairedMac
    /// The network side's own state (Bonjour and direct dials).
    private var networkStatus: Status = .off { didSet { connectionChanged() } }
    /// A Bluetooth channel has been welcomed by the Mac (the last resort, `LinkSearch`).
    private var bluetoothConnected = false { didSet { connectionChanged() } }
    /// Connected if either transport is; otherwise what the network side is doing.
    var status: Status { bluetoothConnected && networkStatus != .connected ? .connected : networkStatus }
    var isConnected: Bool { status == .connected }
    /// How the link is connected right now: the network wins when both are up.
    var transport: CompanionTransportKind? {
        networkStatus == .connected ? .network : bluetoothConnected ? .bluetooth : nil
    }
    @ObservationIgnored private var reportedConnected = false

    private func connectionChanged() {
        guard isConnected != reportedConnected else { return }
        reportedConnected = isConnected
        if !isConnected { features = [] }
        onConnectionChanged?(isConnected)
    }

    /// What this Mac said it understands beyond protocol 1 (`CompanionFeature`), while connected.
    private(set) var features: Set<String> = []
    func supports(_ feature: CompanionFeature) -> Bool { features.contains(feature.rawValue) }

    /// What's being tried right now, for the settings.
    enum Step: Equatable {
        case idle, nearby, addresses, bluetooth, resting

        var text: String {
            switch self {
            case .idle: ""
            case .nearby: "Looking for the Mac nearby (Wi-Fi, like AirDrop)…"
            case .addresses: "Trying the Mac's address on this network…"
            case .bluetooth: "No luck over Wi-Fi. Trying Bluetooth…"
            case .resting: "Can't find the Mac. Is Cadence open on it? If it has moved networks, scan its pairing code again."
            }
        }
    }
    private(set) var step: Step = .idle
    /// Which cycle of the search this is (1...`LinkSearch.cycles`), while searching.
    private(set) var attempt = 0
    /// When the search tries again by itself, while resting.
    private(set) var retryAt: Date?

    /// A few cycles of every way failed to reach the Mac: the UI suggests scanning the pairing code
    /// again (the Mac may have moved networks, or Bonjour is blocked and its address changed).
    var needsRescan: Bool { step == .resting }

    var displaying = false {
        didSet { if displaying != oldValue { activeChannel?.send(.displayState(displaying: displaying)) } }
    }

    @ObservationIgnored var hello: (() -> CompanionHello)?
    @ObservationIgnored var onMessage: ((CompanionMessage) -> Void)?
    @ObservationIgnored var onSaved: (() -> Void)?
    @ObservationIgnored var onConnectionChanged: ((Bool) -> Void)?
    /// Where this link's analytics go (`CompanionClient.traffic`).
    @ObservationIgnored weak var traffic: LinkTrafficStore?

    @ObservationIgnored private var search = LinkSearch()
    @ObservationIgnored private var searchTimer: Timer?
    /// The phase `apply()` last acted on, to notice a new one starting.
    @ObservationIgnored private var appliedPhase: LinkSearch.Phase = .idle
    @ObservationIgnored private var appliedCycle = 0
    @ObservationIgnored private var localNetworkDenied = false

    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var channel: CompanionChannel?
    /// What Bonjour last found for our Mac, and whether it's still to be dialled.
    @ObservationIgnored private var endpoint: NWEndpoint?
    @ObservationIgnored private var endpointPending = false
    @ObservationIgnored private var browseResults: Set<NWBrowser.Result> = []
    /// Macs that turned out not to be ours (until the next pairing code).
    @ObservationIgnored private var rejected: Set<NWEndpoint> = []
    @ObservationIgnored private var directIndex = 0
    /// Dials that get no welcome in time are given up on, so the search can move on (an address
    /// from another network usually just hangs rather than failing).
    @ObservationIgnored private var dialTimeout: Timer?
    private static let directDialTimeout: TimeInterval = 5
    private static let bonjourDialTimeout: TimeInterval = 8
    /// The address being dialled directly, if this connection is a direct dial.
    @ObservationIgnored private var dialling: (host: String, port: UInt16)?
    /// Why the Mac said goodbye on the network channel, shown once it closes.
    @ObservationIgnored private var byeReason: String?
    @ObservationIgnored private var running = false

    /// Shared by every Mac's link (`CompanionClient`).
    @ObservationIgnored weak var scanner: BluetoothScanner?
    @ObservationIgnored private var bluetoothChannel: CompanionChannel?

    /// The user's setting and the Bluetooth permission, from `CompanionClient`. Off: a Bluetooth
    /// link goes, and the search goes on without it. On: Bluetooth joins the search.
    @ObservationIgnored var bluetoothAllowed = false {
        didSet { if bluetoothAllowed != oldValue { bluetoothSettingChanged() } }
    }

    /// The channel messages go over: the network once it's welcomed, else Bluetooth if that is,
    /// else the network attempt in progress.
    private var activeChannel: CompanionChannel? {
        if networkStatus == .connected { return channel }
        if bluetoothConnected { return bluetoothChannel }
        return channel
    }

    init(mac: PairedMac) {
        self.mac = mac
        self.macID = mac.id
    }

    private var key: Data? { CompanionIdentity.storedKey(mac.keyAccount) }

    /// A fresh pairing code (or a rename): new details, and another go at every address.
    func replace(_ updated: PairedMac) {
        mac = updated
        // Perhaps a new key: endpoints the old one was turned away from get another go.
        rejected = []
    }

    private func update(_ body: (inout PairedMac) -> Void) {
        var updated = mac
        body(&updated)
        guard updated != mac else { return }
        mac = updated
        onSaved?()
    }

    private func publish() {
        let newStep: Step = switch search.phase {
        case .nearby: .nearby
        case .addresses: .addresses
        case .bluetooth: .bluetooth
        case .resting: .resting
        case .idle, .connected: .idle
        }
        let newAttempt = search.isSearching ? search.cycle : 0
        let newRetry = search.phase == .resting ? search.until : nil
        if newStep != step { step = newStep }
        if newAttempt != attempt { attempt = newAttempt }
        if newRetry != retryAt { retryAt = newRetry }
    }

    // MARK: Lifecycle

    /// Opens the link and starts the search from the top. Already open: a search that's resting
    /// starts again.
    func start() {
        guard key != nil else { networkStatus = .unpaired; return }
        guard !running else {
            if !isConnected, search.phase == .resting { tryAgain() }
            return
        }
        running = true
        startBrowser()
        if channel == nil { networkStatus = localNetworkDenied ? .noLocalNetwork : .searching }
        refreshSearch()
        search.start(now: Date())
        apply()
    }

    /// "Try Again Now": a fresh round of every way of reaching the Mac, now.
    func tryAgain() {
        guard running else { return start() }
        guard !isConnected else { return }
        refreshSearch()
        search.start(now: Date())
        apply()
    }

    /// The phone joined a different network (or Wi-Fi came back): the Mac may well be reachable now.
    func networkChanged() {
        guard running, !isConnected else { return }
        tryAgain()
    }

    /// Say goodbye and drop the link, so the Mac stops being quiet straight away rather than after a timeout.
    func stop() {
        running = false
        searchTimer?.invalidate()
        searchTimer = nil
        dialTimeout?.invalidate()
        dialling = nil
        byeReason = nil
        search.stop()
        appliedPhase = .idle
        appliedCycle = 0
        if let channel {
            channel.send(.displayState(displaying: false))
            channel.send(.bye(reason: "background"))
            // Give the frames a moment to leave before cancelling.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { channel.close() }
        }
        channel = nil
        if let bluetoothChannel {
            bluetoothChannel.send(.displayState(displaying: false))
            bluetoothChannel.send(.bye(reason: "background"))
            let id = macID
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                bluetoothChannel.close()
                self?.scanner?.release(id)
            }
        }
        bluetoothChannel = nil
        bluetoothConnected = false
        scanner?.unwant(macID)
        browser?.cancel()
        browser = nil
        endpoint = nil
        endpointPending = false
        browseResults = []
        networkStatus = key == nil ? .unpaired : .off
        publish()
    }

    // MARK: The search

    /// Tells the search what there is to try right now.
    private func refreshSearch() {
        search.addressCount = mac.directAddresses.count
        search.networkUsable = !localNetworkDenied
        search.bluetoothUsable = bluetoothAllowed && scanner?.isUsable == true
    }

    /// Does what the search's phase calls for, and sets the timer for its end. Called after every change.
    private func apply() {
        defer { publish() }
        guard running else { return }
        let phase = search.phase
        let fresh = phase != appliedPhase || search.cycle != appliedCycle
        appliedPhase = phase
        appliedCycle = search.cycle

        if fresh {
            searchTimer?.invalidate()
            searchTimer = nil
            if let until = search.until {
                searchTimer = Timer.scheduledTimer(withTimeInterval: max(0.05, until.timeIntervalSinceNow), repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.phaseTimeUp() }
                }
            }
            switch phase {
            case .nearby:
                // Bonjour doesn't report a Mac it already reported: each cycle dials it again.
                pickEndpoint()
            case .addresses:
                directIndex = 0
            default:
                break
            }
        }

        // The network: Bonjour's find whenever there is one (on Bluetooth too, to move off it), the
        // saved addresses in their phase.
        if channel == nil, phase != .idle, phase != .connected(.network) {
            if endpointPending, let endpoint {
                endpointPending = false
                connect(endpoint)
            } else if phase == .addresses {
                dialNextAddress()
            }
        }

        // Bluetooth: scanning only in its phase; a channel kept only until the network is up.
        if phase == .bluetooth, bluetoothChannel == nil, let scanner {
            scanner.want(macID) { [weak self] channel in self?.bluetoothOpened(channel) }
        } else {
            scanner?.unwant(macID)
        }
        if phase == .connected(.network), let old = bluetoothChannel {
            bluetoothChannel = nil
            bluetoothConnected = false
            closeBluetooth(old, saying: "upgraded")
        }
    }

    private func phaseTimeUp() {
        searchTimer = nil
        guard running else { return }
        // Something that has got as far as talking to the Mac gets to finish (its channel has its
        // own handshake timeout).
        if (search.phase == .bluetooth && bluetoothChannel != nil) || (search.phase == .addresses && dialling != nil) {
            searchTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.phaseTimeUp() }
            }
            return
        }
        advanceSearch()
    }

    private func advanceSearch() {
        refreshSearch()
        search.advance(now: Date())
        apply()
    }

    // MARK: The network

    private func startBrowser() {
        guard browser == nil, let key else { return }
        let browser = NWBrowser(for: .bonjour(type: CompanionService.type, domain: nil),
                                using: CompanionNetwork.parameters(key: key, keyID: mac.keyID))
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated { self?.found(results) }
        }
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browser === browser else { return }
                switch state {
                case .failed:
                    // Start it again shortly; the search carries on with the other ways meanwhile.
                    browser.cancel()
                    self.browser = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                        guard let self, self.running else { return }
                        self.startBrowser()
                    }
                case .ready:
                    // Access turned on (or the first-run prompt answered): back to looking.
                    self.localNetworkAccess(denied: false)
                case .waiting(let error):
                    if Self.isLocalNetworkDenied(error) { self.localNetworkAccess(denied: true) }
                default:
                    break
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    private func localNetworkAccess(denied: Bool) {
        guard denied != localNetworkDenied else { return }
        localNetworkDenied = denied
        if channel == nil, networkStatus != .connected { networkStatus = denied ? .noLocalNetwork : .searching }
        // Allowed again: a fresh round, the network first.
        if !denied, running, !isConnected { tryAgain() }
    }

    /// Bonjour browsing reports a denied Local Network permission as DNS-SD's PolicyDenied.
    private static func isLocalNetworkDenied(_ error: NWError) -> Bool {
        if case .dns(let code) = error { return code == -65570 } // kDNSServiceErr_PolicyDenied
        return false
    }

    /// Every advertised Cadence Mac. TXT records don't always resolve (e.g. over loopback), so we
    /// don't rely on them: we try each Mac, and only ours accepts our key and answers with our Mac's id.
    private func found(_ results: Set<NWBrowser.Result>) {
        browseResults = results
        pickEndpoint()
        apply()
    }

    /// Our Mac among what Bonjour found (dialled next), or else the first not yet turned away.
    private func pickEndpoint() {
        let results = browseResults
        let ours = results.first { result in
            if case .bonjour(let txt) = result.metadata { return txt[CompanionService.macIDKey] == mac.id }
            return false
        }
        // Without our TXT match, skip Macs that announce someone else's id (another paired Mac's
        // link handles those) and Macs already found not to be ours.
        let unnamed = results.filter { result in
            if case .bonjour(let txt) = result.metadata, let id = txt[CompanionService.macIDKey] { return id == mac.id }
            return true
        }
        let candidates = ours.map { [$0.endpoint] } ?? unnamed.map(\.endpoint).filter { !rejected.contains($0) }
        endpoint = candidates.first
        endpointPending = endpoint != nil
    }

    /// Dials the next saved address this cycle; once they've all been tried, the search moves on.
    /// Some networks and Mac security tools drop multicast DNS while plain TCP still gets through.
    private func dialNextAddress() {
        guard search.phase == .addresses, channel == nil else { return }
        let addresses = mac.directAddresses
        guard directIndex < addresses.count else {
            // All tried: Bluetooth's turn, without waiting out the phase.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.search.phase == .addresses, self.channel == nil else { return }
                self.advanceSearch()
            }
            return
        }
        let address = addresses[directIndex]
        directIndex += 1
        guard let port = NWEndpoint.Port(rawValue: address.port) else { return dialNextAddress() }
        connect(.hostPort(host: NWEndpoint.Host(address.host), port: port), direct: address)
    }

    private func connect(_ endpoint: NWEndpoint, direct: (host: String, port: UInt16)? = nil) {
        guard let key, running else { return }
        if networkStatus != .connected { networkStatus = .connecting }
        let connection = NWConnection(to: endpoint, using: CompanionNetwork.parameters(key: key, keyID: mac.keyID))
        let channel = CompanionChannel(transport: NetworkTransport(connection: connection))
        self.channel = channel
        dialling = direct
        byeReason = nil
        // Given up on if the Mac hasn't welcomed it in time, so the search isn't held up by one dial.
        dialTimeout?.invalidate()
        dialTimeout = Timer.scheduledTimer(withTimeInterval: direct == nil ? Self.bonjourDialTimeout : Self.directDialTimeout,
                                           repeats: false) { [weak self, weak channel] _ in
            MainActor.assumeIsolated {
                guard let self, let channel, self.channel === channel, self.networkStatus != .connected else { return }
                channel.close(URLError(.timedOut))
            }
        }
        channel.onReady = { [weak self, weak channel] in
            guard let self, let channel else { return }
            self.sendHello(on: channel)
        }
        channel.onMessage = { [weak self] message in self?.handle(message, over: .network) }
        channel.onTraffic = { [weak self] message, direction, bytes in
            guard let self else { return }
            self.traffic?.record(kind: message.kind, direction, bytes: bytes, peer: self.macID)
        }
        channel.onClose = { [weak self, weak channel] error in
            guard let self, self.channel === channel else { return }
            self.channel = nil
            self.dialTimeout?.invalidate()
            self.dialling = nil
            let said = self.byeReason
            self.byeReason = nil
            let wasConnected = self.networkStatus == .connected
            let keyRefused: Bool = if let error = error as? NWError, case .tls = error { true } else { false }
            if keyRefused, direct == nil, !wasConnected {
                // With several Macs paired, an unnamed Bonjour result that refuses our key is another Mac.
                self.rejected.insert(endpoint)
                self.pickEndpoint()
            }
            guard self.running else { self.networkStatus = .off; return }
            if wasConnected {
                self.search.disconnected(.network, remaining: self.bluetoothConnected ? .bluetooth : nil, now: Date())
            }
            // Only a refused key or the Mac's own goodbye is worth saying: the rest is the search carrying on.
            self.networkStatus = if keyRefused, let error {
                .failed(Self.describe(error))
            } else if let said {
                .failed(said)
            } else {
                self.localNetworkDenied ? .noLocalNetwork : .searching
            }
            self.apply()
        }
        channel.start()
    }

    private func handle(_ message: CompanionMessage, over kind: CompanionTransportKind) {
        // While both are up (moving onto the network), the Bluetooth channel only finishes its
        // handshake: the network one carries everything.
        if kind == .bluetooth, networkStatus == .connected {
            guard case .welcome = message else { return }
        }
        switch message {
        case .welcome(let welcomeID, let macName):
            if kind == .bluetooth {
                guard welcomeID == mac.id else { bluetoothChannel?.close(); return }
                return bluetoothWelcomed(macName: macName)
            }
            guard welcomeID == mac.id else {
                if let endpoint { rejected.insert(endpoint) }
                pickEndpoint()
                channel?.close()
                return
            }
            dialTimeout?.invalidate()
            let dialled = dialling
            dialling = nil
            update { mac in
                if let dialled {
                    var book = mac.book()
                    book.markWorked(host: dialled.host, port: dialled.port, now: Date())
                    mac.addresses = book
                }
                mac.name = macName
            }
            networkStatus = .connected
            search.connected(.network)
            apply()
        case .features(let list):
            features = Set(list)
        case .rekey(let keyID, let key):
            // A key of this phone's own, in place of the one the Mac shared with every phone; used
            // from the next connection (this one carries on with the old one).
            guard key.count == PairingInvite.keyLength, !keyID.isEmpty else { return }
            CompanionIdentity.store(key: key, mac.keyAccount)
            update { $0.keyID = keyID }
        case .address(let hosts, let port):
            // Where the Mac is on the network we're connected over: keep it alongside the others,
            // and count it as working now.
            update { mac in
                var book = mac.book()
                // Over Bluetooth the phone isn't on that network: keep the address for later, untried.
                book.learn(hosts: hosts, port: port, now: Date(), worked: kind == .network)
                mac.addresses = book
            }
        case .bye(let reason):
            if kind == .bluetooth { bluetoothChannel?.close(); break }
            if reason != "stopped" { byeReason = reason }
            channel?.close()
        default:
            break
        }
        onMessage?(message)
    }

    func send(_ message: CompanionMessage) { activeChannel?.send(message) }

    /// Says hello again (the phone was renamed).
    func sendHello() {
        for channel in [channel, bluetoothChannel].compactMap({ $0 }) { sendHello(on: channel) }
    }

    // MARK: Bluetooth (last resort)

    /// Bluetooth turned on or off, or its permission was answered.
    func bluetoothStateChanged() {
        guard running else { return }
        refreshSearch()
        // Its phase can't use it any more: on to the next.
        if search.phase == .bluetooth, !search.bluetoothUsable, bluetoothChannel == nil { return advanceSearch() }
        apply()
    }

    /// "Use Bluetooth" (or the permission) changed.
    private func bluetoothSettingChanged() {
        guard running else { return }
        if !bluetoothAllowed, let old = bluetoothChannel {
            bluetoothChannel = nil
            let wasConnected = bluetoothConnected
            bluetoothConnected = false
            closeBluetooth(old, saying: "bluetooth off")
            if wasConnected { search.disconnected(.bluetooth, now: Date()) }
        }
        bluetoothStateChanged()
    }

    private func closeBluetooth(_ old: CompanionChannel, saying reason: String) {
        old.send(.bye(reason: reason))
        let id = macID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            old.close()
            self?.scanner?.release(id)
        }
    }

    /// The scanner opened an L2CAP channel to this Mac: run the link over it.
    private func bluetoothOpened(_ l2cap: CBL2CAPChannel) {
        guard running, bluetoothChannel == nil, let key else { scanner?.release(macID); return }
        let transport = BluetoothTransport(channel: l2cap, role: .phone(key: key, identity: CompanionKeys.identity(for: mac.keyID)))
        let channel = CompanionChannel(transport: transport)
        bluetoothChannel = channel
        channel.onReady = { [weak self, weak channel] in
            guard let self, let channel else { return }
            self.sendHello(on: channel)
        }
        channel.onMessage = { [weak self] message in self?.handle(message, over: .bluetooth) }
        channel.onTraffic = { [weak self] message, direction, bytes in
            guard let self else { return }
            self.traffic?.record(kind: message.kind, direction, bytes: bytes, peer: self.macID, over: .bluetooth)
        }
        channel.onClose = { [weak self, weak channel] _ in
            guard let self, self.bluetoothChannel === channel else { return }
            self.bluetoothChannel = nil
            let wasConnected = self.bluetoothConnected
            self.bluetoothConnected = false
            self.scanner?.release(self.macID)
            guard self.running else { return }
            if wasConnected {
                self.search.disconnected(.bluetooth, remaining: self.networkStatus == .connected ? .network : nil, now: Date())
            }
            // Still in Bluetooth's phase: apply() asks the scanner again.
            self.apply()
        }
        channel.start()
        publish()
    }

    /// The Mac welcomed us over Bluetooth.
    private func bluetoothWelcomed(macName: String) {
        update { $0.name = macName }
        bluetoothConnected = true
        search.connected(.bluetooth)
        // The network may have come up while this was connecting: then this goes straight away.
        apply()
    }

    /// Hello, with which of the Mac's keys this is and proof that this TLS session was made with it.
    private func sendHello(on channel: CompanionChannel) {
        guard var hello = hello?(), let key, let binding = channel.sessionBinding() else { return }
        hello.keyID = mac.keyID
        hello.proof = CompanionKeys.proof(key: key, binding: binding)
        channel.send(.hello(hello))
    }

    private static func describe(_ error: Error) -> String {
        if let nw = error as? NWError, case .tls = nw {
            return "The Mac didn't accept this phone's key. Scan the pairing code again from the Mac's Settings → iPhone."
        }
        return error.localizedDescription
    }
}
