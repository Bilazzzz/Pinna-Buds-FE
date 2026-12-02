import Foundation

func data(_ s: String) -> Data { Data(s.split(separator: " ").map { UInt8($0, radix: 16)! }) }
func hex(_ d: Data) -> String { d.map { String(format: "%02X", $0) }.joined(separator: " ") }

// nRF Connect displays the company identifier separately from the payload.
let feFrame = data("75 00 42 09 81 02 14 15 03 21 01 09 52 17 01 4B 05 3C 8B 49 00 00 00 00 FA 00 00 B2 7E AA A5 4D 00 4E 64 64 00 01 44")
let feIdentity = AdvertisementDecoder.identity(localName: nil, peripheralName: nil, manufacturer: feFrame)
precondition(feIdentity.model.id == "budsfe" && feIdentity.manufacturerID == 0x0075 && feIdentity.likelyBuds)
precondition(AdvertisementDecoder.identity(localName: "My earbuds", peripheralName: "Galaxy Buds FE", manufacturer: nil).model.id == "budsfe")
precondition(AdvertisementDecoder.identity(localName: "Buds FE", peripheralName: nil, manufacturer: nil).model.id == "budsfe")
precondition(AdvertisementDecoder.identity(localName: nil, peripheralName: nil, manufacturer: data("75 00 01 02")).likelyBuds == false)
precondition(BudsModel.detect(modelNumber: "SM-R400N").id == "budsfe")
precondition(AdvertisementDecoder.modelColorID(feFrame) == 0x014B)
let feBattery = AdvertisementDecoder.decode(feFrame)
precondition(feBattery?.caseLevel == 78 && feBattery?.a == 100 && feBattery?.b == 100)
var feWithoutCase = feFrame
feWithoutCase[33] = 0x65
feWithoutCase[34] = 0x63
feWithoutCase[35] = 0x62
let partialFE = AdvertisementDecoder.decode(feWithoutCase)
precondition(partialFE?.caseLevel == nil && partialFE?.a == 99 && partialFE?.b == 98)

let feModel = feIdentity.model
precondition(feModel.controlPeerIndex(names: ["Galaxy Buds3 FE", "Galaxy Buds FE"], selectedName: "Buds FE") == 1)
precondition(feModel.controlPeerIndex(names: ["Buds FE", "Galaxy Buds FE"], selectedName: "Buds FE") == 0)
precondition(feModel.controlPeerIndex(names: ["Buds FE", "Buds FE"], selectedName: "Buds FE") == nil)
precondition(feModel.controlPeerIndex(names: ["Galaxy Buds3 FE", nil], selectedName: "Buds FE") == nil)
precondition(feModel.controlPeerIndex(names: ["Buds FE"], selectedName: "Studio earbuds") == nil)

// Real 39-byte merged advertisement + scan response from the inspected Buds3 Pro.
let frame = data("75 00 42 09 81 02 14 15 03 21 01 08 A2 0C 01 54 06 3C 00 00 00 00 00 00 00 00 00 5A 1E 77 C3 08 00 2C 58 58 00 03 14")
let token = data("5A 1E 77 C3 08 00")

precondition(frame.count == 39)
precondition(AdvertisementDecoder.isBudsFrame(frame))
precondition(AdvertisementDecoder.learnedToken(from: frame) == token)

let full = AdvertisementDecoder.decode(frame)!
precondition(full.caseLevel == 44 && full.a == 88 && full.b == 88)
precondition(full.status == 0x00)
precondition(full.suffix == [0x00, 0x03, 0x14])
precondition(full.token == token)
precondition(full.batteryCount == 3 && !full.partial && full.hasBatteryValues)
precondition(full.validBatteryCount == 3)
precondition(full.rawValues == [44, 88, 88])

// Bit-7 charging is an unverified diagnostics candidate only.
precondition(AdvertisementDecoder.chargingCandidate(0x2C) == nil)
precondition(AdvertisementDecoder.chargingCandidate(0xFF) == nil)
precondition(AdvertisementDecoder.chargingCandidate(0x80) == 0)
precondition(AdvertisementDecoder.chargingCandidate(0xE4) == 100)
precondition(AdvertisementDecoder.chargingCandidate(0xE5) == nil)

