/*
 * Painting the Roadmap, and finding what is under a point of it. Quiet at rest: under today's line, in gray, what got
 * done (a dot for every step, from afar a dot a week, and a check where a goal was reached); over it a fine line for
 * every goal ahead, the way to the goal you are heading for in ink from the arrow that is you, solid where steps are
 * planned and dotted where nothing is planned yet; and every goal by name where it is likely to be reached. The rest
 * comes when it is pointed at or chosen. Nothing here moves by itself, and nothing casts a shadow.
 */
import { dayShort, formatShort, MONTHS, MONTHS_SHORT } from "@/lib/dates";
import { tr, trn } from "@/lib/i18n";
import { layout, type Geo, type LaneAt, type Layout, type View } from "./geometry";
import { clamp, dayDate, monthStart, weekOf, ymdOf, type Ahead, type Hurdle, type Step, type World } from "./world";

/** The map's inks, read from the theme (the tokens' `--map-*` grays and the app's inks). */
export type Palette = {
  bg: string;
  ink: string;
  ink2: string;
  ink3: string;
  faint: string;
  rail: string;
  railDots: string;
  past: string;
  dot: string;
  ring: string;
  tick: string;
  band: string;
  bandOn: string;
};

/** What is under the pointer (or the keyboard): a goal, a goal reached, a step, an obstacle, or a week behind you. */
export type Mark =
  | { kind: "goal" | "reached"; g: string; at: "ring" | "name" | "lane"; u: number; w: number }
  | { kind: "step"; g: string; s: Step; u: number; w: number }
  | { kind: "obstacle"; g: string; h: Hurdle; u: number; w: number }
  | { kind: "week"; a: number; u: number };

export const sameMark = (p: Mark | null, q: Mark | null) => {
  if (!p || !q || p.kind !== q.kind) return p === q;
  if (p.kind === "week") return q.kind === "week" && p.a === q.a;
  if (p.kind === "step") return q.kind === "step" && p.g === q.g && p.s.key === q.s.key;
  if (p.kind === "obstacle") return q.kind === "obstacle" && p.h.id === q.h.id;
  return q.kind === p.kind && p.g === q.g;
};

export type Rect = { x: number; y: number; w: number; h: number };

/** What to paint besides the map: what is pointed at, what is open, and where words must not go (the chip, the panel). */
export type Paint = { hover: Mark | null; sel: string | null; week: number | null; blocks: Rect[]; font: string };

type Placed = { g: string; s: Step; u: number; w: number };
/** What the last painting put where, for finding what is under a point. */
export type Seen = {
  lo: Layout;
  rings: { g: string; u: number; w: number; reached: boolean }[];
  beads: Placed[];
  dots: Placed[];
  obst: { g: string; h: Hurdle; u: number; w: number }[];
  boxes: (Rect & { g: string; kind: "goal" | "reached" })[];
  /** Where the calendar's marks start. */
  x0: number;
  /** The arrow: on today's line, on the way you are on. */
  you: { x: number; y: number };
};

const TAU = Math.PI * 2;

/** The goal the way is drawn to: the one chosen, else the one the next step is for, else the first ahead. */
function leadOf(W: World, sel: string | null) {
  if (sel && W.by.get(sel)?.kind === "goal") return sel;
  return W.queue[0]?.goal.id ?? W.goals[0]?.id ?? null;
}

