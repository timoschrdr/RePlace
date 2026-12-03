import Foundation

extension AppModel {
    /// Plays an effect unless the user muted the sounds.
    func play(_ effect: SoundEffect) {
        guard defaults.object(forKey: SoundEffect.enabledKey) as? Bool ?? true else { return }
        sounds.play(effect)
    }
}