// Each percentage is independently optional; >100 is "unavailable", not a flag.
for index in [33, 34, 35] {
    var b = [UInt8](frame); b[index] = 255
    let p = AdvertisementDecoder.decode(Data(b))!
    let values = [p.caseLevel, p.a, p.b]
    precondition(values[index - 33] == nil)
    precondition(p.validBatteryCount == 2)
    for other in 0..<3 where other != index - 33 { precondition(values[other] != nil) }
}

var b = [UInt8](frame)
b[33] = 255; b[35] = 255
let leftOnly = AdvertisementDecoder.decode(Data(b))!
precondition(leftOnly.caseLevel == nil && leftOnly.a == 88 && leftOnly.b == nil)
b[34] = 0
precondition(AdvertisementDecoder.decode(Data(b))?.a == 0)
b[34] = 255
let none = AdvertisementDecoder.decode(Data(b))!
precondition(none.a == nil && none.b == nil && none.caseLevel == nil && !none.hasBatteryValues)
precondition(none.validBatteryCount == 0)

// A raw byte of 0x80|percent stays "unavailable" for the real values and only
// shows up as a charging candidate in diagnostics.
var charging = [UInt8](frame)
charging[34] = 0xE4
let candidateFrame = AdvertisementDecoder.decode(Data(charging))!
precondition(candidateFrame.a == nil && candidateFrame.validBatteryCount == 2)
precondition(candidateFrame.rawValues == [44, 0xE4, 88])
precondition(AdvertisementDecoder.chargingCandidate(candidateFrame.rawValues[1]) == 100)

// Advertising-only frame: still recognised as Buds, but no battery block.
let advertisingOnly = Data(frame.prefix(26))
precondition(AdvertisementDecoder.isBudsFrame(advertisingOnly))
precondition(AdvertisementDecoder.decode(advertisingOnly) == nil)
precondition(AdvertisementDecoder.learnedToken(from: advertisingOnly) == nil)

// Learned identity finds the same block when the blob is shifted or reordered.
let shifted = Data(frame.prefix(26)) + Data([0xAA, 0xBB]) + Data(frame[26...])
precondition(shifted.count == 41)
let shiftedDecoded = AdvertisementDecoder.decode(shifted, tokens: [token])!
precondition(shiftedDecoded.caseLevel == 44 && shiftedDecoded.a == 88 && shiftedDecoded.b == 88)
precondition(shiftedDecoded.frameLength == 41 && shiftedDecoded.batteryCount == 3)
precondition(AdvertisementDecoder.decode(shifted) == nil)

// A coincidental token match in the advertising tail must not hide the real
// block near the end of the blob.
let earlyToken = Data(frame.prefix(15)) + token + Data(frame[21...])
precondition(earlyToken.count == 39)
let earlyDecoded = AdvertisementDecoder.decode(earlyToken, tokens: [token])!
precondition(earlyDecoded.caseLevel == 44 && earlyDecoded.a == 88 && earlyDecoded.b == 88)
precondition(earlyDecoded.batteryCount == 3)

// Bootstrapping without a learned token: a shortened scan response keeps the
// block at the observed offset and still decodes the values it carries.
let oneValueFrame = Data(frame.prefix(26)) + data("00") + token + data("2C") + data("00 03 14")
precondition(oneValueFrame.count == 37)
let oneValue = AdvertisementDecoder.decode(oneValueFrame)!
precondition(oneValue.caseLevel == 44 && oneValue.a == nil && oneValue.b == nil)
precondition(oneValue.batteryCount == 1 && oneValue.partial && oneValue.token == token)

let twoValueFrame = Data(frame.prefix(26)) + data("00") + token + data("2C 58") + data("00 03 14")
precondition(twoValueFrame.count == 38)
let twoValues = AdvertisementDecoder.decode(twoValueFrame)!
precondition(twoValues.caseLevel == 44 && twoValues.a == 88 && twoValues.b == nil)
precondition(twoValues.batteryCount == 2 && twoValues.partial && twoValues.token == token)

