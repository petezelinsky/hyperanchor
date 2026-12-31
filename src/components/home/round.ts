/*
 * Where everything on the ring of the first screen stands (Ring.tsx, Bent.tsx), in the ring's own points.
 *
 * Its eight cards go along a track: straight in front of the reader, and then at both sides it comes round toward them. So
 * the card in front is a plain, flat one, exactly as large as it is drawn; as it leaves, it bends a little along with the
 * track, turns away and grows, and the last ones go by at the reader's sides, too close to be sharp. Nothing on a page can
 * be bent, so each card is cut into strips that stand on the track one beside the other.
 *
 * (Each strip is seen by an eye of its own, all of them in the same place: put into one space together, Chrome cuts them up
 * along each other's planes and loses some of the pieces. And where they stand is written on each, not in a variable of
 * the styles: that would have everything on a card looked through again for every frame.)
 */

export const CARDS = 8;
/** From −CARDS/2 to CARDS/2: how far round the ring something is, by the shorter way. */
export const near = (o: number) => ((((o + CARDS / 2) % CARDS) + CARDS) % CARDS) - CARDS / 2;

/** How wide a card is, in how many strips, and how far it is from one card to the next along the track. */
const WIDE = 340;
export const STRIPS = 10;
const PACE = WIDE + 22;

/**
 * The track: up to where it is straight, up to where it is an arc (and then it goes straight on), how far it has come round
 * by then (radians), and how far the eye is from the front. In a wide window; and in a narrow one, where there is room for
 * little else than the card in front, and it has to come round much sooner to be seen doing it.
 */
const WIDEST = [180, 660, 1.5, 1450];
const NARROWEST = [172, 340, 1, 800];
/** Which of the two it is, or what between them (0…1), in a window that shows `half` of the ring's points to each side. */
export const narrow = (half: number) => Math.max(0, Math.min(1, (800 - half) / 500));

const EVERY = 6;

export function ring(by: number) {
  const [straight, round, turn, eye] = WIDEST.map((n, i) => n + (NARROWEST[i] - n) * by);

  // The track itself, a point of it every few along the way: how far to the side, and how far toward the reader.
  const track = [{ x: 0, z: 0 }];
  for (let s = EVERY; s < PACE * (CARDS / 2 + 1); s += EVERY) {
    const way = turn * Math.max(0, Math.min(1, (s - EVERY / 2 - straight) / (round - straight)));
    const { x, z } = track[track.length - 1];
    track.push({ x: x + Math.cos(way) * EVERY, z: z + Math.sin(way) * EVERY });
  }
  const at = (s: number) => {
    const to = Math.min(track.length - 1.001, Math.abs(s) / EVERY);
    const [p, q] = [track[Math.floor(to)], track[Math.floor(to) + 1]];
    const t = to % 1;
    return { x: (s < 0 ? -1 : 1) * (p.x + (q.x - p.x) * t), z: p.z + (q.z - p.z) * t };
  };
  /** Something flat, `wide` points of it with their middle at `s` of the track: from the one point of it to the other. */
  const flat = (s: number, wide: number) => {
    const [p, q] = [at(s - wide / 2), at(s + wide / 2)];
    const [x, z] = [q.x - p.x, q.z - p.z];
    return `perspective(${eye.toFixed(1)}px) translate3d(${(p.x + x / 2).toFixed(2)}px, 0, ${(p.z + z / 2).toFixed(2)}px) rotateY(${(-Math.atan2(z, x)).toFixed(4)}rad) scaleX(${(Math.hypot(x, z) / wide).toFixed(4)})`;
  };

  return {
    /** The strip `i` of the card `o` places from the front. */
    strip: (o: number, i: number) => flat(o * PACE + ((i + 0.5) / STRIPS - 0.5) * WIDE, WIDE / STRIPS),
    /** What isn't cut on that card: its shadow, the sky. */
    plane: (o: number) => flat(o * PACE, WIDE),
    /**
     * How that card is seen as a whole: the closer it comes, the softer (the ones beside the front are sharp, where there is
     * room for them). It isn't there at all while it is out of the window, nor at the back, where it goes over from one side
     * to the other.
     */
    look(o: number, half = Infinity) {
      const far = Math.abs(o);
      const edge = at(Math.max(0, far * PACE - WIDE / 2));
      const out = edge.z > eye - 40 || (edge.x * eye) / (eye - edge.z) > half + 30;
      const soft = 3.2 * Math.max(0, by - 0.5) * Math.min(1, far) + 2.2 * Math.max(0, far - 1) ** 1.5;
      const there = out ? 0 : Math.max(0, Math.min(1, (CARDS / 2 - 0.3 - far) * 2));
      return { visibility: there ? ("visible" as const) : ("hidden" as const), opacity: there, filter: soft < 0.1 ? "" : `blur(${soft.toFixed(2)}px)` };
    },
    /** How far the card in front goes to its side when the ring turns by one. */
    step: (at(PACE).x * eye) / (eye - at(PACE).z),
  };
}
/** As the page comes: nobody knows its window yet. */
export const FIRST = ring(0);