export function draw(ctx: CanvasRenderingContext2D, W: World, G: Geo, v: View, pal: Palette, o: Paint): Seen {
  const Lo = layout(W, G, v);
  const { VW, VH, FW, R } = G;
  const { U, uYou, z } = Lo;
  const far = z < 5;
  const near = z >= 9;
  const hov = o.hover;
  const sel = o.sel;
  const fam = o.font;
  const X = (w: number) => G.cross + w;
  const Y = (u: number) => VH - u;
  const seen: Seen = { lo: Lo, rings: [], beads: [], dots: [], obst: [], boxes: [], x0: 0, you: { x: 0, y: 0 } };
  const uB = -30;
  const uT = VH + 30;
  const lead = leadOf(W, sel);
  const tgt = lead ? (Lo.by.get(lead) ?? null) : null;
  const hot = hov && hov.kind !== "week" ? hov.g : null;
  const isOn = (id: string) => hot === id || sel === id;
  const ahead = (id: string) => W.by.get(id) as Ahead;
  const boxes: Rect[] = [...o.blocks];
  const later: Rect[] = [];

  const free = (b: Rect) => boxes.every((c) => !(b.x < c.x + c.w && c.x < b.x + b.w && b.y < c.y + c.h && c.y < b.y + b.h));
  // Words over lines keep a rim of the page round them.
  const say = (t: string, x: number, y: number, col: string) => {
    ctx.lineWidth = 4;
    ctx.lineJoin = "round";
    ctx.strokeStyle = pal.bg;
    ctx.strokeText(t, x, y);
    ctx.fillStyle = col;
    ctx.fillText(t, x, y);
  };
  const disc = (x: number, y: number, r: number, col: string) => {
    ctx.beginPath();
    ctx.arc(x, y, r, 0, TAU);
    ctx.fillStyle = col;
    ctx.fill();
  };
  const ring = (x: number, y: number, r: number, col: string, wd: number, dash: number[] = []) => {
    ctx.beginPath();
    ctx.arc(x, y, r, 0, TAU);
    ctx.fillStyle = pal.bg;
    ctx.fill();
    ctx.lineWidth = wd;
    ctx.strokeStyle = col;
    ctx.setLineDash(dash);
    ctx.stroke();
    ctx.setLineDash([]);
  };
  const diamond = (x: number, y: number, r: number, col: string, wd: number, fill: string) => {
    ctx.beginPath();
    ctx.moveTo(x, y - r);
    ctx.lineTo(x + r, y);
    ctx.lineTo(x, y + r);
    ctx.lineTo(x - r, y);
    ctx.closePath();
    ctx.fillStyle = fill;
    ctx.fill();
    ctx.lineJoin = "miter";
    ctx.lineWidth = wd;
    ctx.strokeStyle = col;
    ctx.stroke();
    ctx.lineJoin = "round";
  };
  // A word cut to a width, with an ellipsis.
  const fit = (t: string, room: number) => {
    if (ctx.measureText(t).width <= room) return t;
    let s = t;
    while (s.length > 1 && ctx.measureText(`${s}…`).width > room) s = s.slice(0, -1);
    return `${s.trimEnd()}…`;
  };

  ctx.save();
  ctx.fillStyle = pal.bg;
  ctx.fillRect(0, 0, VW, VH);
  ctx.textBaseline = "alphabetic";
  ctx.textAlign = "left";

  // ── The calendar down the side: the months, the weeks and days when close, and Today on its line.
  const right = G.rulerRight;
  const x0 = right ? G.cross - G.rulerGap - G.TK : G.tickX;
  const RX = right ? x0 - 10 : G.rulerX;
  const tA = Lo.T(-40);
  const tB = Lo.T(VH + 40);
  const dayLines = z >= 60;
  const weekLines = !dayLines && z >= 9;
  const yNow = Y(uYou);
  const todayOn = uYou > 8 && uYou < VH - 8;
  seen.x0 = x0;

  // A week pointed at, or open: a quiet band across the lines.
  const wk = hov?.kind === "week" ? hov.a : o.week;
  if (wk !== null) {
    const ba = Y(Math.min(U(wk + 7), uYou));
    const bb = Y(U(wk));
    if (bb > ba + 1) {
      ctx.beginPath();
      ctx.roundRect(x0 - 8, ba, X(Lo.span) + 14 - (x0 - 8), bb - ba, 5);
      ctx.fillStyle = hov?.kind !== "week" ? pal.bandOn : pal.band;
      ctx.fill();
    }
  }

  type Word = { u: number; t: string; kind: "month" | "year" | "day" | "week" };
  const words: Word[] = [];
  if (dayLines) for (let d = Math.floor(tA); d < tB; d++) words.push({ u: U(d + 0.5), t: `${dayShort(dayDate(d))} ${ymdOf(d).d}`, kind: "day" });
  if (weekLines) for (let d = weekOf(Math.floor(tA)); d < tB; d += 7) if (ymdOf(d).d > 3) words.push({ u: U(d), t: formatShort(dayDate(d)), kind: "week" });
  let { y: yy, m: mm } = ymdOf(Math.floor(tA));
  while (monthStart(yy, mm) <= tB) {
    const year = mm === 1 && !dayLines;
    words.push({ u: U(monthStart(yy, mm)), t: dayLines ? MONTHS[mm - 1] : year ? String(yy) : MONTHS_SHORT[mm - 1], kind: year ? "year" : "month" });
    if (++mm > 12) {
      mm = 1;
      yy++;
    }
  }
  const put = (t: string, yb: number, font: string, col: string) => {
    ctx.font = font;
    const tw = ctx.measureText(t).width;
    const xa = right ? RX - tw : RX;
    if (!free({ x: xa - 2, y: yb - 12, w: tw + 4, h: 16 })) return false;
    ctx.fillStyle = col;
    ctx.fillText(t, xa, yb);
    return true;
  };
  const placed: number[] = [];
  const today = tr("Today");
  const todayFont = `600 12px ${fam}`;
  const said = todayOn && put(today, yNow + 4, todayFont, pal.ink);
  if (said) placed.push(yNow + 4);
  const rank = (w: Word) => (w.kind === "month" || w.kind === "year" ? 2 : w.kind === "day" ? 1 : 0);
  words.sort((p, q) => rank(q) - rank(p));
  for (const w of words) {
    const yb = Math.round(Y(w.u) + 4);
    if (yb < 16 || yb > VH - 6) continue;
    // A week gives way to the month beside it.
    if (placed.some((p) => Math.abs(p - yb) < (w.kind === "week" ? 24 : 18))) continue;
    const font = `${w.kind === "year" ? 600 : w.kind === "week" ? 400 : 500} 12px ${fam}`;
    if (put(w.t, yb, font, w.kind === "year" ? pal.ink2 : w.kind === "week" ? pal.faint : pal.ink3)) placed.push(yb);
  }

  // Beside it, while a week behind you is pointed at or open: a mark for every week (close up, every day), as long as
  // what got done then was big.
  const tick = (uu: number, done: number, ref: number) => {
    const y = Math.round(Y(uu));
    const ld = done > 0 ? Math.max(4, Math.round(G.TK * Math.pow(Math.min(1, done / ref), 0.9))) : 0;
    if (y < 3 || y > VH - 3 || !ld || y < yNow + 3 || !free({ x: x0, y: y - 2, w: G.TK, h: 4 })) return;
    ctx.fillStyle = pal.tick;
    ctx.fillRect(x0, y - 1, ld, 2);
  };
  if (wk !== null && !near) {
    for (let a = weekOf(Math.floor(tA)); a < tB && a <= W.NOW; a += 7) tick(Math.min(U(a + 3.5), uYou - 6), W.weekEffort(a), W.ref.week);
  } else if (wk !== null) for (let n = Math.max(W.T0, Math.floor(tA)); n < tB && n <= W.NOW; n++) tick(U(n + 0.5), W.dayEffort(n), W.ref.day);

  // Today: one line across the map. Under it is what happened, over it what is planned and likely.
  if (todayOn) {
    // With the calendar on the left (on a phone), the line starts after the word, however long it is in the language.
    ctx.font = todayFont;
    const from = right || !said ? x0 : Math.max(x0, RX + ctx.measureText(today).width + 6);
    ctx.fillStyle = pal.ink;
    ctx.fillRect(from, yNow - 0.5, FW - from, 1);
  }

  // ── A line for every goal. Behind today it is what happened, in gray: a dot for every step done (from afar a dot a
  //    week, bigger for a fuller week). Ahead it is the plan: a fine line, dotted where nothing is planned yet. Pointed
  //    at, a line says the rest: it turns dark, with a ring for every step planned and a diamond where something
  //    stands in the way.
  const trace = (l: LaneAt, f: number, t: number, run: number) => {
    const k0 = l.ub - R;
    const xr = X(l.w);
    ctx.moveTo(X(Lo.wOf(l, f)), Y(f));
    if (f < k0) ctx.lineTo(xr, Y(Math.min(t, k0)));
    if (t > k0) {
      const fa = Math.asin(clamp((Math.max(f, k0) - k0) / R, 0, 1));
      const ta = Math.asin(clamp((Math.min(t, l.ub) - k0) / R, 0, 1));
      for (let q = 1; q <= 8; q++) {
        const th = fa + ((ta - fa) * q) / 8;
        ctx.lineTo(xr + R * (1 - Math.cos(th)), Y(k0 + R * Math.sin(th)));
      }
      if (run && t >= l.ub) ctx.lineTo(X(Lo.wCol) - run, Y(l.ub));
    }
  };
  const line = (col: string, wd: number) => {
    ctx.lineCap = "butt";
    ctx.setLineDash([]);
    ctx.strokeStyle = col;
    ctx.lineWidth = wd;
    ctx.stroke();
  };
  // The dots stay put on the line as the map moves.
  const dotted = (col: string, wd: number, gap: number, off: number) => {
    ctx.lineCap = "round";
    ctx.setLineDash([0.01, gap]);
    ctx.lineDashOffset = ((off % gap) + gap) % gap;
    ctx.strokeStyle = col;
    ctx.lineWidth = wd;
    ctx.stroke();
    ctx.setLineDash([]);
    ctx.lineDashOffset = 0;
    ctx.lineCap = "butt";
  };
  const planTo = (g: Ahead) => (g.gapFrom !== null ? U(g.gapFrom + 0.5) : g.late ? U(g.tip) : 1e9);
  // The plan: solid as far as steps are planned, dotted on from there.
  const aheadOf = (l: LaneAt, f: number, lineCol: string, lineW: number, dotCol: string, dotW: number, gap: number, mr: number) => {
    if (l.ub < uB) return;
    const s0 = Math.max(f, uB);
    const e1 = Math.min(l.ub, uT);
    const whole = l.ub <= uT;
    const uP = planTo(ahead(l.id));
    const s1 = clamp(uP, s0, Math.max(s0, e1));
    if (e1 <= s0 && !whole) return;
    if (s1 > s0) {
      ctx.beginPath();
      trace(l, s0, s1, uP >= l.ub && whole ? mr : 0);
      line(lineCol, lineW);
    }
    if (uP < l.ub && (e1 > s1 || whole)) {
      ctx.beginPath();
      trace(l, s1, Math.max(s1, e1), whole ? mr : 0);
      dotted(dotCol, dotW, gap, s1 - uP);
    }
  };
  const hovered = (id: string, s: Step) => hov?.kind === "step" && hov.g === id && hov.s.key === s.key;

  ctx.lineJoin = "round";
  for (const l of Lo.lanes) {
    if (l.ub < uB || l.ua > uT) continue;
    const g = W.by.get(l.id)!;
    const isT = l === tgt;
    const on = isOn(l.id);
    const mr = l.reached ? G.DISC : G.RING;
    const f = Math.max(l.ua, uB);
    const pastTo = Math.min(l.ub, uYou, uT);
    const pcol = on ? pal.ink : pal.past;
    if (pastTo > f) {
      ctx.beginPath();
      trace(l, f, pastTo, l.reached ? mr : 0);
      line(pcol, 2);
    }
    // The day the goal was set.
    if (on && l.ua > uB) {
      ctx.fillStyle = pcol;
      ctx.fillRect(X(l.w) - 4, Math.round(Y(l.ua)) - 1, 8, 2);
    }
    if (g.kind === "goal" && !isT) {
      aheadOf(l, uYou, on ? pal.ink2 : pal.rail, on ? 1.5 : 1, on ? pal.ink3 : pal.railDots, 1.7, 4.6, mr);
      if (on && g.late) {
        const ud = U(g.tip);
        if (ud > uB && ud < uT && ud < l.ub - 2) {
          ctx.fillStyle = pal.ink;
          ctx.fillRect(X(Lo.wOf(l, ud)) - 4, Math.round(Y(ud)) - 1, 8, 2);
        }
      }
    }
    // What got done on it.
    if (far) {
      let lastD = -1e9;
      for (const q of W.weekly(l.id)) {
        const uu = Math.max(Math.min(U(q.a + 3.5), uYou - 5, l.ub - R - 3), l.ua + 3);
        const rr = G.DOT * (0.66 + 0.19 * Math.min(q.c, 4));
        if (uu < uB || uu > uT || uu > uYou - 3 || uu - lastD < rr * 2 + 1.5) continue;
        if (isT && uYou - uu < G.NEAR - 4) continue; // under the arrow that is you
        lastD = uu;
        disc(X(Lo.wOf(l, uu)), Y(uu), rr, on ? pal.ink : pal.dot);
      }
    } else
      for (const s of g.done) {
        const uu = Math.min(U(s.n + 0.5), l.ub - 1);
        if (uu < uB || uu > uT || (isT && uYou - uu < G.NEAR - 4)) continue;
        const ww = Lo.wOf(l, uu);
        const hv = hovered(l.id, s);
        seen.dots.push({ g: l.id, s, u: uu, w: ww });
        disc(X(ww), Y(uu), hv ? G.DOT + 1.8 : G.DOT, on || hv ? pal.ink : pal.dot);
      }
    // What is planned on the line pointed at, and what stands in the way there.
    if (g.kind === "goal" && !isT && on) {
      for (const s of g.ahead) {
        const uu = Math.min(U(s.n + 0.5), l.ub - 1);
        if (uu < uYou - 1 || uu < uB || uu > uT) continue;
        const ww = Lo.wOf(l, uu);
        seen.dots.push({ g: l.id, s, u: uu, w: ww });
        if (hovered(l.id, s)) disc(X(ww), Y(uu), G.DOT + 2.2, pal.ink);
        else ring(X(ww), Y(uu), near ? G.DOT + 0.9 : G.DOT + 0.2, pal.ink2, near ? 1.3 : 1.1);
      }
      for (const h of g.hurdles) {
        const uu = Math.min(U(h.n + 0.5), l.ub - 1);
        if (uu < uYou + 4 || uu < uB || uu > uT) continue;
        const ww = Lo.wOf(l, uu);
        const hv = hov?.kind === "obstacle" && hov.h.id === h.id;
        seen.obst.push({ g: l.id, h, u: uu, w: ww });
        diamond(X(ww), Y(uu), G.OB * 0.68, hv ? pal.ink : h.fix ? pal.ring : pal.ink3, 1.3, hv ? pal.ink : pal.bg);
      }
    }
  }

  // ── The way to the goal you are heading for, in ink from the arrow that is you: solid as far as its steps are
  //    planned, dotted on from there.
  if (tgt) {
    const tg = ahead(tgt.id);
    const lim = Math.min(tgt.ub, uT);
    aheadOf(tgt, uYou, pal.ink, G.LINE, pal.ink, G.LINE * 0.72, G.LINE * 2.1, G.RING);
    const BR = far ? G.BEAD - 0.8 : G.BEAD;
    const leadOn = isOn(tgt.id);
    const onRoute = (day: number) => {
      const uu = Math.min(U(day + 0.5), tgt.ub - 1);
      return uu > uYou + G.NEAR && uu < lim && uu > uB ? uu : null;
    };
    const obU = leadOn ? tg.hurdles.map((h) => onRoute(h.n)).filter((u): u is number => u !== null) : [];
    let lastB = -1e9;
    if (near || leadOn)
      for (const s of tg.ahead) {
        const uu = onRoute(s.n);
        if (uu === null) continue;
        // What stands in the way stands over it.
        if (obU.some((q) => Math.abs(q - uu) < BR + G.OB + (far ? 5 : 1))) continue;
        const ww = Lo.wOf(tgt, uu);
        seen.beads.push({ g: tgt.id, s, u: uu, w: ww });
        if (hovered(tgt.id, s)) {
          disc(X(ww), Y(uu), BR + 2.4, pal.ink);
          disc(X(ww), Y(uu), 1.7, pal.bg);
          continue;
        }
        // Close behind the last one: that ring says both.
        if (uu - lastB < BR * 2 + (far ? 8 : 4.5)) continue;
        lastB = uu;
        ring(X(ww), Y(uu), BR, pal.ink, far ? 1.8 : 2);
      }
    // The day it is due, where no step stands on it.
    if (leadOn && tg.late) {
      const ud = U(tg.tip);
      if (!seen.beads.some((b) => Math.abs(b.u - ud) < G.BEAD + 5) && ud > uB && ud < uT && ud < tgt.ub - 2) {
        ctx.fillStyle = pal.ink;
        ctx.fillRect(X(Lo.wOf(tgt, ud)) - 6, Math.round(Y(ud)) - 1, 12, 2);
      }
    }
    // What Claude suggests for the stretch with no plan: a fine ring from afar, a broken one close up.
    for (const s of tg.ideas) {
      const uu = onRoute(s.n);
      if (uu === null) continue;
      const ww = Lo.wOf(tgt, uu);
      seen.beads.push({ g: tgt.id, s, u: uu, w: ww });
      if (far) ring(X(ww), Y(uu), BR - 0.4, pal.ink3, 1.2);
      else ring(X(ww), Y(uu), BR + 0.6, pal.ink, 1.4, [1.8, 2]);
    }
    if (leadOn)
      for (const h of tg.hurdles) {
        const uu = onRoute(h.n);
        if (uu === null) continue;
        const ww = Lo.wOf(tgt, uu);
        const hv = hov?.kind === "obstacle" && hov.h.id === h.id;
        seen.obst.push({ g: tgt.id, h, u: uu, w: ww });
        diamond(X(ww), Y(uu), G.OB, h.fix && !hv ? pal.faint : pal.ink, 1.8, hv ? pal.ink : pal.bg);
      }
  }

  // ── The goals, in one column at the right, each where its line ends: a ring for a goal ahead (a ring round a dot for
  //    the one you are heading for, a broken ring for one with no date), a check for a goal reached.
  const marks: LaneAt[] = [];
  for (const l of Lo.lanes) {
    if (l.ub < -12 || l.ub > VH + 10) continue;
    const g = W.by.get(l.id)!;
    const cx = X(Lo.wCol);
    const cy = Y(l.ub);
    const on = isOn(l.id);
    const r = l.reached ? G.DISC : G.RING;
    seen.rings.push({ g: l.id, u: l.ub, w: Lo.wCol, reached: l.reached });
    marks.push(l);
    later.push({ x: cx - r - 5, y: cy - r - 5, w: r * 2 + 10, h: r * 2 + 10 }, { x: X(l.w), y: cy - 4, w: Lo.wCol - l.w, h: 8 });
    if (g.kind === "reached") {
      if (sel === l.id) ring(cx, cy, r + 4, pal.ink, 1);
      disc(cx, cy, r, on ? pal.ink : pal.ink3);
      const k = r / 7;
      ctx.beginPath();
      ctx.moveTo(cx - 3.1 * k, cy + 0.2 * k);
      ctx.lineTo(cx - 0.9 * k, cy + 2.4 * k);
      ctx.lineTo(cx + 3.3 * k, cy - 2.2 * k);
      ctx.strokeStyle = pal.bg;
      ctx.lineWidth = 1.7;
      ctx.lineCap = "round";
      ctx.stroke();
      ctx.lineCap = "butt";
    } else if (l === tgt) {
      ring(cx, cy, r, pal.ink, 2.2);
      disc(cx, cy, r * 0.38, pal.ink);
    } else ring(cx, cy, r - 0.5, on ? pal.ink : pal.ink2, 1.6, g.due === null ? [2.4, 2.6] : []);
  }

  // Their names at the right of each, and nothing more: the one you are heading for in bold. When each is likely to be
  // reached, and what is in the way, come on hover. Names of goals close together stack, as near their goals as they can.
  type Sign = { l: LaneAt; isT: boolean; name: string; font: string; tw: number; h: number; want: number; y: number };
  const tx = X(Lo.wCol) + G.RING + G.GAP;
  const room = FW - 6 - tx;
  let signs: Sign[] = [];
  if (room >= 40)
    for (const l of marks) {
      const isT = l === tgt;
      const font = `${isT || isOn(l.id) ? 600 : l.reached ? 400 : 500} ${G.NAME}px ${fam}`;
      ctx.font = font;
      const name = fit(W.by.get(l.id)!.goal.title, room);
      const h = G.NAME + 5;
      let want = Y(l.ub) - h / 2;
      if (todayOn) want = l.ub < uYou ? Math.max(want, yNow + 5) : Math.min(want, yNow - 5 - h); // clear of today's line
      // Half out of the view, it would push the others off their goals.
      if (!isT && (want < 4 || want + h > VH - 4)) continue;
      signs.push({ l, isT, name, font, tw: ctx.measureText(name).width, h, want, y: want });
    }
  type Stack = { list: Sign[]; h: number; top: number };
  // As near its goals as the stack can stand, inside the view.
  const place = (st: Stack) => {
    let acc = 0;
    let sum = 0;
    for (const sg of st.list) {
      sum += sg.want - acc;
      acc += sg.h + G.SG;
    }
    st.top = clamp(sum / st.list.length, 6, VH - 6 - st.h);
  };
  const stack = (list: Sign[]) => {
    const stacks: Stack[] = [];
    for (const sg of [...list].sort((p, q) => p.want - q.want)) {
      stacks.push({ list: [sg], h: sg.h, top: 0 });
      // A stack that runs into the one above joins it.
      while (stacks.length > 1) {
        const a = stacks[stacks.length - 2];
        const b = stacks[stacks.length - 1];
        place(a);
        place(b);
        if (a.top + a.h + G.SG <= b.top) break;
        a.list = a.list.concat(b.list);
        a.h += G.SG + b.h;
        stacks.pop();
      }
    }
    for (const st of stacks) {
      place(st);
      let y = st.top;
      for (const sg of st.list) {
        sg.y = y;
        y += sg.h + G.SG;
      }
    }
  };
  // A name pushed far from its goal would stand by another: it waits for the pointer.
  for (;;) {
    stack(signs);
    let worst: { sg: Sign; d: number } | null = null;
    for (const sg of signs) {
      const d = Math.abs(sg.y - sg.want);
      if (!sg.isT && d > sg.h * 0.55 && (!worst || d > worst.d)) worst = { sg, d };
    }
    const lead1 = signs.find((sg) => sg.isT);
    // The one you are heading for stands by its goal: the nearest other gives way.
    if (!worst && lead1 && Math.abs(lead1.y - lead1.want) > lead1.h * 0.3)
      for (const sg of signs) {
        const d = Math.abs(sg.want - lead1.want);
        if (!sg.isT && (!worst || d < worst.d)) worst = { sg, d };
      }
    if (!worst) break;
    const gone = worst.sg;
    signs = signs.filter((sg) => sg !== gone);
  }
  for (const sg of [...signs].sort((p, q) => Number(q.isT) - Number(p.isT))) {
    const b = { x: tx - 4, y: sg.y - 2, w: sg.tw + 8, h: sg.h + 4 };
    if (!free(b)) continue; // no room: the goal says it on hover
    boxes.push(b);
    seen.boxes.push({ ...b, g: sg.l.id, kind: sg.l.reached ? "reached" : "goal" });
    ctx.font = sg.font;
    ctx.fillStyle = sg.isT || isOn(sg.l.id) ? pal.ink : sg.l.reached ? pal.ink3 : pal.ink2;
    ctx.fillText(sg.name, tx, sg.y + 2 + G.NAME - 1);
  }
  boxes.push(...later);

  // The goal you are heading for is further up than the view: the head of the map says which, and how far.
  if (tgt && tgt.ub > VH + 10 && uYou < VH - 60) {
    const g = ahead(tgt.id);
    const ex = X(Lo.span) + 18;
    const ey = 26;
    const left = Math.round(g.end - 1 - W.NOW);
    const sub = g.due === null ? tr("no date") : trn(left, "in {n} day", "in {n} days");
    ctx.font = `400 12px ${fam}`;
    const sw = ctx.measureText(sub).width;
    ctx.font = `600 12.5px ${fam}`;
    const nm = fit(g.goal.title, Math.max(40, FW - 12 - ex - 22 - sw));
    const nw = ctx.measureText(nm).width;
    const be = { x: ex - 4, y: ey - 13, w: nw + sw + 34, h: 18 };
    if (free(be)) {
      boxes.push(be);
      seen.boxes.push({ ...be, g: tgt.id, kind: "goal" });
      ctx.beginPath();
      ctx.moveTo(ex + 1, ey - 3.5);
      ctx.lineTo(ex + 5, ey - 7.5);
      ctx.lineTo(ex + 9, ey - 3.5);
      ctx.strokeStyle = pal.ink;
      ctx.lineWidth = 1.5;
      ctx.lineCap = "round";
      ctx.stroke();
      ctx.lineCap = "butt";
      ctx.fillStyle = pal.ink;
      ctx.fillText(nm, ex + 16, ey);
      ctx.font = `400 12px ${fam}`;
      ctx.fillStyle = pal.ink3;
      ctx.fillText(sub, ex + 22 + nw, ey);
    }
  }

  // ── Close up, the steps on your way say their names at the right of the lines, level with their day; another line's
  //    steps say theirs while it is pointed at or open, each with its goal. Behind today they are what got done.
  if (near) {
    type Say = { b: Placed; mine: boolean; on: boolean };
    const says: Say[] = [
      ...seen.beads.map((b) => ({ b, mine: true, on: isOn(b.g) })),
      ...seen.dots.filter((b) => b.g === lead || isOn(b.g)).map((b) => ({ b, mine: b.g === lead, on: isOn(b.g) })),
    ];
    says.sort((p, q) => Number(q.on) - Number(p.on) || Number(q.mine) - Number(p.mine) || Math.abs(p.b.u - uYou) - Math.abs(q.b.u - uYou));
    const rows: number[] = [];
    const step = 17;
    const xn = X(Lo.span) + 20;
    const space = FW - 12 - xn;
    ctx.font = `400 12px ${fam}`;
    for (const { b, mine } of says) {
      if (Math.abs(b.u - uYou) < 11) continue;
      const yb = Math.round(Y(b.u) + 4);
      let y: number | null = null;
      for (const d of z >= 60 ? [0, -step, step, -2 * step, 2 * step, -3 * step] : [0]) {
        const yy = yb + d;
        // On the same side of today's line as its step, and clear of the rows already there.
        if (yy > 16 && yy < VH - 6 && (yy - 4 - yNow) * (yb - 4 - yNow) > 0 && rows.every((r) => Math.abs(r - yy) >= step)) {
          y = yy;
          break;
        }
      }
      if (y === null) continue;
      const gname = mine ? "" : W.by.get(b.g)!.goal.title;
      const gw = gname ? Math.min(ctx.measureText(gname).width, space / 3) + 10 : 0;
      if (space - gw < 60) continue;
      const t = fit(b.s.title, space - gw);
      const tw = ctx.measureText(t).width;
      const bx = { x: xn - 2, y: y - 12, w: tw + gw + 4, h: 16 };
      if (!free(bx)) continue;
      boxes.push(bx);
      rows.push(y);
      say(t, xn, y, !b.s.done && b.s.task ? pal.ink : pal.ink2);
      if (gname) say(fit(gname, gw - 10), xn + tw + 10, y, pal.faint);
    }
  }

  ctx.restore();
  seen.you = { x: X(tgt ? Lo.wOf(tgt, uYou) : 0), y: Y(uYou) };
  return seen;
}