// A learned identity also wins when the trailing bytes are not the known
// 00 03 14 suffix; the decoder must not drop the frame because of it.
let otherSuffix = Data(frame.prefix(26)) + data("00") + token + data("2C 58 58") + data("01 07 22")
let tolerant = AdvertisementDecoder.decode(otherSuffix, tokens: [token])!
precondition(tolerant.caseLevel == 44 && tolerant.a == 88 && tolerant.b == 88)
precondition(tolerant.suffix == [0x01, 0x07, 0x22])
precondition(AdvertisementDecoder.decode(otherSuffix) == nil)

// Without a learned identity only the canonical block positions are accepted.
for n in 0..<frame.count { precondition(AdvertisementDecoder.decode(Data(frame.prefix(n))) == nil) }
b = [UInt8](frame); b[36] = 1
precondition(AdvertisementDecoder.decode(Data(b)) == nil)
precondition(AdvertisementDecoder.decode(frame + Data([0])) == nil)
precondition(AdvertisementDecoder.decode(data("75 00 42 09 81 02 14 15 03 21 02 08 A2 0C 01 54 06 3C 00 00 00 00 00 00 00 00 00 5A 1E 77 C3 08 00 2C 58 58 00 03 14")) == nil)
precondition(!AdvertisementDecoder.isBudsFrame(data("4C 00 42 09 81 02 14 15 03 21 01")))
precondition(!AdvertisementDecoder.isBudsFrame(Data()))

// MARK: - Protocol (Pinna 1.0)

func frameHex(_ d: Data) -> String { hex(d) }

// Frames verified by ear on SM-R630 over the BLE data path.
precondition(frameHex(BudsCommand.noise(.off).frame) == "FD 04 00 78 00 F0 81 DD")
precondition(frameHex(BudsCommand.noise(.anc).frame) == "FD 04 00 78 01 D1 91 DD")
precondition(frameHex(BudsCommand.noise(.ambient).frame) == "FD 04 00 78 02 B2 A1 DD")
precondition(frameHex(BudsCommand.noise(.adaptive).frame) == "FD 04 00 78 03 93 B1 DD")
precondition(FrameCodec.crc16([0x26]) == 0x44A4)
precondition(frameHex(FrameCodec.encode(id: 0x26)) == "FD 03 00 26 A4 44 DD")
precondition(frameHex(FrameCodec.encode(id: 0x88, payload: data("01 01 22"))) == "FD 06 00 88 01 01 22 DA 58 DD")
precondition(frameHex(FrameCodec.encode(id: 0x78, payload: data("01"), response: true)) == "FD 04 10 78 01 D1 91 DD")
precondition(FrameCodec.encode(id: 0x78, payload: data("01"), legacy: true).first == 0xFE)
precondition(FrameCodec.encode(id: 0x78, payload: data("01"), legacy: true).last == 0xEE)

// Strict decode: wrong markers, CRC or fragments are rejected.
precondition(FrameCodec.decode(data("FD 04 00 78 01 D1 91 DD"))?.id == 0x78)
precondition(FrameCodec.decode(data("FD 04 00 78 02 D1 91 DD")) == nil)
precondition(FrameCodec.decode(data("FD 04 00 78 01 D1 91 EE")) == nil)
precondition(FrameCodec.decode(data("FD 04 20 78 01 D1 91 DD")) == nil)
precondition(FrameCodec.decode(data("FD 04 90 88 00 31 92 DD"))?.isResponse == true)

// Real RFCOMM frames from SM-R630 (fw R630XXU0AZG2).
let realStatus = data("FD 40 00 61 04 08 64 64 01 01 33 4A 00 01 FF 22 00 00 54 01 54 01 07 00 04 C5 00 04 00 10 00 01 00 00 11 02 00 00 00 00 00 00 00 00 00 00 00 00 00 00 01 00 00 01 00 02 00 01 FF 01 01 00 00 00 00 2C 5A DD")
precondition(FrameCodec.decode(realStatus)?.id == 0x61)
let realNoise = data("FD 0B C0 77 00 33 01 00 0C 05 02 02 3D 3C DD")
precondition(FrameCodec.decode(realNoise)?.payload.count == 8)

