//
//  HoverboardReaction.swift
//  Sedactive
//

import Foundation
import RealityKit
import UIKit

/// A hoverboard's own energy system answering its player's verdict (Kevin, 18 November 2026:
/// board-integrated, then an impact pass the same day). Presentation only: it reads a shown CLEAR
/// or HIT and moves nothing judged. The board's X stays its ride (`LateralSteering`), its deck top
/// stays under the feet, and the lane never moves.
///
/// Everything belongs to the board (`PlayerHoverboard.usdz`) and lives in its model's space: the
/// raised rim ring, its four rim plates, the emblem "sun" core, the light bars, the deck's circuit
/// lines, chevrons and groove, the vent slots and the thrusters (their materials), the thrusters'
/// light on the floor, and three thin layers built from the rim's own outline:
/// - the rim's energy skin (`RimOutline.segment`), 1 mm off the rim, lit segment by segment;
/// - the energy field (`RimOutline.field`), a low translucent curtain rising from the rim lip:
///   the board's glow, since RealityKit draws no bloom here;
/// - HIT only, short jagged discharges that start and end on the rim lip (`RimOutline.arc`).
///
/// - CLEAR (PERFECT!'s gold): the core ignites on the first frame, a gold charge races from the
///   core round both sides of the ring (0.14 s), the whole system flashes warm white for two frames
///   and holds a radiant gold peak with the field standing tall, then releases through gold and
///   amber to idle. Charge → golden peak → release → idle.
/// - HIT (ZAPPED!'s coral-red, hot pink and its white-hot flash): a white-hot flash on the first
///   frame, the ring and field in full coral-red with four arcs crackling over the rim, a surge
///   running round the ring while the rest flickers, a short dead gap, a secondary coral jolt
///   with hot-pink arcs, then a brownout and reboot. Shock → surge → unstable flicker → recovery.
/// UNAVAILABLE gets none. A new reaction restarts the board's one reaction (never stacks).
///
/// Game-feel pass (19 November 2026): the board itself reacts, not just its paint.
/// - Physical: a cosmetic lift, pitch, roll and yaw of the board alone (`Pose.lift` etc.); the
///   rider rides the same lift (`RobotAvatarLayer`), so the feet stay planted. The board's X, its
///   ride, steering, collision and every judged position are untouched.
/// - The hull (deck, band, frames, pods) takes the energy too: warm gold for CLEAR, scorched dark
///   with a red smoulder for HIT (which also lifts the red's contrast against the purple).
/// - A board-shaped energy ring (`pulse`) expands from the rim at the peak, the field stands
///   taller (`fieldScale`), and spark bursts (`sparkBursts`) leave the rim and thrusters.
/// - HIT's arcs are big, glowing, camera-facing bolts, two of them climbing from the thrusters up
///   the end caps to the rim, with residual sputters through the system failure.
nonisolated enum HoverboardReaction: Equatable, Sendable {
    case clear, hit

    /// One short beat each.
    var duration: Double { self == .clear ? 0.72 : 0.62 }

    /// The rim's segment count: the ring lights segment by segment (a radar sweep).
    static let segments = 32
    /// Where HIT's discharges strike: the rim's front left and right (0, 1), over each end (2, 3),
    /// and up each end cap from the thrusters to the rim (4, 5).
    static let arcSites = 6
    /// Shapes per site (the current changes shape on twos).
    static let arcVariants = 4

    /// One energy channel's state: `energy` 0 is the authored look, 1 the peak; below 0 the
    /// authored lights dim (HIT's brownout). `heat` picks the colour from deep (0) to the
    /// white-hot highlight (1).
    struct Glow: Equatable, Sendable {
        var energy: Float = 0
        var heat: Float = 0

        /// The step the materials use (a few material swaps per reaction, never one per frame).
        var level: Int {
            energy >= 0 ? Int((min(1, energy) * 12).rounded()) : -Int((min(0.8, -energy) * 10).rounded())
        }
        var tone: Int { Int((max(0, min(1, heat)) * 3).rounded()) }
        /// The energy field's opacity step (0 hidden … 8).
        var fieldLevel: Int { Int((max(0, min(1, energy)) * 8).rounded()) }
    }

    /// One frame of a reaction (the rim's segments, field and arcs have their own functions).
    struct Pose: Equatable, Sendable {
        /// Roll, pitch and yaw of the board alone (radians); the deck drops by a roll's or pitch's
        /// rise under the feet.
        var roll: Float = 0
        var pitch: Float = 0
        var yaw: Float = 0
        /// The board's cosmetic lift (metres, lane space; + up). The rider rides the same lift.
        var lift: Float = 0
        /// The board's hull: deck, band, frames and pods.
        var hull = Glow()
        /// The emblem's sun and disc.
        var core = Glow()
        /// The four plates set into the rim.
        var plates = Glow()
        /// The deck's circuit lines, chevrons and the groove inside the rim.
        var circuit = Glow()
        /// The light bars on the band.
        var bars = Glow()
        /// The vent slots, the thrusters and their light on the floor.
        var vents = Glow()
    }

    /// One HIT discharge: where on the rim, which shape, and whether it is the secondary one.
    struct Arc: Equatable, Sendable {
        var site: Int
        var variant: Int
        var secondary: Bool
    }

    // MARK: Timing

    /// CLEAR: the charge meets at the back, flashes warm white, then holds the gold peak.
    static let meet = 0.14
    static let flashEnd = 0.18
    static let peakEnd = 0.26
    /// Where the rim's front and back plates sit, as `frontDistance` (35°/145°/215°/325° round the outline).
    static let frontPlates: Float = 0.306
    static let backPlates: Float = 0.694
    /// HIT: the white-hot flash, the full coral surge, the unstable flicker, a dead gap, the
    /// secondary discharge, then the brownout and reboot.
    static let flashOut = 0.035
    static let surgeEnd = 0.07
    static let disruptEnd = 0.21
    static let dischargeStart = 0.25
    static let dischargeEnd = 0.32
    /// HIT: the system failure (radar dark, hover sagging), then the reboot.
    static let rebootStart = 0.5
    /// CLEAR: a brief residual shimmer after the release.
    static let shimmerStart = 0.42, shimmerEnd = 0.62
    /// Largest cosmetic lift either way (metres): the board and its rider together.
    static let maximumLift: Float = 0.04

    /// The pose at `tau` seconds (pure, deterministic). Reduce Motion: no sweep, flicker, arcs,
    /// brownout or shudder; every light fades up to its colour and back.
    func pose(at tau: Double, reduceMotion: Bool) -> Pose {
        var p = Pose()
        guard tau >= 0, tau < duration else { return p }
        if reduceMotion {
            let glow = calm(tau)
            p.core = glow; p.plates = glow; p.circuit = glow; p.bars = glow; p.vents = glow
            p.hull = Glow(energy: 0.6 * glow.energy, heat: glow.heat)
            return p
        }
        if self == .clear {
            let flash = Glow(energy: 1, heat: 1), gold = Glow(energy: 1, heat: 0.4)
            let peak = tau >= Self.meet && tau < Self.peakEnd ? (tau < Self.flashEnd ? flash : gold) : nil
            p.core = peak ?? (tau < 0.05 ? flash : tau < Self.meet ? Glow(energy: 0.9, heat: 0.4)
                : cool(tau, from: Self.peakEnd, to: duration, heat: 0.4))
            let h = Self.sweepHead(tau)
            p.plates = peak ?? (tau < Self.meet ? (h >= Self.backPlates ? Glow(energy: 1, heat: 0.7)
                : h >= Self.frontPlates ? Glow(energy: 0.85, heat: 0.4) : Glow())
                : cool(tau, from: Self.peakEnd, to: duration - 0.04, heat: 0.4))
            p.bars = peak ?? (tau < Self.meet ? Glow(energy: Float(0.65 + 0.3 * tau / Self.meet), heat: 0.4)
                : cool(tau, from: Self.peakEnd, to: duration - 0.06, heat: 0.4))
            // The charge floods from the ring into the deck as it meets at the back.
            p.circuit = peak ?? (tau < 0.05 ? Glow()
                : tau < Self.meet ? Glow(energy: Float(0.75 * Self.smooth(0.05, Self.meet, tau)), heat: 0.4)
                : cool(tau, from: Self.peakEnd, to: duration - 0.1, heat: 0.4))
            p.vents = peak ?? (tau < 0.04 ? Glow()
                : tau < Self.meet ? Glow(energy: Float(0.7 * Self.smooth(0.04, Self.meet, tau)), heat: 0.4)
                : cool(tau, from: Self.peakEnd, to: duration, heat: 0.4))
            // The hull warms with the charge and glows gold through the peak.
            p.hull = tau < Self.meet ? Glow(energy: Float(0.45 * Self.smooth(0.03, Self.meet, tau)), heat: 0.4)
                : tau < Self.flashEnd ? Glow(energy: 0.85, heat: 0.7)
                : tau < Self.peakEnd ? Glow(energy: 0.75, heat: 0.4)
                : cool(tau, from: Self.peakEnd, to: duration - 0.12, heat: 0.4, floor: 0.17)
            // Power surge: a short crouch as the charge gathers, a buoyant lift at the burst, then
            // a damped settle (two soft bobs), nose rising with the lift.
            let lift = Self.clearLift(tau)
            p.lift = lift
            p.pitch = -0.6 * lift
            p.roll = Float(0.012 * exp(-max(0, tau - Self.meet) / 0.12) * sin(2 * .pi * 5 * max(0, tau - Self.meet)))
        } else {
            let motion = Self.hitMotion(tau)
            p.roll = motion.roll; p.yaw = motion.yaw; p.pitch = motion.pitch; p.lift = motion.lift
            // Scorched: the hull darkens with a red smoulder through the overload, then cools.
            p.hull = tau < Self.flashOut ? Glow(energy: 0.9, heat: 1)
                : Glow(energy: Float(Self.smooth(Self.flashOut, 0.09, tau) * (1 - Self.smooth(0.4, duration - 0.02, tau))), heat: 0)
            if tau < Self.surgeEnd {
                // The shock lands on frame one: white-hot, then the full coral-red surge.
                let surge = tau < Self.flashOut ? Glow(energy: 1, heat: 1) : Glow(energy: 1, heat: 0)
                p.core = surge; p.plates = surge; p.circuit = surge; p.bars = surge; p.vents = surge
            } else if tau < Self.dischargeStart {
                // Instability on twos (12 Hz), each channel out of step; mostly red, a pink accent.
                let k = min(5, max(0, Int((tau - Self.surgeEnd) * 12)))
                p.core = Self.stutter(k, [(1, 0.4), (0.15, 0), (0.95, 0), (-0.3, 0), (0.7, 0.4), (0.2, 0)])
                p.bars = Self.stutter(k, [(-0.5, 0), (1, 0), (0.2, 0), (0.9, 0.4), (-0.45, 0), (0.4, 0)])
                p.circuit = Self.stutter(k, [(0.9, 0), (0.3, 0), (0.85, 0.4), (0.1, 0), (0.5, 0), (0, 0)])
                p.plates = Self.stutter(k, [(0.9, 0.4), (0.25, 0), (1, 0), (0.35, 0), (0.6, 0.7), (0.1, 0)])
                p.vents = Self.stutter(k, [(0.8, 0), (-0.3, 0), (0.7, 0), (0.1, 0), (0.4, 0), (0, 0)])
            } else if tau < Self.dischargeEnd {
                // The secondary discharge: one more coral jolt through everything (its arcs hot pink).
                let jolt = tau < Self.dischargeStart + 0.035 ? Glow(energy: 1, heat: 0.4) : Glow(energy: 0.6, heat: 0)
                p.core = jolt; p.plates = jolt; p.circuit = jolt; p.bars = jolt; p.vents = jolt
            } else {
                // System failure: brownout while the hover sags, then the core tries to reboot
                // (two red blinks) and the lights come back to idle.
                let reboot = Glow(energy: Float(-0.6 * (1 - Self.smooth(Self.rebootStart, duration, tau))), heat: 0)
                p.bars = reboot; p.vents = reboot
                let blink = (tau >= Self.rebootStart && tau < Self.rebootStart + 0.03) || (tau >= 0.555 && tau < 0.59)
                p.core = blink ? Glow(energy: 0.7, heat: 0) : reboot
            }
        }
        return p
    }

    /// The rim's segment `index` at `tau` (0 is the authored rim).
    func segment(_ index: Int, at tau: Double, reduceMotion: Bool) -> Glow {
        guard tau >= 0, tau < duration else { return Glow() }
        if reduceMotion { return calm(tau) }
        let d = Self.frontDistance(index)
        if self == .clear {
            if tau < Self.meet {
                let h = Self.sweepHead(tau)
                if d <= h {
                    // A white-hot head with the gold charge filling the ring behind it.
                    let behind = Double(h - d)
                    return Glow(energy: Float(0.7 + 0.3 * exp(-behind / 0.1)), heat: Float(0.33 + 0.67 * exp(-behind / 0.06)))
                }
                return d - h < 0.07 ? Glow(energy: 0.4, heat: 1) : Glow()
            }
            if tau < Self.flashEnd { return Glow(energy: 1, heat: 1) }
            if tau < Self.peakEnd { return Glow(energy: 1, heat: 0.4) }
            // A brief residual shimmer: a few segments glint gold as the ring cools.
            if tau >= Self.shimmerStart && tau < Self.shimmerEnd,
               Self.hash(index, Int(tau * 24) / 2 &+ 89) > 0.78 { return Glow(energy: 0.55, heat: 0.7) }
            return cool(tau, from: Self.peakEnd, to: duration - 0.08, heat: 0.4)
        }
        if tau < Self.surgeEnd { return tau < Self.flashOut ? Glow(energy: 1, heat: 1) : Glow(energy: 1, heat: 0) }
        let step = Int(tau * 24) / 2
        if tau < Self.disruptEnd {
            // The surge runs from the struck front round both sides to the back, white-hot and
            // jagged at its head; the ring behind it flickers red, the ring ahead is starved.
            let r = Float((tau - Self.surgeEnd) / (Self.disruptEnd - Self.surgeEnd))
            if abs(d - r) < 0.1 { return Self.hash(index, step &+ 3) > 0.3 ? Glow(energy: 1, heat: Self.hash(index, step) > 0.5 ? 1 : 0.7) : Glow(energy: 0.3, heat: 0) }
            if d > r { return Glow(energy: 0.12, heat: 0) }
            let flicker = Float(Self.hash(index, step))
            return Glow(energy: 0.25 + 0.7 * flicker, heat: Self.hash(index, step &+ 17) > 0.8 ? 0.4 : 0)
        }
        if tau < Self.dischargeStart {
            // A dead gap: the ring drops out but for a few sputtering segments.
            return Self.hash(index, step &+ 29) > 0.8 ? Glow(energy: 0.5, heat: 0) : Glow()
        }
        if tau < Self.dischargeEnd {
            if tau < Self.dischargeStart + 0.035 { return Glow(energy: 1, heat: 0.4) }
            return Self.hash(index, step &+ 41) > 0.4 ? Glow(energy: 0.7, heat: 0) : Glow(energy: 0.2, heat: 0)
        }
        if tau < Self.rebootStart {
            // System failure: the radar is dead but for a red residue draining out and a few shorts.
            let drain = 1 - Self.smooth(Self.dischargeEnd, Self.dischargeEnd + 0.1, tau)
            if Self.hash(index, step &+ 47) > 0.94 { return Glow(energy: 0.7, heat: 0) }
            return Glow(energy: Float(0.35 * drain), heat: 0)
        }
        // Reboot: a dim red check-sweep from the front round to the back, then the authored rim.
        let r = Float((tau - Self.rebootStart) / 0.08)
        return d <= r && d > r - 0.35 && r < 1.35 ? Glow(energy: 0.4, heat: 0) : Glow()
    }

    /// The energy field over segment `index` at `tau`: its opacity (`energy`) and colour.
    func field(_ index: Int, at tau: Double, reduceMotion: Bool) -> Glow {
        guard tau >= 0, tau < duration else { return Glow() }
        if reduceMotion {
            let glow = calm(tau)
            return Glow(energy: 0.6 * glow.energy, heat: glow.heat)
        }
        let d = Self.frontDistance(index)
        if self == .clear {
            if tau < Self.meet {
                let h = Self.sweepHead(tau)
                guard d <= h else { return Glow() }
                return Glow(energy: Float(0.25 + 0.5 * exp(-Double(h - d) / 0.12)), heat: 0.4)
            }
            if tau < Self.flashEnd { return Glow(energy: 1, heat: 1) }
            if tau < Self.peakEnd { return Glow(energy: 0.9, heat: 0.4) }
            let s = min(1, (tau - Self.peakEnd) / 0.26)
            let e = Float((1 - s) * (1 - s)) * 0.9
            return e < 0.06 ? Glow() : Glow(energy: e, heat: Float(0.4 * (1 - s)))
        }
        if tau < Self.surgeEnd { return tau < Self.flashOut ? Glow(energy: 1, heat: 1) : Glow(energy: 1, heat: 0) }
        let step = Int(tau * 24) / 2
        if tau < Self.disruptEnd {
            let r = Float((tau - Self.surgeEnd) / (Self.disruptEnd - Self.surgeEnd))
            if abs(d - r) < 0.1 { return Glow(energy: 0.9, heat: 0.4) }
            return d < r && Self.hash(index, step &+ 7) > 0.6 ? Glow(energy: 0.55, heat: 0) : Glow()
        }
        if tau >= Self.dischargeStart && tau < Self.dischargeEnd {
            return tau < Self.dischargeStart + 0.035 ? Glow(energy: 0.9, heat: 0.4)
                : Self.hash(index, step &+ 13) > 0.5 ? Glow(energy: 0.5, heat: 0) : Glow()
        }
        return Glow()
    }

    /// HIT's discharges at `tau`: every site on the impact, a crackle through the breakdown, a dead
    /// gap, the secondary discharge (both end caps and one rim site, hot-pink glow), then two short
    /// residual sputters through the system failure. CLEAR and Reduce Motion have none.
    func arcs(at tau: Double, reduceMotion: Bool) -> [Arc] {
        guard self == .hit, !reduceMotion, tau >= 0, tau < duration else { return [] }
        let step = Int(tau * 24) / 2
        func arc(_ site: Int, secondary: Bool = false) -> Arc {
            Arc(site: site, variant: Int(Self.hash(site &+ 50, step) * Double(Self.arcVariants)) % Self.arcVariants, secondary: secondary)
        }
        if tau < 0.12 { return (0..<Self.arcSites).map { arc($0) } }
        if tau < 0.21 {
            let crackle = (0..<Self.arcSites).filter { Self.hash($0, step &+ 61) > 0.4 }
            return (crackle.count >= 2 ? crackle : [4, 5]).map { arc($0) }
        }
        if tau >= Self.dischargeStart && tau < Self.dischargeEnd {
            let rim = Int(Self.hash(step, 71) * 4) % 4
            return [arc(4, secondary: true), arc(5, secondary: true), arc(rim, secondary: true)]
        }
        if tau >= 0.36 && tau < 0.4 { return [arc(4)] }
        if tau >= 0.44 && tau < 0.47 { return [arc(5)] }
        return []
    }

    /// The expanding energy ring at `tau`: its scale (1 is the rim) and opacity step (0 hidden).
    /// CLEAR: one golden ring from the burst (warm white as it leaves). HIT: a fast red shock ring
    /// on impact, and a smaller coral one with the secondary discharge. Reduce Motion: none.
    func pulse(at tau: Double, reduceMotion: Bool) -> (scale: Float, level: Int, tone: Int)? {
        guard !reduceMotion, tau >= 0 else { return nil }
        func ring(_ start: Double, _ length: Double, grow: Float, peak: Float, tone: (Double) -> Int) -> (Float, Int, Int)? {
            guard tau >= start, tau < start + length else { return nil }
            let s = (tau - start) / length
            let out = 1 - pow(1 - s, 3)
            let level = Int((Double(peak) * pow(1 - s, 1.4)).rounded())
            return level > 0 ? (1 + grow * Float(out), level, tone(tau - start)) : nil
        }
        if self == .clear { return ring(Self.meet, 0.3, grow: 0.55, peak: 8) { $0 < 0.05 ? 3 : 1 } }
        return ring(0, 0.16, grow: 0.42, peak: 8) { $0 < Self.flashOut ? 3 : 0 }
            ?? ring(Self.dischargeStart, 0.11, grow: 0.22, peak: 5) { _ in 1 }
    }

    /// How tall the energy field stands at `tau` (1 is its authored height): it surges at the peaks.
    func fieldScale(at tau: Double, reduceMotion: Bool) -> Float {
        guard !reduceMotion, tau >= 0 else { return 1 }
        func bump(_ start: Double, _ peak: Double, _ end: Double) -> Double {
            tau < start || tau >= end ? 0 : tau < peak ? Self.smooth(start, peak, tau) : 1 - Self.smooth(peak, end, tau)
        }
        if self == .clear { return Float(1 + 1.2 * bump(Self.meet - 0.02, Self.meet + 0.04, 0.42)) }
        return Float(1 + 0.9 * bump(0, 0.02, 0.14) + 0.5 * bump(Self.dischargeStart, Self.dischargeStart + 0.02, Self.dischargeEnd))
    }

    /// Spark bursts: when, from which sites (as `arcSites`), and how many sparks each.
    /// CLEAR: a gold fountain from the rim and thrusters at the burst. HIT: red sparks from every
    /// site on impact, from the end caps with the secondary discharge, and one short sputter.
    var sparkBursts: [(time: Double, sites: [Int], count: Int)] {
        self == .clear ? [(Self.meet, [0, 1, 2, 3, 4, 5], 14)]
            : [(0, [0, 1, 2, 3, 4, 5], 26), (Self.dischargeStart, [4, 5], 18), (0.4, [Int(Self.hash(7, 3) * 2) + 4], 8)]
    }

    // MARK: Physical response (cosmetic; board and rider together)

    /// CLEAR's lift: a crouch as the charge gathers, a buoyant lift at the burst, a damped settle.
    static func clearLift(_ tau: Double) -> Float {
        let crouch = -0.010
        if tau < 0.07 { return Float(crouch * smooth(0, 0.07, tau)) }
        if tau < 0.19 {
            let s = (tau - 0.07) / 0.12
            let out = 1 - pow(1 - s, 3) // fast up, eased into the top
            return Float(crouch + (0.032 - crouch) * out)
        }
        let t = tau - 0.19
        let settle = 0.032 * exp(-t / 0.12) * cos(2 * .pi * t / 0.32)
        return Float(settle * (1 - smooth(0.62, 0.72, tau)))
    }

    /// HIT's motion: a hard drop on impact with a violent shudder, a second jolt with the
    /// secondary discharge, the hover sagging through the failure, and a reboot pop back to idle.
    static func hitMotion(_ tau: Double) -> (lift: Float, roll: Float, yaw: Float, pitch: Float) {
        let shake = exp(-tau / 0.11)
        var lift: Double
        if tau < 0.035 { lift = -0.028 * smooth(0, 0.035, tau) }
        else if tau < dischargeStart {
            // Fighting back up, unsteadily (a 20 Hz judder).
            lift = -0.028 + 0.016 * smooth(0.035, 0.2, tau) + 0.004 * sin(2 * .pi * 20 * tau) * shake
        } else if tau < dischargeEnd {
            lift = -0.012 - 0.012 * sin(.pi * (tau - dischargeStart) / (dischargeEnd - dischargeStart))
        } else if tau < rebootStart {
            lift = -0.012 - 0.012 * smooth(dischargeEnd, 0.42, tau) // the hover sags
        } else {
            let s = (tau - rebootStart) / 0.12
            lift = s < 0.45 ? -0.024 + 0.032 * smooth(0, 0.45, s) : 0.008 * (1 - smooth(0.45, 1, s)) // reboot pop
        }
        let second = tau >= dischargeStart ? exp(-(tau - dischargeStart) / 0.05) : 0
        let roll = 0.055 * shake * sin(2 * .pi * 17 * tau) + 0.03 * second * sin(2 * .pi * 19 * (tau - dischargeStart))
        let yaw = 0.03 * shake * sin(2 * .pi * 13 * tau + 1.3)
        let droop = tau >= dischargeEnd && tau < rebootStart + 0.06 ? -0.025 * smooth(dischargeEnd, 0.42, tau) : 0
        return (Float(lift), Float(roll), Float(yaw), Float(droop + 0.02 * shake * sin(2 * .pi * 11 * tau)))
    }

    /// How far round the ring segment `index` sits from the front centre (the emblem, 0) to the
    /// back centre (1). Segments count anticlockwise from screen right seen from above, the
    /// asset's own outline order, so the front centre is three quarters of the way round.
    static func frontDistance(_ index: Int) -> Float {
        let u = (Float(index) + 0.5) / Float(segments)
        let offset = abs(u - 0.75)
        return min(offset, 1 - offset) / 0.5
    }

    /// CLEAR's sweep head, 0 (front) to 1 (back): it leaves the core on the first frame (the
    /// front segments already lit), charges fast and lands softly at the back.
    static func sweepHead(_ tau: Double) -> Float {
        let x = min(1, max(0, tau / meet))
        return Float(0.05 + 0.95 * (1 - (1 - x) * (1 - x)))
    }

    /// Smooth release from the peak: quick at first, a long soft tail; the colour cools too.
    /// `floor`: below this the part is its authored self again (one small step, never a mauve tail).
    private func cool(_ tau: Double, from: Double, to: Double, heat: Float, floor: Float = 0.02) -> Glow {
        let s = min(1, max(0, (tau - from) / (to - from)))
        let e = Float((1 - s) * (1 - s))
        return e < floor ? Glow() : Glow(energy: e, heat: heat * Float(1 - s))
    }

    /// Reduce Motion: one soft rise and fall, in the reaction's colour.
    private func calm(_ tau: Double) -> Glow {
        let e = Float(0.85 * sin(.pi * min(1, tau / duration)))
        return e < 0.02 ? Glow() : Glow(energy: e, heat: self == .clear ? 0.4 : 0)
    }

    private static func stutter(_ k: Int, _ steps: [(Float, Float)]) -> Glow {
        let (energy, heat) = steps[min(k, steps.count - 1)]
        return Glow(energy: energy, heat: heat)
    }

    // MARK: Curves

    static func smooth(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - e0) / (e1 - e0)))
        return t * t * (3 - 2 * t)
    }
    static func hash(_ a: Int, _ b: Int) -> Double {
        var h = UInt64(truncatingIfNeeded: a &* 73_856_093 ^ b &* 19_349_663) &+ 0x9E37_79B9_7F4A_7C15
        h = (h ^ (h >> 30)) &* 0xBF58_476D_1CE4_E5B9
        h = (h ^ (h >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((h ^ (h >> 31)) % 10_000) / 10_000
    }
}

/// Drives one board's own surfaces through a reaction. The `Body` mesh's material slots are found
/// by their authored colours (one named material each, `Art/LaserHeist/Hoverboard/`), and each
/// lit look is made once per step and shared by both boards. Materials change only when a
/// channel's step changes (a few times per reaction), meshes are made once per app run, and the
/// board is exactly as authored at rest. The per-player accent stripes are left alone.
@MainActor
final class HoverboardReactionFX {
    /// The board's lit parts, by their authored colour in `hoverboard_build.py`.
    enum Role: CaseIterable, Hashable {
        case ring, plates, groove, deckLines, chevrons, lightBars, sun, emblem, slots, thrusters
        /// The hull: deck, band (lower and upper), module frames and pods.
        case deck, band, bandUpper, moduleFrame, pod

        var authoredColor: UInt32 {
            switch self {
            case .ring: 0x9282D4
            case .plates: 0xC6BEEA
            case .groove: 0x2F2970
            case .deckLines: 0x2E295E
            case .chevrons: 0xF4E0C2
            case .lightBars: 0xFFE4B8
            case .sun: 0xFCD79A
            case .emblem: 0x2A2360
            case .slots: 0x2C2566
            case .thrusters: 0xFFD9A0
            case .deck: 0x40387F
            case .band: 0x4C3C92
            case .bandUpper: 0x5E4EA8
            case .moduleFrame: 0x8473CE
            case .pod: 0x5A4AAE
            }
        }

        var isHull: Bool { [.deck, .band, .bandUpper, .moduleFrame, .pod].contains(self) }

        /// Peak emission and how far the surface takes the energy's colour. Gold above about
        /// 1.3 clips to pale yellow (no bloom), so the ring and plates stay just under it.
        var peak: (intensity: Float, tint: Float) {
            switch self {
            case .ring: (1.3, 0.9)
            case .plates: (1.8, 0.95)
            case .groove: (1.6, 1)
            case .deckLines: (2.4, 1)
            case .chevrons: (2.0, 0.95)
            case .lightBars: (2.2, 0.95)
            case .sun: (3.6, 0.95)
            case .emblem: (1.2, 0.7)
            case .slots: (1.8, 1)
            case .thrusters: (3.5, 0.9)
            case .deck, .band, .bandUpper, .moduleFrame, .pod: (0.55, 0.45)
            }
        }

        /// Only authored lights brown out.
        var isLight: Bool { self == .lightBars || self == .sun || self == .thrusters }

        func glow(in pose: HoverboardReaction.Pose) -> HoverboardReaction.Glow {
            switch self {
            case .ring: HoverboardReaction.Glow()
            case .plates: pose.plates
            case .groove, .deckLines, .chevrons: pose.circuit
            case .lightBars: pose.bars
            case .sun, .emblem: pose.core
            case .slots, .thrusters: pose.vents
            case .deck, .band, .bandUpper, .moduleFrame, .pod: pose.hull
            }
        }
    }

    /// Deep → white-hot, per reaction. CLEAR is PERFECT!'s gold (amber, radiant gold, golden
    /// yellow, warm white). HIT reuses ZAPPED!'s own colours (`LaserTeamCalloutView`'s red face,
    /// the zap's coral `LaserGateArt.coral`, the hot-pink face, the zap's white-hot
    /// `LaserGateArt.hot`), so a struck board reads red and coral with brief white and pink.
    static func tone(_ kind: HoverboardReaction, _ tone: Int) -> SIMD3<Float> {
        let tones: [SIMD3<Float>] = kind == .clear
            ? [[1, 0.52, 0.1], [1, 0.74, 0.1], [1, 0.86, 0.3], [1, 0.95, 0.8]]
            : [[0.96, 0.22, 0.26], [1, 0.27, 0.35], [1, 0.23, 0.5], [1, 0.95, 0.93]]
        return tones[max(0, min(3, tone))]
    }

    /// Holds the reaction's layers beside the model, given the model's transform every frame
    /// (`PlayerHoverboard.apply`), so they bank, hover and ride with the board while the model's
    /// own bounds (the steering's board width) stay exactly the asset's.
    let anchor = Entity()
    /// The rim's energy skin.
    let ribbon: ModelEntity
    /// The energy field rising from the rim lip.
    let field: ModelEntity
    /// HIT's discharges, one per site.
    let arcs: [ModelEntity]
    /// The expanding energy ring.
    let pulse: ModelEntity
    /// Spark emitters at the arc sites (rim and end caps).
    let sparks: [Entity]
    private var lastTau = -1.0
    private var shownPulse: FieldKey?
    private let body: ModelEntity?
    /// The Body's materials at rest: authored, with each lit slot rebuilt once as a fresh copy
    /// (`fresh(_:)`), so a reaction only ever switches between materials the board owns.
    private let restMaterials: [any RealityKit.Material]
    /// The `Body` slot each role drives.
    private let slots: [(index: Int, role: Role)]
    private var kind: HoverboardReaction = .clear
    private var shownBody: [MaterialKey?] = []
    private var shownRibbon: [MaterialKey?] = []
    private var shownField: [FieldKey?] = []
    private var shownArcs: [HoverboardReaction.Arc?] = []

    init(root: Entity, model: Entity) {
        body = Self.findBody(in: model)
        var rest = body?.model?.materials ?? []
        var slots: [(Int, Role)] = []
        for (index, material) in rest.enumerated() {
            guard let pbr = material as? PhysicallyBasedMaterial, let role = Self.role(of: pbr) else { continue }
            slots.append((index, role))
            let authored = Self.authored[role] ?? Self.fresh(pbr)
            Self.authored[role] = authored
            rest[index] = authored
        }
        restMaterials = rest
        if let body, var component = body.model, !slots.isEmpty {
            component.materials = rest
            body.model = component
        }
        self.slots = slots
        shownBody = Array(repeating: nil, count: slots.count)
        shownRibbon = Array(repeating: nil, count: HoverboardReaction.segments)
        shownField = Array(repeating: nil, count: HoverboardReaction.segments)
        shownArcs = Array(repeating: nil, count: HoverboardReaction.arcSites)
        let rim = Self.authored[.ring].map { $0 as any RealityKit.Material } ?? SimpleMaterial()
        ribbon = ModelEntity(mesh: Self.ribbonMesh, materials: Array(repeating: rim, count: HoverboardReaction.segments))
        ribbon.name = "hoverboard.rimEnergy"
        field = ModelEntity(mesh: Self.fieldMesh, materials: Array(repeating: Self.hiddenField, count: HoverboardReaction.segments))
        field.name = "hoverboard.energyField"
        arcs = (0..<HoverboardReaction.arcSites).map { site in
            let arc = ModelEntity(mesh: Self.arcMeshes[site][0], materials: [Self.arcGlow, Self.arcOuter, Self.arcCore])
            arc.name = "hoverboard.discharge\(site)"
            return arc
        }
        pulse = ModelEntity(mesh: Self.pulseMesh, materials: [Self.hiddenField])
        pulse.name = "hoverboard.pulse"
        sparks = (0..<HoverboardReaction.arcSites).map { site in
            let emitter = Entity()
            emitter.name = "hoverboard.sparks\(site)"
            emitter.position = RimOutline.sparkSite(site)
            // Built with the board, not on the first HIT (iPad, 23 November 2026: the first HIT's
            // emitters and materials cost 12.8 ms in the impact frame). Not emitting: nothing shows
            // until a reaction's burst; `start` sets each reaction's own emitter as before.
            emitter.components.set(Self.sparkEmitter(.hit, site: site))
            return emitter
        }
        anchor.name = "hoverboard.reaction"
        anchor.transform = model.transform
        root.addChild(anchor)
        for entity in [ribbon, field, pulse] + arcs {
            entity.isEnabled = false
            anchor.addChild(entity)
        }
        for emitter in sparks { anchor.addChild(emitter) }
    }

    /// Draws the translucent layers after the board's floor light, in this order.
    func sort(in group: ModelSortGroup) {
        for (i, entity) in ([field, pulse] + arcs).enumerated() {
            entity.components.set(ModelSortGroupComponent(group: group, order: Int32(i + 1)))
        }
    }

    private static var materialsWarmed = false

    /// Makes every material HIT and CLEAR show, frame by frame, ahead of play (once per app run;
    /// the caches are shared). Only fills the caches: nothing on the board changes. The first HIT
    /// made them in its impact frame instead, 10.9 ms on the iPad (23 November 2026).
    func warmMaterials() {
        guard !Self.materialsWarmed else { return }
        Self.materialsWarmed = true
        for kind in [HoverboardReaction.hit, .clear] {
            for frame in 0...Int(kind.duration * 120) {
                let tau = Double(frame) / 120
                let pose = kind.pose(at: tau, reduceMotion: false)
                for slot in slots { if let key = Self.key(kind, slot.role, slot.role.glow(in: pose)) { _ = Self.material(key) } }
                for i in 0..<HoverboardReaction.segments {
                    if let key = Self.key(kind, .ring, kind.segment(i, at: tau, reduceMotion: false)) { _ = Self.material(key) }
                    let glow = kind.field(i, at: tau, reduceMotion: false)
                    if glow.fieldLevel > 0 { _ = Self.fieldMaterial(FieldKey(kind: kind, tone: glow.tone, level: glow.fieldLevel)) }
                }
                if let ring = kind.pulse(at: tau, reduceMotion: false) {
                    _ = Self.pulseMaterial(FieldKey(kind: kind, tone: ring.tone, level: ring.level))
                }
            }
        }
    }

    /// The reaction's colours from its first frame.
    func start(_ kind: HoverboardReaction) {
        self.kind = kind
        shownBody = shownBody.map { _ in nil }
        shownRibbon = shownRibbon.map { _ in nil }
        shownField = shownField.map { _ in nil }
        shownPulse = nil
        lastTau = -1
        ribbon.isEnabled = true
        for (site, emitter) in sparks.enumerated() {
            emitter.components.set(Self.sparkEmitter(kind, site: site))
        }
    }

    /// Lights the board for one frame of the reaction.
    func apply(_ pose: HoverboardReaction.Pose, tau: Double, reduceMotion: Bool) {
        if let body, var model = body.model, model.materials.count == restMaterials.count {
            let keys = slots.map { Self.key(kind, $0.role, $0.role.glow(in: pose)) }
            if keys != shownBody {
                shownBody = keys
                for (slot, key) in zip(slots, keys) {
                    model.materials[slot.index] = key.map(Self.material) ?? restMaterials[slot.index]
                }
                body.model = model
            }
        }
        let segments = 0..<HoverboardReaction.segments
        let ringKeys = segments.map { Self.key(kind, .ring, kind.segment($0, at: tau, reduceMotion: reduceMotion)) }
        if ringKeys != shownRibbon, var model = ribbon.model {
            shownRibbon = ringKeys
            let rim = Self.authored[.ring].map { $0 as any RealityKit.Material } ?? model.materials[0]
            model.materials = ringKeys.map { $0.map(Self.material) ?? rim }
            ribbon.model = model
        }
        let fieldKeys = segments.map { i -> FieldKey? in
            let glow = kind.field(i, at: tau, reduceMotion: reduceMotion)
            return glow.fieldLevel > 0 ? FieldKey(kind: kind, tone: glow.tone, level: glow.fieldLevel) : nil
        }
        if fieldKeys != shownField, var model = field.model {
            shownField = fieldKeys
            field.isEnabled = fieldKeys.contains { $0 != nil }
            model.materials = fieldKeys.map { $0.map(Self.fieldMaterial) ?? Self.hiddenField }
            field.model = model
        }
        var shown = shownArcs.map { _ in HoverboardReaction.Arc?.none }
        for arc in kind.arcs(at: tau, reduceMotion: reduceMotion) where arc.site < shown.count { shown[arc.site] = arc }
        if shown != shownArcs {
            shownArcs = shown
            for (entity, arc) in zip(arcs, shown) {
                entity.isEnabled = arc != nil
                guard let arc, var model = entity.model else { continue }
                model.mesh = Self.arcMeshes[arc.site][arc.variant]
                model.materials = [arc.secondary ? Self.arcSecondaryGlow : Self.arcGlow, Self.arcOuter, Self.arcCore]
                entity.model = model
            }
        }
        // The field surges at the peaks (scaled up from the rim lip).
        let height = kind.fieldScale(at: tau, reduceMotion: reduceMotion)
        if field.scale.y != height { field.scale = [1, height, 1] }
        // The expanding ring.
        let ring = kind.pulse(at: tau, reduceMotion: reduceMotion)
        let ringKey = ring.map { FieldKey(kind: kind, tone: $0.tone, level: $0.level) }
        if ringKey != shownPulse, var model = pulse.model {
            shownPulse = ringKey
            pulse.isEnabled = ringKey != nil
            model.materials = [ringKey.map(Self.pulseMaterial) ?? Self.hiddenField]
            pulse.model = model
        }
        if let ring { pulse.scale = [ring.scale, 1 + (ring.scale - 1) * 0.5, ring.scale] }
        // Spark bursts whose moment this frame passed (never under Reduce Motion).
        if !reduceMotion {
            for burst in kind.sparkBursts where burst.time > lastTau && burst.time <= tau {
                for site in burst.sites where site < sparks.count {
                    guard var emitter = sparks[site].components[ParticleEmitterComponent.self] else { continue }
                    emitter.burstCount = burst.count
                    emitter.burst()
                    sparks[site].components.set(emitter)
                }
            }
        }
        lastTau = tau
    }

    /// The board exactly as authored again.
    func reset() {
        for entity in [ribbon, field, pulse] + arcs { entity.isEnabled = false }
        field.scale = [1, 1, 1]
        shownPulse = nil
        lastTau = -1
        if let body, var model = body.model, model.materials.count == restMaterials.count, shownBody.contains(where: { $0 != nil }) {
            model.materials = restMaterials
            body.model = model
        }
        shownBody = shownBody.map { _ in nil }
        shownRibbon = shownRibbon.map { _ in nil }
        shownField = shownField.map { _ in nil }
        shownArcs = shownArcs.map { _ in nil }
    }

    /// The thrusters' floor light for this frame: its tint (nil: authored) and brightness factor.
    static func floorLight(_ kind: HoverboardReaction, _ pose: HoverboardReaction.Pose) -> (tint: HoverboardReaction?, scale: Float) {
        let vents = pose.vents.energy
        if vents > 0.05 { return (kind, 1 + 1.6 * vents) }
        return (nil, 1 + min(0, vents))
    }

    // MARK: Board materials

    private struct MaterialKey: Hashable {
        let kind: HoverboardReaction
        let role: Role
        let tone: Int
        let level: Int
    }

    private static var authored: [Role: PhysicallyBasedMaterial] = [:]
    private static var made: [MaterialKey: PhysicallyBasedMaterial] = [:]

    /// Nil: the authored look (no energy, or a dimmed part that has no light of its own).
    private static func key(_ kind: HoverboardReaction, _ role: Role, _ glow: HoverboardReaction.Glow) -> MaterialKey? {
        let level = glow.level
        guard level > 0 || (level < 0 && role.isLight) else { return nil }
        return MaterialKey(kind: kind, role: role, tone: level > 0 ? glow.tone : 0, level: level)
    }

    private static func material(_ key: MaterialKey) -> any RealityKit.Material {
        if let material = made[key] { return material }
        guard var pbr = authored[key.role] else { return SimpleMaterial() }
        let base = rgb(pbr.baseColor.tint)
        if key.level > 0, key.role.isHull {
            let e = Float(key.level) / 12
            let color = tone(key.kind, key.tone)
            if key.kind == .clear {
                // Energised: the hull warms toward gold and glows softly (its shape stays readable).
                // Its light fades faster than its gold (amber light over the purple reads pink).
                pbr.baseColor = .init(tint: uiColor(base + (color * 0.75 - base) * (key.role.peak.tint * min(1, 2.5 * e))))
                pbr.emissiveColor = .init(color: uiColor(color))
                pbr.emissiveIntensity = key.role.peak.intensity * e * e * (key.tone == 3 ? 1.5 : 1)
            } else if key.tone == 3 {
                // The impact's white-hot frame.
                pbr.baseColor = .init(tint: uiColor(base + (color - base) * 0.35 * e))
                pbr.emissiveColor = .init(color: uiColor(color))
                pbr.emissiveIntensity = 0.9 * e
            } else {
                // Scorched: darkened, with a red smoulder (it also lifts the red's contrast).
                pbr.baseColor = .init(tint: uiColor(base * (1 - 0.62 * e)))
                pbr.emissiveColor = .init(color: uiColor(color))
                pbr.emissiveIntensity = 0.3 * e
            }
        } else if key.level > 0 {
            let e = Float(key.level) / 12
            let color = tone(key.kind, key.tone)
            // The colour replaces the purple quickly: red over purple reads magenta, amber pink.
            // CLEAR keeps its gold base until the light has nearly gone, so the release passes
            // through amber and never through mauve.
            let mix = min(1, e * (key.kind == .hit ? 2.5 : 3.4)) * (key.kind == .hit ? 1 : key.role.peak.tint)
            pbr.baseColor = .init(tint: uiColor(base + (color * 0.8 - base) * mix))
            pbr.emissiveColor = .init(color: uiColor(color))
            // The white-hot highlights burn brighter than the colour around them.
            let hot: Float = key.tone == 3 ? 1.35 : 1
            pbr.emissiveIntensity = max(key.role.isLight ? 1 : 0, e * key.role.peak.intensity * hot)
        } else {
            // Brownout: an authored light at a fraction of its glow.
            let dim = 1 - Float(-key.level) / 10
            pbr.baseColor = .init(tint: uiColor(base * (0.45 + 0.55 * dim)))
            pbr.emissiveIntensity *= dim
        }
        made[key] = pbr
        return pbr
    }

    /// A fresh material with the authored values. On the Simulator, a USD-loaded material given
    /// back after an edited copy had been shown kept drawing the copy (the emblem stayed pink
    /// after a HIT), so lit slots never use the loaded instances at all.
    private static func fresh(_ source: PhysicallyBasedMaterial) -> PhysicallyBasedMaterial {
        var pbr = PhysicallyBasedMaterial()
        pbr.baseColor = .init(tint: source.baseColor.tint)
        pbr.roughness = source.roughness
        pbr.metallic = source.metallic
        pbr.emissiveColor = .init(color: source.emissiveColor.color)
        pbr.emissiveIntensity = source.emissiveIntensity
        return pbr
    }

    /// The role whose authored colour this is (exact to rounding: the underside's 2B2560 is not
    /// the emblem's 2A2360).
    private static func role(of material: PhysicallyBasedMaterial) -> Role? {
        let c = rgb(material.baseColor.tint)
        return Role.allCases.first { role in
            let h = role.authoredColor
            let target = SIMD3<Float>(Float(h >> 16 & 0xFF), Float(h >> 8 & 0xFF), Float(h & 0xFF)) / 255
            return simd_reduce_max(abs(c - target)) < 0.75 / 255
        }
    }

    private static func rgb(_ color: UIColor) -> SIMD3<Float> {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return [Float(r), Float(g), Float(b)]
    }

    private static func uiColor(_ c: SIMD3<Float>) -> UIColor {
        UIColor(red: CGFloat(max(0, min(1, c.x))), green: CGFloat(max(0, min(1, c.y))), blue: CGFloat(max(0, min(1, c.z))), alpha: 1)
    }

    private static func findBody(in entity: Entity) -> ModelEntity? {
        if let model = entity as? ModelEntity, model.name == "Body" { return model }
        for child in entity.children { if let found = findBody(in: child) { return found } }
        return nil
    }

    // MARK: Energy field materials

    private struct FieldKey: Hashable {
        let kind: HoverboardReaction
        let tone: Int
        let level: Int
    }

    private static var fieldMade: [FieldKey: UnlitMaterial] = [:]

    /// The field's light: white, full at the rim and fading up to nothing in its alpha (straight,
    /// not premultiplied), drawn once.
    private static let fieldTexture: TextureResource? = {
        let width = 4, height = 64
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for row in 0..<height {
            // Image row 0 is the field's top (texture v = 1).
            let v = 1 - Float(row) / Float(height - 1)
            let a = pow(1 - v, 1.7) * (0.75 + 0.25 * exp(-v * 9))
            for column in 0..<width {
                let i = (row * width + column) * 4
                bytes[i] = 255; bytes[i + 1] = 255; bytes[i + 2] = 255; bytes[i + 3] = UInt8((a * 255).rounded())
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return try? TextureResource(image: image, withName: "hoverboard.energyField", options: .init(semantic: .color))
    }()

    /// An unlit field segment (and the resting ring): invisible, and it writes no depth either, so
    /// an unlit stretch of the curtain can never cut the rider's legs.
    private static let hiddenField: UnlitMaterial = {
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: .clear)
        material.blending = .transparent(opacity: 0.0)
        material.writesDepth = false
        return material
    }()

    /// PERFECT's field light (1 December 2026, iPad review: the old field read as a flat gold band
    /// with a hard top across the legs). Emitted light, not a curtain: brightest on the rim and
    /// dissipating upward (`fieldLight`), warm white at the base cooling to amber as it rises, and
    /// lower and dimmer toward the board's ends (u, `fieldEnd`), where the camera sees the curtain
    /// edge-on and its layers stacked into hard vertical sides: the glow's outline is an arch, not
    /// a box. Straight alpha, as `fieldTexture`.
    private static let clearFieldTexture: TextureResource? = {
        let width = 32, height = 64
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for row in 0..<height {
            let v = 1 - Float(row) / Float(height - 1)
            for column in 0..<width {
                let u = Float(column) / Float(width - 1)
                let (warmth, a) = fieldLight(u: u, v: v)
                let i = (row * width + column) * 4
                bytes[i] = 255
                bytes[i + 1] = UInt8((255 * (1 - 0.14 * warmth)).rounded())
                bytes[i + 2] = UInt8((255 * (1 - 0.38 * warmth)).rounded())
                bytes[i + 3] = UInt8((a * 255).rounded())
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return try? TextureResource(image: image, withName: "hoverboard.perfectField", options: .init(semantic: .color))
    }()

    /// The PERFECT field's light at texture (u, v): its warmth (0 white at the rim … 1 amber high
    /// up) and alpha. `v` is the height up the curtain; `u` how far toward an end (`fieldEnd`).
    /// Full at the rim, two-thirds a fifth of the way up, under a third by halfway, exactly 0 at its
    /// own top (an S-curve, not a cut), so no row of the curtain ever shows an edge.
    nonisolated static func fieldLight(u: Float, v: Float) -> (warmth: Float, alpha: Float) {
        let reach = fieldEnd(u)
        let w = v / reach
        guard w < 1 else { return (1, 0) }
        let base = 0.4 * exp(-3.2 * w) + 0.6 * pow(1 - w, 1.6)
        let top = 1 - HoverboardReaction.smooth(0.5, 1, Double(w))
        let ends = 1 - 0.8 * Float(HoverboardReaction.smooth(0.75, 1, Double(u)))
        return (Float(HoverboardReaction.smooth(0, 0.8, Double(w))), base * Float(top) * ends)
    }

    /// How high the PERFECT field's light reaches at end-ness `u` (share of the curtain): full at the
    /// front and back, lower toward the ends.
    nonisolated static func fieldEnd(_ u: Float) -> Float { 1 - 0.45 * Float(HoverboardReaction.smooth(0.5, 1, Double(u))) }

    private static func fieldMaterial(_ key: FieldKey) -> any RealityKit.Material {
        if let made = fieldMade[key] { return made }
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        let color = uiColor(tone(key.kind, key.tone))
        // White with a straight-alpha fade, tinted (a premultiplied texture darkened the field's
        // thin top into a dark comb; an opacity texture was ignored and drew flat panels).
        let texture = key.kind == .clear ? clearFieldTexture ?? fieldTexture : fieldTexture
        if let texture { material.color = .init(tint: color, texture: .init(texture)) } else { material.color = .init(tint: color) }
        material.blending = .transparent(opacity: .init(scale: Float(key.level) / 8 * 0.85))
        // Light, not a surface: it never writes depth. The curtain stands in front of the rider's
        // legs; a field that wrote depth and drew before the translucent mascot hid the legs behind
        // its whole quad, cutting them off in a hard line at its top (iPad, 1 December 2026).
        material.writesDepth = false
        fieldMade[key] = material
        return material
    }

    private static var pulseMade: [FieldKey: PhysicallyBasedMaterial] = [:]

    /// The ring's opacity ramp as greyscale (an opacity texture is read from its colour, not its
    /// alpha): full at the rim (v 0), soft to nothing outward, with the field's falloff.
    private static let pulseRamp: TextureResource? = {
        let width = 4, height = 64
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for row in 0..<height {
            let v = 1 - Float(row) / Float(height - 1)
            let a = UInt8((pow(1 - v, 1.7) * (0.75 + 0.25 * exp(-v * 9)) * 255).rounded())
            for column in 0..<width {
                let i = (row * width + column) * 4
                bytes[i] = a; bytes[i + 1] = a; bytes[i + 2] = a
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return try? TextureResource(image: image, withName: "hoverboard.pulseRamp", options: .init(semantic: .raw))
    }()

    /// The expanding ring's light: emission only (black, rough base), its opacity fading outward
    /// from the field's texture, and it never writes depth, so its faint outer reach can never hide
    /// the board's light on the floor behind it (an unlit band did: a dark halo round the ring).
    private static func pulseMaterial(_ key: FieldKey) -> any RealityKit.Material {
        if let made = pulseMade[key] { return made }
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: .black)
        material.roughness = .init(floatLiteral: 1)
        material.metallic = .init(floatLiteral: 0)
        material.emissiveColor = .init(color: uiColor(tone(key.kind, key.tone)))
        material.emissiveIntensity = key.tone == 3 ? 2.2 : 1.8
        let opacity = Float(key.level) / 8 * 0.9
        if let pulseRamp {
            material.blending = .transparent(opacity: .init(scale: opacity, texture: .init(pulseRamp)))
        } else {
            material.blending = .transparent(opacity: .init(scale: opacity))
        }
        material.writesDepth = false
        material.faceCulling = .none
        pulseMade[key] = material
        return material
    }

    // MARK: Discharge materials

    private static func unlit(_ c: SIMD3<Float>) -> UnlitMaterial {
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: uiColor(c))
        return material
    }
    /// ZAPPED!'s red face round its white-hot core, in a translucent coral glow (hot pink for the
    /// secondary discharge).
    private static let arcOuter = unlit([0.96, 0.22, 0.26])
    private static let arcCore = unlit([1, 0.95, 0.93])
    private static func glow(_ c: SIMD3<Float>, _ opacity: Float) -> UnlitMaterial {
        var material = unlit(c)
        material.blending = .transparent(opacity: .init(scale: opacity))
        return material
    }
    private static let arcGlow = glow([1, 0.27, 0.35], 0.45)
    private static let arcSecondaryGlow = glow([1, 0.23, 0.5], 0.45)

    // MARK: Sparks

    /// One site's spark emitter for a reaction: HIT's red-hot streaks that fall away (sparks from a
    /// short circuit), CLEAR's gold glints rising (energy shed by the burst). Additive, unlit,
    /// stretched along their motion; bursts only (`HoverboardReaction.sparkBursts`).
    static func sparkEmitter(_ kind: HoverboardReaction, site: Int) -> ParticleEmitterComponent {
        var p = ParticleEmitterComponent()
        p.emitterShape = .sphere
        p.emitterShapeSize = [0.03, 0.02, 0.03]
        p.birthLocation = .volume
        p.birthDirection = .local
        p.emissionDirection = RimOutline.sparkDirection(site, rising: kind == .clear)
        p.isEmitting = false
        p.burstCountVariation = 4
        var e = p.mainEmitter
        e.birthRate = 0
        e.spreadingAngle = kind == .clear ? 0.55 : 0.85
        e.lifeSpan = kind == .clear ? 0.42 : 0.3
        e.colorEvolutionPower = kind == .clear ? 1 : 0.5 // HIT reaches its red early
        e.lifeSpanVariation = 0.1
        e.size = kind == .clear ? 0.012 : 0.014
        e.sizeVariation = 0.005
        e.sizeMultiplierAtEndOfLifespan = 0.25
        e.acceleration = kind == .clear ? [0, -1.2, 0] : [0, -5.5, 0]
        e.dampingFactor = kind == .clear ? 2.5 : 1.2
        e.stretchFactor = kind == .clear ? 1.5 : 5
        e.billboardMode = .billboard
        e.blendMode = .additive
        e.opacityCurve = .linearFadeOut
        e.isLightingEnabled = false
        e.color = kind == .clear
            ? .evolving(start: .single(UIColor(red: 1, green: 0.95, blue: 0.75, alpha: 1)), end: .single(UIColor(red: 1, green: 0.66, blue: 0.1, alpha: 1)))
            : .evolving(start: .single(UIColor(red: 1, green: 0.5, blue: 0.42, alpha: 1)), end: .single(UIColor(red: 0.96, green: 0.16, blue: 0.2, alpha: 1)))
        p.mainEmitter = e
        p.speed = kind == .clear ? 0.9 : 1.6
        p.speedVariation = kind == .clear ? 0.35 : 0.7
        return p
    }

    // MARK: Meshes (asset units; the board model scales them; shared by both boards)

    static let ribbonMesh: MeshResource = {
        let descriptors = (0..<HoverboardReaction.segments).map { RimOutline.segment($0) }
        return (try? MeshResource.generate(from: descriptors)) ?? .generateBox(size: 0.001)
    }()

    static let fieldMesh: MeshResource = {
        let descriptors = (0..<HoverboardReaction.segments).map { RimOutline.field($0) }
        return (try? MeshResource.generate(from: descriptors)) ?? .generateBox(size: 0.001)
    }()

    static let pulseMesh: MeshResource = (try? MeshResource.generate(from: [RimOutline.pulse()])) ?? .generateBox(size: 0.001)

    static let arcMeshes: [[MeshResource]] = (0..<HoverboardReaction.arcSites).map { site in
        (0..<HoverboardReaction.arcVariants).map { variant in
            (try? MeshResource.generate(from: RimOutline.arc(site: site, variant: variant))) ?? .generateBox(size: 0.001)
        }
    }
}

/// The board's outline as `hoverboard_build.py` builds it: a superellipse (1.16 × 0.46 m, exponent
/// 2.15) sampled by arc length anticlockwise from +X (Blender), Z up, the display side at −Y.
/// RealityKit sees Blender (x, y, z) as (x, z, −y).
nonisolated enum RimOutline {
    static let a: Float = 0.58, b: Float = 0.23, exponent: Float = 2.15
    /// Fraction of each segment left dark between segments.
    static let gap: Float = 0.14
    /// The ribbon's profile, outside to inside: (inset x, inset y, height, outward normal, up
    /// normal). It follows the rim's own profile (lip from 4 mm, top at 17 mm, the inner edge
    /// down to the groove), raised about 1 mm off its surface.
    static let profile: [(ox: Float, oy: Float, z: Float, out: Float, up: Float)] = [
        (0.0078, 0.0078, 0.0040, 0.96, 0.28),
        (0.0158, 0.0148, 0.0142, 0.62, 0.78),
        (0.0266, 0.0236, 0.0182, 0.12, 0.99),
        (0.0623, 0.0503, 0.0182, -0.05, 1),
        (0.0700, 0.0558, 0.0140, -0.6, 0.8),
    ]
    /// The energy field: from the rim's outer lip up this high, leaning out this far at its top.
    static let fieldHeight: Float = 0.085
    static let fieldLean: Float = 0.014
    /// Where the rim discharges run along the outline (arc-length fractions; the front centre is 0.75).
    static let arcSpans: [(Float, Float)] = [(0.6, 0.71), (0.79, 0.9), (0.44, 0.56), (0.94, 1.06)]
    /// Toward the gameplay camera from the board (it looks down 18.7° from the front): bolts are
    /// built facing it, so none is ever seen edge-on.
    static let towardCamera = simd_normalize(SIMD3<Float>(0, 0.32, 0.947))
    /// The end caps' lower front, by the thruster pods (the end bolts start here; x by side).
    static let endCapBase = SIMD3<Float>(0.575, -0.1, 0.055)

    static func point(_ a: Float, _ b: Float, _ t: Float) -> SIMD2<Float> {
        let c = cos(t), s = sin(t)
        return [a * copysign(pow(abs(c), 2 / exponent), c), b * copysign(pow(abs(s), 2 / exponent), s)]
    }

    /// Outward unit normal of the superellipse with semi-axes (a, b) at parameter t.
    static func normal(_ a: Float, _ b: Float, _ t: Float) -> SIMD2<Float> {
        let p = point(a, b, t)
        let g = SIMD2(exponent / a * pow(abs(p.x / a), exponent - 1) * (p.x < 0 ? -1 : 1),
                      exponent / b * pow(abs(p.y / b), exponent - 1) * (p.y < 0 ? -1 : 1))
        return simd_length(g) > 0 ? simd_normalize(g) : SIMD2(cos(t), sin(t))
    }

    /// The outer outline's parameter at arc-length fraction `u` (any real; wraps).
    static func parameter(_ u: Float) -> Float {
        let u = u - floor(u)
        let target = u * arc[arc.count - 1]
        var low = 0, high = arc.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if arc[mid] < target { low = mid } else { high = mid }
        }
        let f = (target - arc[low]) / max(1e-9, arc[high] - arc[low])
        return 2 * .pi * (Float(low) + f) / Float(arc.count - 1)
    }

    private static let arc: [Float] = {
        let n = 4096
        var lengths: [Float] = [0]
        var last = point(a, b, 0)
        for i in 1...n {
            let p = point(a, b, 2 * .pi * Float(i) / Float(n))
            lengths.append(lengths[i - 1] + simd_distance(p, last))
            last = p
        }
        return lengths
    }()

    /// A point on the outline inset by (ox, oy), and its outward normal, in RealityKit axes.
    static func rim(_ u: Float, ox: Float, oy: Float, height: Float) -> (position: SIMD3<Float>, outward: SIMD3<Float>) {
        let t = parameter(u)
        let p = point(a - ox, b - oy, t), n = normal(a - ox, b - oy, t)
        return ([p.x, height, -p.y], [n.x, 0, -n.y])
    }

    /// Triangles for a quad strip, facing `facing` (or both ways).
    /// Whether quad `q` split along q0–q2 gives two triangles that wind the same way as the camera
    /// sees them (false for a concave quad split across its reflex corner, which would fold).
    static func splitsCleanly(_ q: [UInt32], _ positions: [SIMD3<Float>]) -> Bool {
        let p = q.map { positions[Int($0)] }
        let first = simd_dot(simd_cross(p[1] - p[0], p[2] - p[0]), towardCamera)
        let second = simd_dot(simd_cross(p[2] - p[0], p[3] - p[0]), towardCamera)
        return (first > 0) == (second > 0)
    }

    private static func quad(_ q: [UInt32], _ positions: [SIMD3<Float>], facing: SIMD3<Float>?, into indices: inout [UInt32]) {
        let p = q.map { positions[Int($0)] }
        let front = [q[0], q[1], q[2], q[0], q[2], q[3]], back = [q[0], q[2], q[1], q[0], q[3], q[2]]
        guard let facing else { indices += front + back; return }
        indices += simd_dot(simd_cross(p[1] - p[0], p[2] - p[0]), facing) >= 0 ? front : back
    }

    /// One segment of the rim's energy skin, with material slot `index`.
    static func segment(_ index: Int) -> MeshDescriptor {
        let columns = 5
        let n = Float(HoverboardReaction.segments)
        let u0 = (Float(index) + gap / 2) / n, u1 = (Float(index) + 1 - gap / 2) / n
        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
        for c in 0..<columns {
            let u = u0 + (u1 - u0) * Float(c) / Float(columns - 1)
            for row in profile {
                let r = rim(u, ox: row.ox, oy: row.oy, height: row.z)
                positions.append(r.position)
                normals.append(simd_normalize(r.outward * row.out + SIMD3(0, row.up, 0)))
            }
        }
        var indices: [UInt32] = []
        let rows = profile.count
        for c in 0..<(columns - 1) {
            for r in 0..<(rows - 1) {
                let i0 = UInt32(c * rows + r), i1 = UInt32((c + 1) * rows + r)
                quad([i0, i1, i1 + 1, i0 + 1], positions, facing: normals[Int(i0)] + normals[Int(i1 + 1)], into: &indices)
            }
        }
        var descriptor = MeshDescriptor(name: "rimEnergy.\(index)")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(indices)
        descriptor.materials = .allFaces(UInt32(index))
        return descriptor
    }

    /// One segment of the energy field, with material slot `index`: a curtain from the rim's outer
    /// lip up `fieldHeight`, both sides drawn, its light fading upward (texture v, kept inside the
    /// texture so its bright base never wraps onto the top edge) and, for PERFECT, toward the
    /// board's ends (texture u). Unlike the rim's skin, the segments touch: a glow, not a fence.
    static func field(_ index: Int) -> MeshDescriptor {
        let columns = 5
        let n = Float(HoverboardReaction.segments)
        let u0 = Float(index) / n, u1 = Float(index + 1) / n
        var positions: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = []
        for c in 0..<columns {
            let s = Float(c) / Float(columns - 1)
            let r = rim(u0 + (u1 - u0) * s, ox: 0.0125, oy: 0.012, height: 0.012)
            positions.append(r.position)
            positions.append(r.position + r.outward * fieldLean + SIMD3(0, fieldHeight, 0))
            // u: how far toward the board's ends this column stands (0 front and back centre,
            // 1 at an end, where the camera sees the curtain edge-on); the PERFECT field's light
            // stands lower and softer there (`fieldEnd`). Positions are unchanged.
            let end = min(1, abs(r.position.x) / (a - 0.0125))
            uvs.append([end, 0.03]); uvs.append([end, 0.97])
        }
        var indices: [UInt32] = []
        for c in 0..<(columns - 1) {
            let i = UInt32(c * 2)
            quad([i, i + 2, i + 3, i + 1], positions, facing: nil, into: &indices)
        }
        var descriptor = MeshDescriptor(name: "energyField.\(index)")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        descriptor.primitives = .triangles(indices)
        descriptor.materials = .allFaces(UInt32(index))
        return descriptor
    }

    /// One discharge at `site` (shape `variant`), as three camera-facing ribbons: a translucent
    /// coral glow (material 0), ZAPPED!'s red bolt (1) and a white-hot core (2), tapered at both
    /// ends. Sites 0–3 leave the rim lip, arc up to 13 cm over it and land on the lip again; sites
    /// 4 and 5 climb from the thruster pods up the end caps to the rim.
    static func arc(site: Int, variant: Int) -> [MeshDescriptor] {
        let seed = site &* 7 &+ variant &* 13 &+ 101
        let points = 15
        func h(_ k: Int) -> Float { Float(HoverboardReaction.hash(seed, k)) }
        var path: [SIMD3<Float>] = []
        if site < arcSpans.count {
            let (u0, u1) = arcSpans[site]
            let bulge: Float = 0.07 + 0.06 * h(1)
            for k in 0..<points {
                let s = Float(k) / Float(points - 1)
                let end = k == 0 || k == points - 1
                let jitter = end ? 0 : (h(k &+ 20) - 0.5) * 0.4 / Float(points)
                let r = rim(u0 + (u1 - u0) * (s + jitter), ox: 0.008, oy: 0.008, height: 0.012)
                let zig: Float = end ? 0 : (k.isMultiple(of: 2) ? 1 : -1) * (0.012 + 0.024 * h(k))
                path.append(r.position + r.outward * (0.012 + 0.02 * sin(.pi * s)) + SIMD3(0, bulge * sin(.pi * s) + zig, 0))
            }
        } else {
            let side: Float = site == 4 ? -1 : 1
            let base = SIMD3(endCapBase.x * side, endCapBase.y, endCapBase.z)
            let top = rim(side < 0 ? 0.5 + 0.03 * (h(2) - 0.5) : 0.03 * (h(2) - 0.5), ox: 0.008, oy: 0.008, height: 0.018).position
            for k in 0..<points {
                let s = Float(k) / Float(points - 1)
                let end = k == 0 || k == points - 1
                let zig: Float = end ? 0 : (k.isMultiple(of: 2) ? 1 : -1) * (0.012 + 0.022 * h(k))
                let out = SIMD3<Float>(side, 0, 0) * ((0.045 + 0.03 * h(3)) * sin(.pi * s) + zig * 0.6)
                path.append(base + (top - base) * s + out + SIMD3(0, 0, zig * 0.5))
            }
        }
        // One continuous strip per ribbon: neighbouring segments share their joint (mitred, the
        // mitre capped so a sharp bend never folds the strip back over itself). Separate quads that
        // overlapped at every bend stacked the 45 % glow into visible blocks and opened gaps in the
        // white core at the sharp bends (iPad, 23 November 2026). Only the two tips reach past the
        // line, as before.
        func ribbon(along line: [SIMD3<Float>], widths: [Float], tip: Float, forward: Float, material: UInt32) -> MeshDescriptor {
            var positions: [SIMD3<Float>] = [], indices: [UInt32] = []
            let last = line.count - 1
            let directions = (0..<last).map { simd_normalize(line[$0 + 1] - line[$0]) }
            // The mitre is capped by each segment's length as the camera sees it (the path also
            // zigzags toward the camera, which shortens it on screen).
            let lengths = (0..<last).map { k -> Float in
                let step = line[k + 1] - line[k]
                return simd_length(step - towardCamera * simd_dot(step, towardCamera))
            }
            func side(_ d: SIMD3<Float>) -> SIMD3<Float> {
                let s = simd_cross(d, towardCamera)
                return simd_length(s) > 1e-4 ? simd_normalize(s) : SIMD3(0, 1, 0)
            }
            for k in 0...last {
                var center = line[k] + towardCamera * forward
                let width = widths[k]
                let offset: SIMD3<Float>
                if k == 0 {
                    center -= directions[0] * tip
                    offset = side(directions[0]) * width
                } else if k == last {
                    center += directions[last - 1] * tip
                    offset = side(directions[last - 1]) * width
                } else {
                    let before = side(directions[k - 1]), after = side(directions[k])
                    let sum = before + after
                    let bisector = simd_length(sum) > 1e-4 ? simd_normalize(sum) : before
                    let cosHalf = max(simd_dot(bisector, before), 0.05)
                    let sinHalf = (1 - cosHalf * cosHalf).squareRoot()
                    var mitre = width / cosHalf
                    if sinHalf > 1e-4 { mitre = min(mitre, 0.5 * min(lengths[k - 1], lengths[k]) / sinHalf) }
                    offset = bisector * mitre
                }
                positions += [center - offset, center + offset]
            }
            for k in 0..<last {
                let i = UInt32(k * 2)
                // A quad at a sharp bend can be concave: split it along the diagonal that keeps
                // both triangles flat on screen, so it never folds over itself.
                let q: [UInt32] = [i, i + 2, i + 3, i + 1]
                quad(RimOutline.splitsCleanly(q, positions) ? q : [q[1], q[2], q[3], q[0]], positions, facing: nil, into: &indices)
            }
            var descriptor = MeshDescriptor(name: "discharge.\(site).\(variant).\(material)")
            descriptor.positions = MeshBuffers.Positions(positions)
            descriptor.primitives = .triangles(indices)
            descriptor.materials = .allFaces(material)
            return descriptor
        }
        let taper = (0..<points).map { Float(0.45 + 0.55 * sin(.pi * Double($0) / Double(points - 1))) }
        // The bolt and its white core follow the zigzag exactly.
        let bolt = ribbon(along: path, widths: taper.map { 0.015 * $0 }, tip: 0.0075, forward: 0, material: 1)
        let core = ribbon(along: path, widths: taper.map { 0.0065 * $0 }, tip: 0.00325, forward: 0.004, material: 2)
        // The glow follows the zigzag smoothed (gentle bends, so the mitre is never capped) and is
        // widened by how far the zigzag strays from it there, so it still covers the bolt as wide
        // as the old per-segment glow did (3.4 cm round every point) without stacking.
        var smooth = path
        for _ in 0..<3 {
            smooth = smooth.indices.map { k in
                k == 0 || k == points - 1 ? smooth[k] : (smooth[k - 1] + 2 * smooth[k] + smooth[k + 1]) / 4
            }
        }
        let glowWidths = (0..<points).map { k -> Float in
            let gap = path[k] - smooth[k] // the zigzag's offset from the smoothed line, on screen
            return 0.034 * taper[k] + simd_length(gap - towardCamera * simd_dot(gap, towardCamera))
        }
        let glow = ribbon(along: smooth, widths: glowWidths, tip: 0.017, forward: -0.004, material: 0)
        return [glow, bolt, core]
    }

    /// The expanding energy ring: a band round the whole outline from just outside the rim lip,
    /// 10 cm out and rising 3.5 cm (so it reads from the gameplay camera), its light fading outward
    /// (the field's texture: v 0.03 at the rim, 0.97 at the outer edge), both sides drawn.
    static func pulse() -> MeshDescriptor {
        let columns = 96
        var positions: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = []
        for c in 0...columns {
            let r = rim(Float(c) / Float(columns), ox: -0.004, oy: -0.004, height: 0.016)
            positions.append(r.position)
            positions.append(r.position + r.outward * 0.1 + SIMD3(0, 0.035, 0))
            uvs.append([0.5, 0.03]); uvs.append([0.5, 0.97])
        }
        var indices: [UInt32] = []
        for c in 0..<columns {
            let i = UInt32(c * 2)
            quad([i, i + 2, i + 3, i + 1], positions, facing: nil, into: &indices)
        }
        var descriptor = MeshDescriptor(name: "energyPulse")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        descriptor.primitives = .triangles(indices)
        descriptor.materials = .allFaces(0)
        return descriptor
    }

    /// Where a site's sparks leave the board: the middle of its rim span, or the end cap's foot.
    static func sparkSite(_ site: Int) -> SIMD3<Float> {
        if site < arcSpans.count {
            let (u0, u1) = arcSpans[site]
            let r = rim((u0 + u1) / 2, ox: 0, oy: 0, height: 0.02)
            return r.position + r.outward * 0.01
        }
        let side: Float = site == 4 ? -1 : 1
        return SIMD3(endCapBase.x * side, endCapBase.y + 0.01, endCapBase.z)
    }

    /// Which way a site's sparks fly: out from the board and up (CLEAR rises higher).
    static func sparkDirection(_ site: Int, rising: Bool) -> SIMD3<Float> {
        let outward: SIMD3<Float>
        if site < arcSpans.count {
            let (u0, u1) = arcSpans[site]
            outward = rim((u0 + u1) / 2, ox: 0, oy: 0, height: 0).outward
        } else {
            outward = [site == 4 ? -1 : 1, 0, 0.3]
        }
        return simd_normalize(outward * (rising ? 0.35 : 0.8) + SIMD3(0, rising ? 1 : 0.7, 0))
    }
}
