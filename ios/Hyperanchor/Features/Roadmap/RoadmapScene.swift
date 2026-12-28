import CoreGraphics

/// One frame of the map: everything on it with the height it stands at, for SwiftUI to set (`RoadmapRows`), and the roads
/// under it, for Core Animation to fill (`RoadmapRoads`). All of it in the map's own points: `k` of the screen's to one of
/// them, for text that is larger than usual.
struct RoadmapScene {
    var F: RoadmapLayout.Frame
    var k: Double
    /// The map is on its way: words come up as they go. At rest they are there or they aren't.
    var moving: Bool
    var rows: [RoadmapRow]
    /// iPad, from afar: where the weeks behind you can be tapped, this one first.
    var weeks: Weeks?
    var height: Double
    var roads: RoadmapDrawing

    struct Weeks: Equatable {
        /// The height of this week's dot, and how many there are.
        var top: Double
        var count: Int
    }
}

/// A line of the map.
struct RoadmapRow: Identifiable {
    typealias Placed = RoadmapLayout.Placed

    /// The radius of the sign a route ends at.
    static let end = 12.0

    /// How loud words are: ink, a step under it, or quiet.
    enum Tone: Hashable { case ink, soft, quiet }

    enum What: Hashable {
        /// The next step: a ring to tick, or a plus where there is none yet.
        case next(tick: Bool)
        /// A goal ahead: how far over its line and under it a finger finds it.
        case goal(tone: Tone, bold: Bool, up: Double, low: Double)
        /// A step, something in the way, or a step on offer. `many`: one of several left behind. `words`: how far under its
        /// line a finger finds its words, with what stands under its name.
        case step(many: Bool, up: Double, low: Double, words: Double)
        /// Several steps left behind, in one line.
        case fold
        /// A month begins there, as a road has its stones.
        case mark(String)
        case won(open: Bool)
        case you
    }

    struct Face: Hashable {
        var x: Placed?
        var what: What
        var seen: RoadmapLayout.Seen
        var task: TaskItem?
        /// Ticked a moment ago: its ring is full, and the road goes on in a moment.
        var ticked = false
        /// The step the panel is opened at.
        var lit = false
        /// Under the sheet (iPhone); and right under its edge, where the end of its line would show in the bend of the sheet's corner.
        var under = false
        var cut = false
        var moving = false
        /// Has just left its line: it goes as it was, and nothing on it answers.
        var leaving = false
        /// The goal a route goes to: the road ends at its sign; and how large that is (it springs up as the route gets there).
        var end = false
        var sign = 1.0
        /// The step after the one done, on its way to being the next one (0 to 1); and how much of a next step's words shows.
        var turn = 1.0
        var said = 1.0
        /// How large its ring is as a step after the next one, as a share of the next one's (0: it isn't seen there).
        var least = 9.0 / 17
    }

    var id: String
    var y: Double
    /// How much of it shows: what has just come fades in, what has left fades out.
    var o = 1.0
    /// How large it is, about its place on the road.
    var size = 1.0
    var face: Face
}

/// The roads of one frame.
struct RoadmapDrawing {
    typealias Shape = RoadmapRoad.Shape

    /// Which way is in ink: the one you are on (nil: there is no goal yet), an open goal's, or the one a goal reached came along.
    enum Way: Hashable {
        case lead(String?), open(String), came(String)

        var came: Bool { if case .came = self { true } else { false } }
        /// The goal ahead of you that it goes to.
        var goal: String? {
            switch self {
            case .lead(let id): id
            case .open(let id): id
            case .came: nil
            }
        }
    }

    /// The way to a goal in ink, over the gray ones (another goal opened: one fades out as the other comes in). `over`,
    /// `down`: so far from where it was drawn, once its goal is no longer there.
    struct Ink {
        var key: Way
        var o: Double
        var edge: [Shape] = []
        var ink: [Shape] = []
        var over = 0.0
        var down = 0.0
    }

    /// A goal reached, behind you.
    struct Won {
        var at: CGPoint
        var o: Double
        var open: Bool
    }

    var behind: [Shape] = []
    var gray: [Shape] = []
    var inks: [Ink] = []
    /// The week that is open: its dot, larger.
    var week: (at: CGPoint, r: Double)?
    /// The months along a route: a small line at the road's left side for each.
    var marks: [(at: CGPoint, o: Double)] = []
    /// The route has got to its goal: a ripple goes out from its sign.
    var ripple: (at: CGPoint, r: Double, o: Double)?
    var won: [Won] = []
    var wonSize = 8.0
    /// You, where you stand, and how large.
    var you = CGPoint.zero
    var ring = 17.0
    /// You lean into a turn (to the right: more than 0), and get a little ahead as you drive off.
    var lean = 0.0
    var lift = 0.0
    /// How large you are: you are there first, as the page opens.
    var size = 1.0
}