// Payload layouts from Samsung's Buds3 Pro Manager plugin.
precondition(BudsCommand.ancOneEarbud(true, padded: true).payload == data("00 00 01"))
precondition(BudsCommand.ancOneEarbud(true, padded: false).payload == data("01"))
precondition(BudsCommand.seamless(true).payload == data("00"))
precondition(BudsCommand.inEarCalls(true).payload == data("00"))
precondition(BudsCommand.ancLevel(9, levels: 5).payload == data("04"))
precondition(BudsCommand.ambientLevel(-2, levels: 3).payload == data("00"))
precondition(BudsCommand.balance(40).payload == data("20"))
var touch = TouchSettings()
touch.enabled = false
precondition(BudsCommand.touch(touch, layout: .advancedLighting).payload == data("01 00 00 00 01 01 01 00 01 00"))
precondition(BudsCommand.touch(TouchSettings(), layout: .advancedLighting).payload == data("01 01 01 01 01 01 01 01 01 00"))
precondition(BudsCommand.touch(touch, layout: .advanced).payload == data("00 01 01 01 01 01 01"))
precondition(BudsCommand.touch(touch, layout: .single).payload == data("01"))

// Pinch-and-hold noise modes (0x79): left ANC+off, right ambient+off.
let buds3Pro = BudsModel.detect(modelNumber: "SM-R630")
precondition(frameHex(BudsCommand.touchHoldNoiseModes(left: [.anc, .off], right: [.ambient, .off],
                                                      for: buds3Pro).frame) == "FD 05 00 79 0C 05 51 53 DD")
// Buds FE uses three booleans per earbud. The bits above are for a different firmware.
precondition(frameHex(BudsCommand.touchHoldNoiseModes(left: [.anc, .off], right: [.ambient, .off],
                                                      for: feModel).frame) == "FD 09 00 79 01 00 01 00 01 01 A9 BF DD")
precondition(BudsCommand.touchHoldNoiseModes(left: [.anc, .ambient], right: [.anc, .ambient],
                                            for: feModel).payload == data("01 01 00 01 01 00"))
precondition(BudsCommand.noiseModeMask([.anc, .off, .adaptive, .ambient]) == 0x0F)

// Six SM-R400 presets, cross-checked with GalaxyBudsClient's SPP encoder.
let feEqualizerFrames = [
    "FD 04 00 86 00 3E B1 DD", "FD 04 00 86 01 1F A1 DD", "FD 04 00 86 02 7C 91 DD",
    "FD 04 00 86 03 5D 81 DD", "FD 04 00 86 04 BA F1 DD", "FD 04 00 86 05 9B E1 DD"
]
for (preset, packet) in feEqualizerFrames.enumerated() {
    precondition(BudsCommand.equalizer(preset).frame == data(packet))
}
precondition(!feModel.has(.customEqualizer))

// GalaxyBudsClient's BudsFe_rev2.bin contains the FE Extended Status reply.
let feStatus = data("FD 31 10 61 02 06 3A 59 01 00 11 00 00 00 8F 33 00 00 4A 01 4A 01 03 00 04 65 00 01 00 10 00 00 01 01 11 03 00 00 00 00 E8 03 00 00 9D 0E 1D 00 50 00 C2 CF DD")
var feReplies = BudsFEReplyStream()
precondition(feReplies.receive(Data(feStatus.prefix(6))).isEmpty)
precondition(feReplies.receive(Data(feStatus.dropFirst(6))) == [.equalizerStatus(0)])
let eqAck = FrameCodec.encode(id: 0x42, payload: data("86 05"), response: true)
precondition(feReplies.receive(feStatus + eqAck) == [.equalizerStatus(0), .equalizerAcknowledged(5)])
var badStatus = feStatus
badStatus[13] = 3 // Deliberately break the CRC.
precondition(feReplies.receive(badStatus + feStatus) == [.equalizerStatus(0)])
precondition(feReplies.receive(BudsCommand.equalizer(3).frame).isEmpty)
precondition(feReplies.receive(FrameCodec.encode(id: 0x61, payload: Data(repeating: 0, count: 18))).isEmpty)
precondition(feReplies.receive(FrameCodec.encode(id: 0x63, payload: Data(repeating: 0, count: 10), response: true)) == [.version])
precondition(BudsCommand(0x63, [], "VERSION_INFO").frame == data("FD 03 00 63 C5 5C DD"))

