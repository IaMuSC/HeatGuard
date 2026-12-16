import Cocoa

/// Where the capybara is drawn: the menu bar (18 pt) or the desktop widget (96 pt).
enum CapybaraStyle: Equatable {
    case menuBar
    case desktop

    var size: CGFloat {
        switch self {
        case .menuBar: return 24
        case .desktop: return 96
        }
    }
}

/// Draws the capybara from the bundled artwork in `Resources/Capybara`.
///
/// Each image is rendered into an explicit bitmap with an alpha channel, so the
/// background stays transparent. Awake: the figure alternates poses on each walk
/// frame and bobs. Asleep: the resting pose breathes slightly, and the desktop
/// widget shows zzz that float up and fade. `phase` drives these small motions.
enum CapybaraIcon {
    /// Number of phases in the full playful animation loop (0.04s/phase = 14.4s @ 25fps).
    static let phaseCount = 360
    private static let zzzLoop = 48

    private static var artwork: [String: CGImage] = [:]
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 1000
        return c
    }()

    /// `clock` is seconds since the app started (desktop scenes run on it: fever cycle, onsen,
    /// barbell reps, the 25-second switch between heat and lifting, and the 60-second stretch).
    static func image(frame: Int, sweatDrops: Int, sleeping: Bool, style: CapybaraStyle,
                      phase: Int = 0, cpuBusy: Double = 0, clock: Double = 0) -> NSImage {
        let f = ((frame % CapybaraModel.frameCount) + CapybaraModel.frameCount) % CapybaraModel.frameCount
        let p = ((phase % phaseCount) + phaseCount) % phaseCount
        let drops = max(0, min(2, sweatDrops))
        // CPU tiers follow the yellow/red thresholds the user set in Settings.
        let settings = Settings.current
        let cpuTier = cpuBusy >= Double(settings.redCPU) ? 2 : (cpuBusy >= Double(settings.yellowCPU) ? 1 : 0)
        let chosen = choosePose(style: style, frame: f, sweatDrops: drops, sleeping: sleeping,
                                phase: p, cpuTier: cpuTier, clock: clock)
        let key = "\(style)-\(f)-\(drops)-\(sleeping)-\(p)-\(cpuTier)-\(chosen.name)-\(Int((chosen.lift * 4096).rounded()))-\(Int((chosen.tilt * 4096).rounded()))-\(chosen.overlayDrops)-\(chosen.music)-\(chosen.blendFrom ?? "")-\(Int(chosen.blendAlpha * 100))" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let image = render(pose: chosen, frame: f, style: style, sleeping: sleeping, phase: p)
        cache.setObject(image, forKey: key)
        return image
    }

    /// Renders into an explicit RGBA bitmap at 2x resolution, cleared to transparent first.
    private static func render(pose: Pose, frame: Int, style: CapybaraStyle,
                               sleeping: Bool, phase: Int) -> NSImage {
        let pixels = Int(style.size * 2)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 32),
              let context = NSGraphicsContext(bitmapImageRep: rep) else {
            return NSImage(size: NSSize(width: style.size, height: style.size))
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let ctx = context.cgContext
        let full = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        ctx.clear(full)
        ctx.scaleBy(x: CGFloat(pixels) / style.size, y: CGFloat(pixels) / style.size)
        draw(in: ctx, style: style, pose: pose, frame: frame, sleeping: sleeping, phase: phase)
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: NSSize(width: style.size, height: style.size))
        image.addRepresentation(rep)
        image.isTemplate = false
        return image
    }

    /// What one frame shows: the picture, its vertical position and tilt, and the overlays
    /// still drawn in code (sweat drops on the sleeping capybara, the ♪ note on the awake one).
    /// Heat, sweat, steam, the barbell and the tongue are all in the artwork, not drawn here.
    private struct Pose: Equatable {
        var name: String
        var lift: CGFloat
        var tilt: CGFloat
        var overlayDrops: Int
        var music: Bool
        /// While two pictures are changing, the picture being faded out and how far the fade is (0..1).
        var blendFrom: String? = nil
        var blendAlpha: CGFloat = 1
    }

    private static func choosePose(style: CapybaraStyle, frame: Int, sweatDrops: Int, sleeping: Bool,
                                   phase: Int, cpuTier: Int, clock: Double) -> Pose {

        if style == .menuBar {
            return statusBarPose(sleeping: sleeping, sweatDrops: sweatDrops, cpuTier: cpuTier, frame: frame)
        }

        // Red (temperature or CPU) switches the Mac off, so the capybara lies down with a fever.
        if sweatDrops >= 2 || cpuTier >= 2 {
            return feverPose(clock: clock)
        }

        if sleeping {
            // Closed: the nap with the orange gag, unchanged.
            if let keyArt = keyframeArt(for: phase) {
                return Pose(name: keyArt, lift: keyframeLift(keyArt), tilt: 0,
                            overlayDrops: 0, music: false)
            }
            // The closed nap stays still: no breathing bob, so the picture does not jump.
            return Pose(name: "desk_sleep", lift: 0, tilt: 0,
                        overlayDrops: 0, music: false)
        }

        // Awake. Heat and CPU load both yellow: they take turns every 25 seconds.
        let hot = sweatDrops >= 1
        let busy = cpuTier >= 1
        if hot && (!busy || Int(clock / 25) % 2 == 0) {
            return onsenPose(red: sweatDrops >= 2, clock: clock)
        }
        if busy {
            return liftPose(clock: clock)
        }
        if let stretch = stretchPose(clock: clock) {
            return stretch
        }
        return wavePose(clock: clock, phase: phase)
    }

    /// Menu-bar state pictures (status_0 … status_9, from the small bar set). Each state
    /// alternates between its two frames: sleep 3/4, normal 1/2, onsen 5/6, exercise 7/8, fever 9/0.
    private static func statusBarPose(sleeping: Bool, sweatDrops: Int, cpuTier: Int, frame: Int) -> Pose {
        let pair: (Int, Int)
        if sleeping {
            pair = (3, 4)
        } else if sweatDrops >= 2 || cpuTier >= 2 {
            pair = (9, 0)
        } else if sweatDrops >= 1 {
            pair = (5, 6)
        } else if cpuTier >= 1 {
            pair = (7, 8)
        } else {
            pair = (1, 2)
        }
        // Onsen frames 5 and 6 differ a lot, so they swap every two ticks instead of every tick (less flicker, still moves).
        let index = pair == (5, 6) ? (frame / 2 % 2 == 0 ? pair.0 : pair.1)
                                   : (frame % 2 == 0 ? pair.0 : pair.1)
        return Pose(name: "status_\(index)", lift: 0, tilt: 0, overlayDrops: 0, music: false)
    }

    /// Fever: fever_1 → fever_2 → fever_3 with smooth crossfade and steady posture.
    private static func feverPose(clock: Double) -> Pose {
        let names = ["fever_1", "fever_2", "fever_3"]
        let stepDuration = 3.0
        let local = clock.truncatingRemainder(dividingBy: stepDuration * Double(names.count))
        let index = Int(local / stepDuration) % names.count
        let intoStep = local - Double(index) * stepDuration
        let current = names[index]
        let previous = names[(index + names.count - 1) % names.count]

        let fadeWindow = 0.45
        if intoStep < fadeWindow {
            let a = CGFloat(intoStep / fadeWindow)
            let lift = groundOffset(previous) * (1 - a) + groundOffset(current) * a
            return Pose(name: current, lift: lift, tilt: 0, overlayDrops: 0, music: false,
                        blendFrom: previous, blendAlpha: a)
        }
        return Pose(name: current, lift: groundOffset(current), tilt: 0,
                    overlayDrops: 0, music: false)
    }

    /// Onsen: steam, then sweat (red: steam, then the flushed face), with a tongue-out
    /// cool-down for 3 seconds every 25 seconds, crossfaded smoothly with steady posture.
    private static func onsenPose(red: Bool, clock: Double) -> Pose {
        let local = clock.truncatingRemainder(dividingBy: 25)
        let nameFor: (Double) -> String = { t in
            if t >= 20 && t < 23 { return "onsen_tongue" }
            if Int(t / 2) % 2 == 0 { return red ? "onsen_steam2" : "onsen_steam1" }
            return red ? "onsen_fever" : "onsen_sweat"
        }
        let current = nameFor(local)

        // Smooth 0.40s crossfade whenever the onsen state changes (at 2s boundaries, 20s, and 23s).
        let fadeWindow = 0.40
        let prevTime = (local - fadeWindow + 25).truncatingRemainder(dividingBy: 25)
        let previous = nameFor(prevTime)
        if previous != current {
            let boundary: Double
            if local >= 23 { boundary = 23 }
            else if local >= 20 { boundary = 20 }
            else { boundary = Double(Int(local / 2) * 2) }
            let elapsed = max(0, local - boundary)
            if elapsed < fadeWindow {
                let a = CGFloat(elapsed / fadeWindow)
                let lift = groundOffset(previous) * (1 - a) + groundOffset(current) * a
                return Pose(name: current, lift: lift, tilt: 0, overlayDrops: 0, music: false,
                            blendFrom: previous, blendAlpha: a)
            }
        }
        return Pose(name: current, lift: groundOffset(current), tilt: 0,
                    overlayDrops: 0, music: false)
    }

    /// Barbell, 7.3 seconds per rep: rest on the ground, pull it off the floor, hold at the top
    /// (strained, then relaxed), drop it, and the bar bounces once on the ground.
    private static func liftPose(clock: Double) -> Pose {
        let local = clock.truncatingRemainder(dividingBy: 7.3)
        // Rest, bend down to grip, pull, hold at the top (strained, then relaxed), drop, bounce.
        let steps: [(start: Double, name: String)] = [
            (0.0, "lift_rest"), (2.5, "lift_grab"), (3.3, "lift_pull"), (4.8, "lift_top1"),
            (5.8, "lift_top2"), (6.6, "lift_drop"), (6.8, "lift_bounce"),
        ]
        var index = 0
        for (i, step) in steps.enumerated() where local >= step.start {
            index = i
        }
        let current = steps[index]
        let fadeWindow = (current.name == "lift_drop" || current.name == "lift_bounce") ? 0.14 : 0.45
        let previous = steps[(index + steps.count - 1) % steps.count].name
        if local - current.start < fadeWindow {
            let a = CGFloat((local - current.start) / fadeWindow)
            let lift = groundOffset(previous) * (1 - a) + groundOffset(current.name) * a
            return Pose(name: current.name, lift: lift, tilt: 0, overlayDrops: 0, music: false,
                        blendFrom: previous, blendAlpha: a)
        }
        return Pose(name: current.name, lift: groundOffset(current.name),
                    tilt: 0, overlayDrops: 0, music: false)
    }

    /// Every 60 seconds (first at 30 s) the awake capybara stretches for 3 seconds:
    /// idle → arms up → stretch → arms down → idle. Each change fades over 0.3 s, so the body
    /// does not jump in size. Nil means no stretch right now.
    private static func stretchPose(clock: Double) -> Pose? {
        let local = (clock + 30).truncatingRemainder(dividingBy: 60)
        guard local < 3.0 else { return nil }
        let steps: [(start: Double, name: String)] = [
            (0.0, "idle"), (0.6, "stretch_up"), (1.2, "stretch"), (2.0, "stretch_down"), (2.6, "idle"),
        ]
        var index = 0
        for (i, step) in steps.enumerated() where local >= step.start {
            index = i
        }
        let current = steps[index]
        let fadeWindow = 0.3
        if index > 0, local < current.start + fadeWindow {
            let from = steps[index - 1].name
            let a = CGFloat((local - current.start) / fadeWindow)
            let lift = groundOffset(from) * (1 - a) + groundOffset(current.name) * a
            return Pose(name: current.name, lift: lift, tilt: 0, overlayDrops: 0, music: false,
                        blendFrom: from, blendAlpha: a)
        }
        return Pose(name: current.name, lift: groundOffset(current.name), tilt: 0, overlayDrops: 0, music: false)
    }

    /// Awake and calm: the capybara sits still, and waves for 2.4 seconds every 20 seconds.
    /// Only the pictures change, with no bounce, sway or tilt, so the screen does not shake.
    private static func wavePose(clock: Double, phase: Int) -> Pose {
        let local = clock.truncatingRemainder(dividingBy: 20)
        let name: String
        if local < 2.4 {
            name = Int(local / 0.6) % 2 == 0 ? "wave_1" : "wave_2"
        } else {
            name = "idle"
        }
        return Pose(name: name, lift: 0, tilt: 0, overlayDrops: 0,
                    music: (48..<120).contains(phase) || (210..<282).contains(phase))
    }

    /// Vertical nudge (upward positive, fraction of the canvas) that puts a picture's ground line
    /// on y=483/512, the same line as the nap and idle pictures. Measured from the artwork.
    private static func groundOffset(_ name: String) -> CGFloat {
        let bottoms: [String: CGFloat] = [
            // Barbell frames: measured on the body only (the plates reach lower and would move the hips).
            "lift_rest": 484, "lift_drop": 484, "lift_bounce": 484,
            "lift_grab": 484, "lift_pull": 484, "lift_top1": 484, "lift_top2": 484,
            "stretch_up": 483, "stretch": 483, "stretch_down": 483,
            "fever_1": 482, "fever_2": 482, "fever_3": 482,
            "k_drop": 487, "k_surprise": 487, "k_paw": 487, "k_nose_hold": 476,
            "k_on_nose_noorange": 484, "k_head_up_noorange": 484,
        ]
        guard let bottom = bottoms[name] else { return 0 }
        // Rows are counted from the top. A larger row is lower on screen, so move up by the difference.
        return (bottom - 483) / 512
    }

    private static func draw(in ctx: CGContext, style: CapybaraStyle, pose: Pose, frame: Int,
                             sleeping: Bool, phase: Int) {
        let s = style.size
        // Sleep gag timeline on desktop (240 phases @ 0.0625s = 15s @ 16fps):
        //   0..147   cozy sleep, orange on the head
        // 148..163   orange wobbles on the head
        // 164..181   orange falls to the ground
        // 182..238   hand-drawn keyframes: surprised, reaches out with a paw, puts the orange
        //            on its nose, looks up and the orange rolls back onto its head, then the
        //            head comes down again
        // 239        back to the nap, orange on the head
        let name = pose.name
        let lift = pose.lift
        let tilt = pose.tilt
        let overlayDrops = pose.overlayDrops
        let isFever = name.hasPrefix("fever_")

        let inset: CGFloat = style == .menuBar ? 0 : 3
        let rect = CGRect(x: inset, y: inset + lift * s, width: s - inset * 2, height: s - inset * 2)
        // A fade between two pictures: the old one underneath, the new one on top at `blendAlpha`.
        // The old picture stays fully opaque underneath; the new one fades in on top. Fading both
        // would make the middle of the change see-through, which looked like flicker.
        if let from = pose.blendFrom, let fromArt = image(named: from) {
            ctx.saveGState()
            ctx.draw(fromArt, in: rect)
            ctx.restoreGState()
        }
        let art = image(named: name, tightCrop: style == .menuBar)
        if let art {
            ctx.saveGState()
            ctx.setAlpha(pose.blendFrom == nil ? 1 : pose.blendAlpha)
            if tilt != 0 {
                let cx = rect.midX
                let cy = rect.midY
                ctx.translateBy(x: cx, y: cy)
                ctx.rotate(by: tilt)
                ctx.translateBy(x: -cx, y: -cy)
            }
            if style == .menuBar {
                // Aspect-fit the tight-cropped figure so it fills the full menu bar height.
                let aw = CGFloat(art.width)
                let ah = CGFloat(art.height)
                let scale = min(rect.width / aw, rect.height / ah)
                let drawSize = CGSize(width: aw * scale, height: ah * scale)
                let drawRect = CGRect(
                    x: rect.midX - drawSize.width / 2,
                    y: rect.midY - drawSize.height / 2,
                    width: drawSize.width,
                    height: drawSize.height
                )
                ctx.draw(art, in: drawRect)
            } else {
                ctx.draw(art, in: rect)
            }
            ctx.restoreGState()
        }

        // Sweat: drops on the head's upper-right, falling a little with each walk frame.
        let dropSize = s * (style == .menuBar ? 0.05 : 0.035)
        let spots: [CGPoint] = style == .menuBar
            ? [CGPoint(x: 0.76 * s, y: 0.80 * s)]
            : [CGPoint(x: 0.72 * s, y: 0.82 * s), CGPoint(x: 0.84 * s, y: 0.74 * s)]
        let fall = CGFloat(frame % CapybaraModel.frameCount) * dropSize * 0.4
        for index in 0..<min(overlayDrops, spots.count) {
            let p = spots[index]
            drawDrop(in: ctx, at: CGPoint(x: p.x, y: p.y - fall), radius: dropSize)
        }

        guard style == .desktop else { return }

        if sleeping {
            // The fever pictures carry their own cold patch and orange, so no zzz or loose orange.
            guard !isFever else { return }
            if phase < 246 || phase >= 351 {
                drawZzz(size: s, phase: phase)
            }
            drawSleepOrange(in: ctx, size: s, phase: phase, lift: lift)
        } else if pose.music {
            drawMusicNote(size: s, phase: phase)
        }
    }

    /// Where the hand-drawn pictures change. Each change gets `blendFrames` in-between frames.
    private static let keyframeChanges: [(phase: Int, from: String, to: String)] = [
        (190, "k_drop", "k_surprise"),
        (200, "k_surprise", "k_paw"),
        (209, "k_paw", "k_nose_hold"),
        (221, "k_nose_hold", "k_on_nose"),
        (229, "k_on_nose", "k_head_up"),
        (235, "k_head_up", "k_on_nose"),
    ]
    private static let blendFrames = 2

    /// The picture to fade out of, and how far along the fade this frame is (0..1), if any.
    private static func keyframeBlend(phase: Int) -> (from: String, t: CGFloat)? {
        for change in keyframeChanges where (change.phase..<(change.phase + blendFrames)).contains(phase) {
            return (change.from, CGFloat(phase - change.phase + 1) / CGFloat(blendFrames + 1))
        }
        return nil
    }

    /// Vertical nudge (fraction of the canvas, upward positive) that puts each keyframe's ground
    /// line on the same level as the nap picture. Measured from the artwork: the bottom of the
    /// body sits at y=483/512 in the nap picture.
    private static func keyframeLift(_ name: String) -> CGFloat {
        groundOffset(name)
    }

    /// Hand-drawn keyframes for the "grab the orange" part of the gag.
    /// `k_drop`..`k_nose_hold` (273..<332) have the orange baked in;
    /// `k_on_nose_noorange` (332..<338) & `k_head_up_noorange` (338..<345) launch the orange,
    /// then the capybara immediately lies back down (`desk_sleep`) while the orange arcs onto its head.
    private static func keyframeArt(for phase: Int) -> String? {
        switch phase {
        case 273..<285: return "k_drop"
        case 285..<300: return "k_surprise"
        case 300..<314: return "k_paw"
        case 314..<332: return "k_nose_hold"
        case 332..<338: return "k_on_nose_noorange"
        case 338..<345: return "k_head_up_noorange"
        default: return nil
        }
    }

    /// The loose orange during the sleep gag. Shown on the head while napping (0..<222),
    /// wobbling (222..<246), falling/bouncing (246..<273), and tossed in one smooth arc
    /// from the nose onto the sleeping head (332..<360). Hidden during 273..<332.
    private static func drawSleepOrange(in ctx: CGContext, size s: CGFloat, phase: Int, lift: CGFloat) {
        guard phase < 273 || phase >= 332 else { return }
        let width = 0.125 * s
        // Anchor point = bottom contact point where the orange touches the capybara's head.
        let sleepContact = CGPoint(x: 0.27 * s, y: 0.425 * s + lift * s)
        let groundPos = CGPoint(x: 0.12 * s, y: 0.11 * s)
        let nosePos = CGPoint(x: 0.21 * s, y: 0.56 * s)
        let sleepCenter = CGPoint(x: 0.27 * s, y: 0.48 * s + lift * s)

        var pivot = sleepContact
        var angle: CGFloat = 0
        var anchorAtBottom = true
        switch phase {
        case 222..<246:
            // Wobbles like an inverted pendulum pivoted at the bottom contact point on the head:
            // contact point stays planted while the stem/top sways left and right!
            let t = Double(phase - 222) / 23.0
            let osc = sin(t * 4.5 * .pi)
            let maxTilt = 0.14 + 0.26 * t
            angle = CGFloat(osc * maxTilt)
            pivot = CGPoint(x: sleepContact.x + CGFloat(osc * 0.008 * t) * s, y: sleepContact.y)
        case 246..<273:
            anchorAtBottom = false
            let step = phase - 246
            if step <= 15 {
                let t = CGFloat(step) / 15.0
                pivot = CGPoint(x: sleepCenter.x + (groundPos.x - sleepCenter.x) * t,
                                y: sleepCenter.y + (groundPos.y - sleepCenter.y) * t * t)
                angle = -t * 1.1
            } else {
                let bt = Double(step - 15) / 11.0
                let bounce = sin(bt * .pi) * 0.035 * (1.0 - bt * 0.5)
                pivot = CGPoint(x: groundPos.x, y: groundPos.y + CGFloat(bounce) * s)
                angle = -1.1
            }
        case 332..<338:
            // Rests on the nose just before the head flicks up.
            anchorAtBottom = false
            pivot = nosePos
            angle = 0
        case 338..<360:
            // One continuous parabolic arc from nose straight onto `sleepCenter`
            // while the capybara flicks up and immediately lies back down.
            anchorAtBottom = false
            let t = CGFloat(phase - 338) / 21.0
            let arc = sin(Double(t) * .pi) * 0.24 * Double(s)
            pivot = CGPoint(
                x: nosePos.x + (sleepCenter.x - nosePos.x) * t,
                y: nosePos.y + (sleepCenter.y - nosePos.y) * t + CGFloat(arc)
            )
            angle = -0.35 * sin(Double(t) * .pi)
        default:
            break
        }

        ctx.saveGState()
        ctx.translateBy(x: pivot.x, y: pivot.y)
        ctx.rotate(by: angle)
        drawOrangeSprite(in: ctx, width: width, anchorAtBottom: anchorAtBottom)
        ctx.restoreGState()
    }

    private static func drawOrangeSprite(in ctx: CGContext, width w: CGFloat, anchorAtBottom: Bool = false) {
        guard let sprite = image(named: "orange", tightCrop: true) else {
            drawWholeOrange(in: ctx, radius: w / 2.4)
            return
        }
        let h = w * CGFloat(sprite.height) / CGFloat(sprite.width)
        let yOffset = anchorAtBottom ? 0 : -h * 0.45
        ctx.draw(sprite, in: CGRect(x: -w / 2, y: yOffset, width: w, height: h))
    }

    private static func drawWholeOrange(in ctx: CGContext, radius r: CGFloat) {
        let bodyRect = CGRect(x: -r, y: -r * 0.94, width: r * 2, height: r * 1.88)
        // Plump tangerine body with matching dark outline
        ctx.setFillColor(CGColor(red: 1.0, green: 0.56, blue: 0.10, alpha: 1))
        ctx.fillEllipse(in: bodyRect)
        ctx.setStrokeColor(CGColor(red: 0.34, green: 0.20, blue: 0.12, alpha: 1))
        ctx.setLineWidth(max(1.0, r * 0.16))
        ctx.strokeEllipse(in: bodyRect)
        // Warm shading & glossy highlight
        ctx.setFillColor(CGColor(red: 1.0, green: 0.80, blue: 0.38, alpha: 0.78))
        ctx.fillEllipse(in: CGRect(x: -r * 0.52, y: r * 0.16, width: r * 0.58, height: r * 0.44))
        // Tiny stem
        ctx.setStrokeColor(CGColor(red: 0.36, green: 0.24, blue: 0.12, alpha: 1))
        ctx.setLineWidth(max(1.0, r * 0.16))
        ctx.move(to: CGPoint(x: 0, y: r * 0.84))
        ctx.addLine(to: CGPoint(x: 0, y: r * 1.15))
        ctx.strokePath()
        // Green leaf
        let leaf = CGMutablePath()
        leaf.move(to: CGPoint(x: 0, y: r * 0.96))
        leaf.addQuadCurve(to: CGPoint(x: r * 0.70, y: r * 1.32),
                          control: CGPoint(x: r * 0.48, y: r * 0.90))
        leaf.addQuadCurve(to: CGPoint(x: 0, y: r * 0.96),
                          control: CGPoint(x: r * 0.22, y: r * 1.38))
        ctx.setFillColor(CGColor(red: 0.26, green: 0.72, blue: 0.28, alpha: 1))
        ctx.addPath(leaf)
        ctx.fillPath()
    }

    private static func drawSpeedLines(in ctx: CGContext, size s: CGFloat, phase: Int) {
        let offset = CGFloat(phase % 8) / 8.0 * 0.08 * s
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(red: 0.45, green: 0.72, blue: 0.98, alpha: 0.65))
        ctx.setLineWidth(max(1.2, 0.018 * s))
        ctx.setLineCap(.round)
        for (idx, yFrac) in [0.30, 0.48, 0.65].enumerated() {
            let y = CGFloat(yFrac) * s
            let len = (idx == 1 ? 0.14 : 0.10) * s
            let x1 = 0.06 * s + offset * 0.5
            ctx.move(to: CGPoint(x: x1, y: y))
            ctx.addLine(to: CGPoint(x: x1 + len, y: y))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawHeatSteam(in ctx: CGContext, size s: CGFloat, phase: Int, intense: Bool) {
        let count = intense ? 3 : 2
        ctx.saveGState()
        ctx.setLineWidth(max(1.2, 0.02 * s))
        ctx.setLineCap(.round)
        for i in 0..<count {
            let t = CGFloat((phase + i * 11) % 32) / 32.0
            let alpha = sin(Double(t) * .pi) * (intense ? 0.85 : 0.55)
            let color = intense
                ? CGColor(red: 0.98, green: 0.36, blue: 0.22, alpha: CGFloat(alpha))
                : CGColor(red: 0.98, green: 0.65, blue: 0.24, alpha: CGFloat(alpha))
            ctx.setStrokeColor(color)
            let baseX = (0.34 + CGFloat(i) * 0.14) * s
            let baseY = (0.84 + t * 0.12) * s
            let sway = CGFloat(sin(Double(t) * 4.0 * .pi)) * 0.02 * s
            ctx.move(to: CGPoint(x: baseX, y: baseY))
            ctx.addQuadCurve(to: CGPoint(x: baseX + sway, y: baseY + 0.08 * s),
                             control: CGPoint(x: baseX - sway, y: baseY + 0.04 * s))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private static func drawStartleMark(size s: CGFloat, phase: Int) {
        let bounce = sin(Double(phase - 182) * 0.7) * 0.03 * Double(s)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 0.16 * s),
            .foregroundColor: NSColor(calibratedRed: 0.96, green: 0.28, blue: 0.22, alpha: 1),
        ]
        ("!" as NSString).draw(at: CGPoint(x: 0.74 * s, y: 0.76 * s + CGFloat(bounce)), withAttributes: attributes)
    }

    private static func drawMusicNote(size s: CGFloat, phase: Int) {
        let local = phase % 48
        let t = CGFloat(local) / 48.0
        let alpha = sin(Double(t) * .pi)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 0.11 * s),
            .foregroundColor: NSColor(calibratedRed: 0.96, green: 0.46, blue: 0.58, alpha: CGFloat(alpha)),
        ]
        ("♪" as NSString).draw(at: CGPoint(x: 0.76 * s, y: 0.68 * s + t * 0.14 * s), withAttributes: attributes)
    }

    private static func image(named name: String, tightCrop: Bool = false) -> CGImage? {
        let key = tightCrop ? "\(name)#tight" : name
        if let cached = artwork[key] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Capybara"),
              let source = NSImage(contentsOf: url),
              let cg = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let result = tightCrop ? (croppedToOpaqueBounds(cg) ?? cg) : cg
        artwork[key] = result
        return result
    }

    private static func croppedToOpaqueBounds(_ cg: CGImage) -> CGImage? {
        let w = cg.width
        let h = cg.height
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minX = w, maxX = -1, minY = h, maxY = -1
        for y in 0..<h {
            for x in 0..<w {
                if rgba[(y * w + x) * 4 + 3] > 12 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        let cropRect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        return cg.cropping(to: cropRect)
    }

    /// A teardrop: a circle with a point at the top.
    private static func drawDrop(in ctx: CGContext, at p: CGPoint, radius r: CGFloat) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: p.x, y: p.y + r * 2.2))
        path.addLine(to: CGPoint(x: p.x + r, y: p.y))
        path.addArc(center: p, radius: r, startAngle: 0, endAngle: -.pi, clockwise: true)
        path.closeSubpath()
        ctx.setFillColor(CGColor(red: 0.42, green: 0.72, blue: 1.0, alpha: 1))
        ctx.addPath(path)
        ctx.fillPath()
    }

    /// Each zzz rises from a fixed start over one loop of `phaseCount` phases, offset in time,
    /// and fades as it goes, so the three letters appear to drift up one after another.
    private static func drawZzz(size s: CGFloat, phase: Int) {
        let letters: [(text: String, x: CGFloat, y: CGFloat, font: CGFloat, offset: Int)] = [
            ("z", 0.62 * s, 0.60 * s, 0.05 * s, 0),
            ("z", 0.70 * s, 0.70 * s, 0.065 * s, 3),
            ("Z", 0.79 * s, 0.80 * s, 0.08 * s, 6),
        ]
        for letter in letters {
            let t = CGFloat(((phase + letter.offset) % zzzLoop)) / CGFloat(zzzLoop)
            let alpha = max(0, 1 - t)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: letter.font),
                .foregroundColor: NSColor(calibratedRed: 0.36, green: 0.46, blue: 0.78, alpha: alpha),
            ]
            (letter.text as NSString).draw(at: CGPoint(x: letter.x, y: letter.y + t * 0.12 * s),
                                           withAttributes: attributes)
        }
    }
}
