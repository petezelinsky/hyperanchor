#include <metal_stdlib>
using namespace metal;

// Speak's way into the night and out of it, and the stars in it (NightCore.swift). There is one sheet of dots over the whole
// window, and both Speak's sign and its sky are cut from it: in the middle of the button it is as fine as the sign and lies on
// the sign's own dots, away from there it opens, and at the sky every dot of it is one of the sky's stars (SkyEngine.swift
// works those out). So whatever goes over the screen is what the sky is made of, and what is left of it is the sky.
// Every dot is a thing of its own here, set in its place once a frame: nothing is worked out for a pixel with no dot on it.
// Positions are in points, y down.

struct NightNow {
    /// The window, the button's middle, the sky's.
    float2 window, button, sky;
    /// How far one dot is from the next in the sign and in the sky; the sky's radius; how far from the button the sheet is the
    /// sky's own.
    float fine, wide, radius, own;
    /// The dark: its front; the wave of light: its width, how far a dot runs with it; how much of the way before the dark's front is
    /// grain.
    float front, crest, run, soft;
    /// How fast the light goes (points a second).
    float speed;
    /// Which dots are gone: those farther from the sky than this, the last so many points of them on their way.
    float leaves, leaving;
    /// The page is dark; a pixel, in points.
    float lit, pixel;
    /// It getting light again: where it was pressed, how far the farthest corner is from there, how long ago (under 0: not yet),
    /// how much later it begins in that corner, how long a place takes, and how far what stands in it rises.
    float far, dawn, spreads, lifts, rises;
    float2 pressed;
    /// How much of all of it is there (Reduce Motion: it fades).
    float shown;
    /// The front of the light.
    float glow;
    /// How far the sky's stars drift apart as it gets light, by how far they are from its middle.
    float parts;
    /// How far the dots are drawn in to the sky's middle now, with the light that draws together there.
    float pull;
    /// How much there is of the wave by now, and of what it left in the sky; how far from the sky's middle the wave still reaches, and
    /// any light.
    float wave, held, beam, near;
    /// The night's color, and the color of its light.
    float4 dark, light;
    /// The first of the sheet's dots and how many there are each way.
    int2 first, count;
};

struct NightStar {
    float2 at;
    float radius;
    float unused;
    float4 color;
};

struct NightDot {
    float4 position [[position]];
    /// From the dot's middle, in points; along its way first.
    float2 off;
    float radius;
    /// Half of how long it is drawn out.
    float reach;
    half4 color;
};

/// The sheet opens over about so many points round the button.
constant float nightOpens = 45.0;

/// 0…1, a star's own, always the same for the same three whole numbers (`SkyMath.hash3`).
static float nightOwn(int2 dot, int k) {
    uint h = (uint(dot.x + 11) * 374761393u + uint(dot.y + 7) * 668265263u + uint(k + 3) * 1442695041u) * 1274126177u;
    h ^= h >> 13;
    h *= 1274126177u;
    return float(h ^ (h >> 16)) / 4294967296.0;
}

static float nightFine(constant NightNow &n, float r) { return (1.0 - smoothstep(0.55 * n.own, n.own, r)) / cosh(min(r / nightOpens, 20.0)); }

/// How light it is at a point by now (`Dawn` says the same).
static float nightLight(constant NightNow &n, float2 p) {
    return n.dawn < 0.0 ? 0.0 : smoothstep(0.0, 1.0, (n.dawn - n.spreads * distance(p, n.pressed) / n.far) / n.lifts);
}

/// Where a dot of the sheet has its place, and how far it is from the next ones there.
static float3 nightPlace(constant NightNow &n, float2 dot) {
    float more = n.wide / n.fine - 1.0;
    // (The dot in the sign's middle is one of the sky's rows and columns; the bit it is off by is made up on the way.)
    float2 middle = (n.button - n.sky) / n.wide, nearest = round(middle), slip = middle - nearest, way = dot - nearest;
    float r = length(dot - middle) * n.wide;
    for (int i = 0; i < 7; i++) {
        way = dot - nearest - slip * smoothstep(0.0, n.own, r);
        r = length(way) * n.wide / (1.0 + more * nightFine(n, r));
    }
    float k = 1.0 + more * nightFine(n, r), slope = more * (nightFine(n, r + 0.5) - nightFine(n, max(0.0, r - 0.5)));
    float apart = sqrt(n.wide / k * n.wide / max(0.35, k + r * slope));
    return float3(r < 0.01 ? n.button : n.button + normalize(way) * r, apart);
}