// Custom equalizer (0x89): [9, bands…], signed −10…+10, clamped.
precondition(frameHex(BudsCommand.customEqualizer([1, -1, 0, 0, 0, 0, 0, 0, 14]).frame) == "FD 0D 00 89 09 01 FF 00 00 00 00 00 00 0A 45 08 DD")
precondition(BudsCommand.equalizer(6).payload == data("06"))
precondition(BudsModel.detect(modelNumber: "SM-R630").has(.customEqualizer))

// Model detection.
precondition(BudsModel.detect(modelNumber: "SM-R630").id == "buds3pro")
precondition(BudsModel.detect(modelNumber: "SM-R530").id == "buds3")
precondition(BudsModel.detect(modelNumber: nil, name: "Galaxy Buds3 Pro (A1B2)").id == "buds3pro")
precondition(BudsModel.detect(modelNumber: nil, name: "Buds3 (A1B2)").id == "buds3")
precondition(BudsModel.detect(modelNumber: nil, name: "My Earbuds").id == "unknown")
precondition(BudsModel.detect(colorID: 340).id == "buds3pro")
precondition(AdvertisementDecoder.modelColorID(frame) == 340)
precondition(Set(BudsModel.all.map(\.id)).count == BudsModel.all.count)
for m in BudsModel.all { precondition(m.noiseModes.first == .off) }

// Battery merge: the newest change wins; re-reads of an old value don't count.
let t0 = Date(timeIntervalSince1970: 0)
var merge = BatteryMerge()
merge.set(.gatt, BatteryMerge.caseRole, 43, now: t0)
precondition(merge.value(BatteryMerge.caseRole) == 43)
merge.set(.adv, BatteryMerge.caseRole, 60, now: t0 + 10)        // open case broadcasts fresh level
precondition(merge.value(BatteryMerge.caseRole) == 60)
merge.set(.gatt, BatteryMerge.caseRole, 43, now: t0 + 20)       // periodic re-read, unchanged
precondition(merge.value(BatteryMerge.caseRole) == 60)
merge.clear(.gatt)
precondition(!merge.hasGATT)
merge.set(.gatt, BatteryMerge.caseRole, 43, now: t0 + 30)       // reconnect, same stale value
precondition(merge.value(BatteryMerge.caseRole) == 60)
merge.set(.gatt, BatteryMerge.caseRole, 59, now: t0 + 40)       // real change
precondition(merge.value(BatteryMerge.caseRole) == 59)
merge.set(.gatt, BatteryMerge.left, 255, now: t0)               // unavailable
precondition(merge.value(BatteryMerge.left) == nil)
merge.set(.adv, BatteryMerge.right, 100, now: t0)
precondition(merge.value(BatteryMerge.right) == 100 && merge.hasGATT)

// Low battery: once at 15 %, not again until charged above 20 %.
var watch = LowBatteryWatch()
precondition(!watch.shouldAlert(BatteryMerge.left, 16))
precondition(watch.shouldAlert(BatteryMerge.left, 15))
precondition(!watch.shouldAlert(BatteryMerge.left, 14))
precondition(!watch.shouldAlert(BatteryMerge.left, 18))
precondition(!watch.shouldAlert(BatteryMerge.left, 15))
precondition(watch.shouldAlert(BatteryMerge.right, 9))          // per earbud
precondition(!watch.shouldAlert(BatteryMerge.left, 21))
precondition(watch.shouldAlert(BatteryMerge.left, 15))
precondition(!watch.shouldAlert(BatteryMerge.left, nil))