/** What is under a point of the map, the nearest first: a step, an obstacle, a goal, a name, a line, a week behind you. */
export function hit(seen: Seen | null, G: Geo, x: number, y: number): Mark | null {
  if (!seen) return null;
  const Lo = seen.lo;
  const u = G.VH - y;
  const w = x - G.cross;
  const dist = (uu: number, ww: number) => Math.hypot(G.cross + ww - x, G.VH - uu - y);
  const nearest = <T extends { u: number; w: number }>(list: T[], within: number) => {
    let best: T | null = null;
    let bd = within;
    for (const p of list) {
      const d = dist(p.u, p.w);
      if (d < bd) {
        bd = d;
        best = p;
      }
    }
    return best;
  };
  const bead = nearest(seen.beads, 8);
  if (bead) return { kind: "step", g: bead.g, s: bead.s, u: bead.u, w: bead.w };
  const ob = nearest(seen.obst, 9);
  if (ob) return { kind: "obstacle", g: ob.g, h: ob.h, u: ob.u, w: ob.w };
  const rg = nearest(seen.rings, G.RING + 7);
  if (rg) return { kind: rg.reached ? "reached" : "goal", g: rg.g, at: "ring", u: rg.u, w: rg.w };
  const box = seen.boxes.find((b) => x >= b.x && x <= b.x + b.w && y >= b.y && y <= b.y + b.h);
  if (box) return { kind: box.kind, g: box.g, at: "name", u: G.VH - (box.y + box.h / 2), w: box.x + box.w - G.cross };
  const dot = nearest(seen.dots, 6);
  if (dot) return { kind: "step", g: dot.g, s: dot.s, u: dot.u, w: dot.w };
  // On a line ahead of today, or along its turn to its goal.
  let lane: Mark | null = null;
  let bd = Math.max(G.LW / 2, 5);
  for (const l of Lo.lanes) {
    if (Math.abs(u - l.ub) < 6 && w > l.w + G.R && w < Lo.wCol) return { kind: l.reached ? "reached" : "goal", g: l.id, at: "lane", u: l.ub, w };
    if (l.reached || u <= Lo.uYou + 4 || u > l.ub) continue;
    const d = Math.abs(w - Lo.wOf(l, u));
    if (d < bd) {
      bd = d;
      lane = { kind: "goal", g: l.id, at: "lane", u, w: Lo.wOf(l, u) };
    }
  }
  if (lane) return lane;
  // Behind today: the week.
  if (u < Lo.uYou - 2 && u > Lo.uStart && x >= seen.x0 - 8 && w <= Lo.span + 14) return { kind: "week", a: weekOf(Lo.T(u)), u };
  return null;
}