/// How much of a dot is gone, by how far outside the sky it stands; no two of them at quite the same time, so there is no edge to see.
static float nightGone(constant NightNow &n, float2 home, float luck) {
    return smoothstep(n.leaves - n.leaving, n.leaves, distance(home, n.sky) - n.radius + (luck - 0.5) * 120.0);
}

/// How much of a dot's light its star in the sky gives by itself, so far from the sky's middle (1: its edge): there the stars
/// are smaller and paler, and beyond it there are none (`SkyEngine.draw`).
static float nightStarred(float edge) {
    float t = clamp((edge - 0.5) / 0.5, 0.0, 1.0);
    t = t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
    float size = 1.0 - 0.86 * pow(t, 0.8);
    return size * size * pow(1.0 - t, 0.7);
}

static NightDot nightDot(constant NightNow &n, uint corner, float2 at, float2 along, float radius, float reach, half4 color) {
    NightDot out;
    bool there = radius > 0.02 && color.a > 0.002h;
    float edge = radius + n.pixel;
    float2 unit = float2(corner & 1 ? 1.0 : -1.0, corner & 2 ? 1.0 : -1.0);
    out.off = unit * float2(edge + reach, edge);
    float2 p = at + along * out.off.x + float2(-along.y, along.x) * out.off.y;
    out.position = there ? float4(p.x / n.window.x * 2.0 - 1.0, 1.0 - p.y / n.window.y * 2.0, 0.0, 1.0) : float4(2.0, 2.0, 0.0, 1.0);
    out.radius = radius;
    out.reach = reach;
    out.color = color;
    return out;
}

fragment half4 nightDotFragment(NightDot dot [[stage_in]], constant NightNow &n [[buffer(0)]]) {
    float2 off = float2(max(0.0, abs(dot.off.x) - dot.reach), dot.off.y);
    float there = clamp((dot.radius - length(off)) / n.pixel + 0.5, 0.0, 1.0);
    return dot.color * half(there);
}

// The dark itself.

vertex float4 nightCover(uint corner [[vertex_id]]) {
    return float4(corner == 1 ? 3.0 : -1.0, corner == 2 ? 3.0 : -1.0, 0.0, 1.0);
}

fragment half4 nightCoverFragment(float4 position [[position]], constant NightNow &n [[buffer(0)]]) {
    float2 p = position.xy * n.pixel;
    float d = distance(p, n.button);
    // On a light page the night's edge is grain (the dots before it, `nightGrain`); a dark one goes out under the light.
    float cover = n.lit > 0.5 ? 1.0 - smoothstep(n.front - 36.0, n.front + 0.5 * n.soft + 1.0, d) : clamp((n.front - d) / n.pixel + 0.5, 0.0, 1.0);
    return half4(n.dark) * half(cover * n.shown * (1.0 - nightLight(n, p)));
}

/// The grain at the night's edge: the dots swell until they run together.
vertex NightDot nightGrain(uint corner [[vertex_id]], uint index [[instance_id]], constant NightNow &n [[buffer(0)]]) {
    int2 star = n.first + int2(index % uint(n.count.x), index / uint(n.count.x));
    float3 place = nightPlace(n, float2(star));
    float past = n.front - distance(place.xy, n.button);
    float size = past > 4.0 ? 0.0 : 0.8 * place.z * clamp(1.0 + past / max(n.soft, 0.01), 0.0, 1.0);
    return nightDot(n, corner, place.xy, float2(1, 0), size, 0.0, half4(n.dark));
}

