/**
 * A pinch of the sky's dots, as the sign of Speak: 21 dots on the sky's grid in a 16 px square, larger and stronger in
 * the middle, fading out toward the corners. When its button is pointed at or focused they wake from the middle out, as a
 * voice wakes the sky (globals.css, .sky-mark); with reduced motion they stay still. It takes the color of its text.
 * On a screen of one pixel per point the two outer rings are drawn a little larger and stronger (globals.css), so they
 * still show as dots there.
 */

/** Ring by ring from the middle: the dots' radius and opacity, when they wake (ms), and where they are. */
const RINGS: { r: number; o: number; at: number; xy: [number, number][] }[] = [
  { r: 1.12, o: 1, at: 0, xy: [[8, 8]] },
  { r: 0.92, o: 1, at: 50, xy: [[4.8, 8], [11.2, 8], [8, 4.8], [8, 11.2]] },
  { r: 0.7, o: 1, at: 100, xy: [[4.8, 4.8], [11.2, 4.8], [4.8, 11.2], [11.2, 11.2]] },
  { r: 0.52, o: 0.72, at: 160, xy: [[1.6, 8], [14.4, 8], [8, 1.6], [8, 14.4]] },
  { r: 0.38, o: 0.5, at: 220, xy: [[1.6, 4.8], [1.6, 11.2], [14.4, 4.8], [14.4, 11.2], [4.8, 1.6], [11.2, 1.6], [4.8, 14.4], [11.2, 14.4]] },
];

export function SkyMark({ size = 16, className = "" }: { size?: number; className?: string }) {
  return (
    <svg className={`sky-mark block flex-none ${className}`} width={size} height={size} viewBox="0 0 16 16" fill="currentColor" aria-hidden="true">
      {RINGS.flatMap(({ r, o, at, xy }, ring) =>
        xy.map(([x, y]) => (
          <circle key={`${x},${y}`} data-ring={ring} cx={x} cy={y} r={r} opacity={o < 1 ? o : undefined} style={at ? { animationDelay: `${at}ms` } : undefined} />
        )),
      )}
    </svg>
  );
}
