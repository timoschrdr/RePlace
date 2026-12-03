import Foundation
import Testing
@testable import RePlace

struct SoundTests {
    @Test(arguments: SoundEffect.allCases) func effectsAreQuietShortAndStartAndEndInSilence(effect: SoundEffect) throws {
        let (left, right) = effect.samples()
        #expect(left.count == right.count)
        let seconds = Double(left.count) / Double(SoundEffect.sampleRate)
        #expect(seconds > 0.5 && seconds < 3)
        for channel in [left, right] {
            #expect((channel.map(abs).max() ?? 1) <= SoundEffect.volume + 1e-9)
            #expect(abs(try #require(channel.first)) < 0.001)
            #expect(abs(try #require(channel.last)) < 0.001)
        }
    }

    @Test func theWaveFileHasAHeaderThatMatchesItsData() {
        let effect = SoundEffect.locationSet
        let data = effect.waveFile()
        #expect(String(decoding: data.prefix(4), as: UTF8.self) == "RIFF")
        #expect(data.count == 44 + effect.samples().left.count * 4)
    }

    @MainActor @Test func mutedSoundsAreNotPlayed() {
        let defaults = MemoryDefaults()
        var played: [SoundEffect] = []
        let model = AppModel(defaults: defaults, notifier: .silent, sounds: SoundPlayer(play: { played.append($0) }))
        model.play(.locationSet)                                // on by default
        defaults.set(false, forKey: SoundEffect.enabledKey)
        model.play(.reset)
        defaults.set(true, forKey: SoundEffect.enabledKey)
        model.play(.arrived)
        #expect(played == [.locationSet, .arrived])
    }
}