/// The wave of light takes a dot, carries it the last bit of the way to its place, and leaves it as faint as a star of its own.
/// (What the light does to it `Night.Wave` says as well, the same: the dots in the sky's place are its stars, and are drawn as those.)
vertex NightDot nightWave(uint corner [[vertex_id]], uint index [[instance_id]], constant NightNow &n [[buffer(0)]]) {
    int2 star = n.first + int2(index % uint(n.count.x), index / uint(n.count.x));
    float3 place = nightPlace(n, float2(star));
    float2 home = place.xy, out = home - n.button, in = n.sky - home;
    float r = max(length(out), 1e-3), far = max(length(in), 1e-3), past = n.glow - r;
    float luck = nightOwn(star, 47), own = nightOwn(star, 29);
    own *= own;
    own *= own;
    // On a dark page the sign is light. Its dots are these, as large and as bright as they are there: they swell as the dark ones do on a
    // light page (`nightGrain`), and the wave takes them.
    float edge = 0.16 * n.crest, grown = n.lit > 0.5 ? 0.8 * place.z * clamp(1.0 + (n.front - r) / n.soft, 0.0, 1.0) : 0.0;
    float swells = 4.4 * n.fine + 0.4 * max(0.0, n.front + 4.4 * n.fine);
    float sign = smoothstep(0.2, 0.95, grown) * (1.0 - smoothstep(0.5 * swells, swells, r)) * (1.0 - smoothstep(edge, 4.0 * edge, past));
    if (past <= 0.0 && sign <= 0.0) { return nightDot(n, corner, home, float2(1, 0), 0.0, 0.0, half4(0)); }
    float come = smoothstep(0.0, edge, past);
    float on = n.wave * (1.0 - smoothstep(0.14 * n.crest, n.crest, past)) * (1.0 - smoothstep(0.8 * n.beam, 1.2 * n.beam, far + (luck - 0.5) * 60.0));
    float stays = pow(n.held, 1.5 - luck) * (1.0 - smoothstep(0.8 * n.radius, 1.2 * n.radius, far)) * (1.0 - on);
    float all = far < n.radius ? 0.0 : come * (1.0 - smoothstep(0.8 * n.near - 8.0, 1.2 * n.near + 8.0, far + (luck - 0.5) * 0.3 * n.near));
    // (Round the button it is as bright as the sign.)
    float lit = all * (on * mix(mix(0.5, 0.95, luck), 1.0, 1.0 - smoothstep(20.0, 130.0, r)) + stays * mix(0.6, 1.0, luck));
    float large = all * (on + stays * (0.46 + 0.3 * n.held)) * mix(0.74, 1.08, luck) * 0.36 * place.z;
    // (None of them goes while the light is still on it; and where it comes to a stop, that no longer holds them.)
    float held = (1.0 - smoothstep(0.3 * n.crest, n.crest, past)) * clamp(n.speed / 1100.0, 0.0, 1.0);
    float gone = nightGone(n, home, luck) * (1.0 - held), left = come * (1.0 - gone);
    // (in the sky's place its own stars are there by then)
    float quiet = left * (1.0 - nightStarred(far / n.radius)) * mix(0.15, 0.62, own);
    float size = max(max(large, min(grown, 0.38 * place.z) * sign), mix(0.5, 1.0, left) * mix(1.15, 1.8, own) * place.z / n.wide);
    // It is short of its place, and glides there; going out it is drawn toward the sky, but never over the stars that stand there.
    float way = 1.0 - clamp(past / (0.95 * n.crest), 0.0, 1.0), run = n.run * smoothstep(16.0, 150.0, r);
    float2 at = home - out / r * run * way * way * way + in / far * 90.0 * smoothstep(0.0, 200.0, far - n.radius) * gone;
    // (Those round the sky are drawn in with its stars: they are of one piece.)
    at += (n.sky - at) * n.pull * (1.0 - smoothstep(n.radius, 2.2 * n.radius, far));
    // As fast as it goes, so far it is drawn out in one frame: the eye sees one movement.
    float reach = min(0.4 * size, 0.5 * 3.0 * run * way * way * n.speed / (0.95 * n.crest) / 90.0) * come;
    // Where dots of the crest lie over one another the brighter one is seen, and no seams (`max`): so each brings the dark it lies
    // on along. Over a dark page there is only its light.
    float light = max(max(lit, sign), quiet), there = n.shown * (1.0 - nightLight(n, at));
    float4 color = n.lit > 0.5 ? n.light * light : float4(mix(n.dark.rgb, n.light.rgb, light), 1.0);
    return nightDot(n, corner, at, out / r, light > 0.002 ? size : 0.0, reach, half4(color * there));
}

/// A star of the sky, or one on its way into the list: its place, size and color are worked out already.
vertex NightDot nightStar(uint corner [[vertex_id]], uint index [[instance_id]], constant NightNow &n [[buffer(0)]], constant NightStar *stars [[buffer(1)]]) {
    NightStar star = stars[index];
    float light = nightLight(n, star.at);
    // (Going out, the sky lets go of them: they drift apart a little, and are gone sooner than the dark they stand in.)
    float2 at = star.at + (star.at - n.sky) * n.parts * light - float2(0.0, n.rises * light);
    return nightDot(n, corner, at, float2(1, 0), star.radius, 0.0, half4(star.color) * half(n.shown * pow(1.0 - light, 1.6)));
}

/// (Those on their way into the list have the page's own light on them.)
vertex NightDot nightFlying(uint corner [[vertex_id]], uint index [[instance_id]], constant NightNow &n [[buffer(0)]], constant NightStar *stars [[buffer(1)]]) {
    NightStar star = stars[index];
    return nightDot(n, corner, star.at, float2(1, 0), star.radius, 0.0, half4(star.color));
}
