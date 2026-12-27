import Foundation
import simd

/// Every sound by name. A sound's takes are bundled as name_0.wav, name_1.wav …
extension AudioEngine {
    enum Sound: String { case spring, flywheelShot, air, bow, discShot, prime, snap, dry, reload, reloadDone, thwap, padHit, beacon, tagOut, impactSoft, impactStone, impactWood, impactMetal, impactGlass, impactPlastic, bounce, pop, puff, pickup, chest, stepGrass, stepSand, stepWood, stepHard, jump, land, slide, roll, ui, uiBack, snack, trampoline, cannon, target, whistle, near, horn, win, lose, bell, swap, noodle, fort, vacuum, supply
        static func impact(_ s: Surface) -> Sound { switch s { case .grass, .sand, .fabric, .water: return .impactSoft; case .wood: return .impactWood; case .stone: return .impactStone; case .metal: return .impactMetal; case .glass: return .impactGlass; case .plastic: return .impactPlastic } }
        static func step(_ s: Surface) -> Sound { switch s { case .grass, .fabric: return .stepGrass; case .sand, .water: return .stepSand; case .wood, .plastic: return .stepWood; case .stone, .metal, .glass: return .stepHard } }
    }
    enum Cry: String { case hurt, beaten, effort }
}