// Battery history: record changes, plus a heartbeat every 10 min.
let h0 = Date(timeIntervalSince1970: 1_700_000_000)
func sample(_ minutes: Double, _ l: Int?, _ r: Int? = nil, _ c: Int? = nil) -> BatterySample {
    BatterySample(time: h0 + minutes * 60, left: l, right: r, caseLevel: c)
}
precondition(BatteryStats.shouldRecord(sample(0, 80), after: nil))
precondition(!BatteryStats.shouldRecord(sample(0, nil), after: nil))
precondition(!BatteryStats.shouldRecord(sample(5, 80), after: sample(0, 80)))
precondition(BatteryStats.shouldRecord(sample(5, 79), after: sample(0, 80)))
precondition(BatteryStats.shouldRecord(sample(10, 80), after: sample(0, 80)))
precondition(!BatteryStats.shouldRecord(sample(0, 79), after: sample(0, 80)))   // same second

// Compact file format round-trips, unknown stays unknown.
let stored = [sample(0, 80, nil, 44), sample(3, 79, 81, nil)]
let decoded = try! JSONDecoder().decode([BatterySample].self, from: JSONEncoder().encode(stored))
precondition(decoded == stored)
precondition(String(data: try! JSONEncoder().encode([sample(0, 80, nil, 44)]), encoding: .utf8) == "[[1700000000,80,-1,44]]")

// Runs break on a gap over 30 min and on a missing value.
let gappy = [sample(0, 90), sample(10, 89), sample(50, 88), sample(55, nil), sample(60, 87)]
precondition(BatteryStats.runs(gappy, .left).map(\.count) == [2, 1, 1])

// Drain: 100 % in the open case for an hour (charging), then 1 % every 4 min = 15 %/h.
var day: [BatterySample] = [sample(0, 97), sample(20, 98), sample(40, 99), sample(60, 100)]
for i in 1...20 { day.append(sample(60 + Double(i) * 4, 100 - i)) }
let rate = BatteryStats.drainPerHour(day, .left)!
precondition(abs(rate - 15) < 0.01, "rate \(rate)")
let est = BatteryStats.estimate(day, .left)!
precondition(est.level == 80 && !est.charging)
precondition(abs(est.remaining! - 80.0 / 15 * 3600) < 1)
precondition(BatteryStats.drainPerHour(Array(day.prefix(7)), .left) == nil)   // 2 % is not enough
precondition(BatteryStats.estimate(day, .right) == nil)
// Back in the case: a rise means charging, no time left.
day.append(sample(150, 81))
precondition(BatteryStats.estimate(day, .left)!.charging)
precondition(BatteryStats.estimate(day, .left)!.remaining == nil)
precondition(abs(BatteryStats.drainPerHour(day, .left)! - 15) < 0.01)

// Chart points: thinned per bucket, each run keeps its first and last point.
let pts = BatteryStats.chartPoints(day, .left, from: h0, to: h0 + 86400, maxPoints: 24)   // 1 h buckets
precondition(pts.first!.level == 97 && pts.last!.level == 81)
precondition(pts.count < day.count && Set(pts.map { $0.run }) == [0])

// Guided test: unique ids, report marks, only features the model has.
for m in BudsModel.all + [.unknown] {
    let tests = FeatureTest.all(for: m)
    precondition(Set(tests.map { $0.id }).count == tests.count)
    for t in tests { precondition(Set(t.steps.map { $0.label }).count == t.steps.count) }
}
let core = BudsModel.detect(modelNumber: nil, name: "Galaxy Buds Core")
precondition(core.id == "budscore" && !FeatureTest.all(for: core).contains { $0.kind == .adaptive || $0.kind == .lighting })
let testReport = FeatureTest.report(core, modelNumber: nil, firmware: nil, results: ["anc": true, "find": false])
precondition(testReport.contains("✅ ANC (anc)") && testReport.contains("❌ Find earbuds (find)") && testReport.contains("▫️ Ambient (ambient)"))

print("Pinna protocol, model and advertisement tests passed")
