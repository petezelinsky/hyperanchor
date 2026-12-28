import type { CSSProperties, ReactNode } from "react";
import { SkyMark } from "../sky/SkyMark";

/*
 * The iPhone app's own parts, version 1.1, drawn as it draws them: every size here is in its points, on a screen of
 * 440 × 956 (ios.css). The main page's phone is made of them, and so is what stands on the page larger than life. They
 * are pictures: nothing in them can be pressed, and a screen reader is told what they show by whoever puts them there.
 */

// ── Signs ──

/** A sign of one line on the app's grid of 24 points. */
const Line = ({ size = 24, w = 1.6, children, className }: { size?: number; w?: number; children: ReactNode; className?: string }) => (
  <svg className={className} width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={(w * 24) / size} strokeLinecap="round" strokeLinejoin="round">
    {children}
  </svg>
);
export const Chevron = ({ to = "down", size = 14, w = 2 }: { to?: "down" | "left" | "right"; size?: number; w?: number }) => (
  <Line size={size} w={w}>
    <path d={{ down: "M4 8.500 12 16.500 20 8.500", left: "M15.500 4 7.500 12 15.500 20", right: "M8.500 4 16.500 12 8.500 20" }[to]} />
  </Line>
);
export const Plus = ({ size = 20, w = 1.8 }) => (
  <Line size={size} w={w}>
    <path d="M12 4v16M4 12h16" />
  </Line>
);
export const Check = ({ size = 16, w = 2 }) => (
  <Line size={size} w={w}>
    <path d="M5 13.200 9.800 18.200 19.200 6" />
  </Line>
);
export const Spark = ({ size = 15, w = 1.500 }) => (
  <Line size={size} w={w}>
    <path d="M12 2.500c.8 5.600 3.900 8.700 9.500 9.500-5.600.8-8.700 3.900-9.500 9.500-.8-5.600-3.900-8.700-9.500-9.500C8.100 11.200 11.200 8.100 12 2.500Z" />
  </Line>
);
export const Watch = ({ size = 15, w = 1.500 }) => (
  <Line size={size} w={w}>
    <circle cx="12" cy="13.800" r="8" />
    <path d="M9.600 2.500h4.800M12 2.500v3.200M12 13.800l3-3.400" />
  </Line>
);
const Dashed = ({ size = 16 }) => (
  <svg width={size} height={size} viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.600">
    <circle cx="8" cy="8" r="6.700" strokeDasharray="2.900 2.360" />
  </svg>
);

/** The status bar's three signs, as iOS 27 draws them: bars, waves, a full battery. */
export function Status({ time = "9:41" }: { time?: string }) {
  return (
    <div className="i-status">
      <b>{time}</b>
      <i />
      <svg width="87.600" height="14.650" viewBox="0 0 87.600 14.650" fill="currentColor">
        <rect x="0" y="7.250" width="3.900" height="7.400" rx="1.750" />
        <rect x="6" y="5.150" width="3.900" height="9.500" rx="1.750" />
        <rect x="12" y="2.550" width="3.900" height="12.100" rx="1.750" />
        <rect x="18" y="0" width="3.900" height="14.650" rx="1.750" />
        <g transform="translate(28.800 0)" fill="none" stroke="currentColor" strokeWidth="3.050" strokeLinecap="round">
          <path d="M1.560 4.850A12.250 12.250 0 0 1 18.240 4.850" />
          <path d="M5.080 8.450A7.550 7.550 0 0 1 14.720 8.450" />
          <path d="M8.150 11.750Q9.900 10.750 11.650 11.750L9.900 13.500Z" fill="currentColor" strokeWidth="2.200" strokeLinejoin="round" />
        </g>
        <rect x="56.100" y="0" width="28.400" height="14.650" rx="4.600" />
        <path d="M85.450 4.750C86.850 5.200 87.600 6.200 87.600 7.330S86.850 9.450 85.450 9.900Z" />
      </svg>
    </div>
  );
}

// ── The phone ──

/** An iPhone, rendered from a model (metal, glass, keys); its display is a hole the live screen is seen through. */
export function Iphone({ children, className = "" }: { children: ReactNode; className?: string }) {
  return (
    <div className={`i-phone ${className}`}>
      <div className="i-screen">{children}</div>
      {/* eslint-disable-next-line @next/next/no-img-element -- its two sizes are ours */}
      <img src="/iphone/frame.webp" srcSet="/iphone/frame-1x.webp 595w, /iphone/frame.webp 1190w" sizes="(width < 64rem) 420px, 460px" alt="" width={1190} height={2442} decoding="async" />
    </div>
  );
}

// ── The agent ──

const FACE = "M3 12.690C3 6.660 7.200 3 12.090 3C16.870 3 21 7.100 21 11.940C21 16.860 17.230 21 11.420 21L7.020 21C3.990 21 3 20.010 3 16.980Z";

/**
 * The app's agent (ios/Hyperanchor/Design/AgentFace.swift): a round face in a bubble. Where it looks (--x, --y: −1…1 of
 * the way) and how open its eyes are (--open) are its own CSS variables, so that they can move. `glad` of what it did,
 * they are two small arcs.
 */
export function Face({ size = 24, line = false, glad = false, style, className = "" }: { size?: number; line?: boolean; glad?: boolean; style?: CSSProperties; className?: string }) {
  const eyes = (
    <g className="i-eyes">
      <circle cx="8.950" cy="11.700" r="1.500" />
      <circle cx="15.050" cy="11.700" r="1.500" />
      <path d="M7.350 12.600Q8.950 9.200 10.550 12.600M13.450 12.600Q15.050 9.200 16.650 12.600" />
    </g>
  );
  return (
    <svg className={`i-face ${line ? "i-face-line" : ""} ${className}`} data-glad={glad || undefined} style={style} width={size} height={size} viewBox="0 0 24 24" fill="currentColor">
      {line ? <path d={FACE} fill="none" stroke="currentColor" strokeWidth="1.600" transform="translate(1.067 1.067) scale(.9111)" /> : <path d={FACE} />}
      {eyes}
    </svg>
  );
}

// ── The bars ──

const TABS = ["tasks", "goals", "agent", "profile"] as const;
export type Tab = (typeof TABS)[number];

/** The four pages at the foot; the one on screen stands on a plate, its sign full of ink. */
export function Tabs({ on, tap }: { on: Tab; tap?: Tab }) {
  const sign = {
    tasks: (
      <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.600" strokeLinecap="round">
        <rect x="3.800" y="3.800" width="16.400" height="16.400" rx="4.700" fill={on === "tasks" ? "currentColor" : "none"} />
        <g stroke={on === "tasks" ? "var(--i-plate)" : "currentColor"} strokeWidth="1.750">
          <path d="M7.700 9.300h.01M7.700 14.700h.01M11 9.300h5.300M11 14.700h5.300" />
        </g>
      </svg>
    ),
    goals: (
      <svg width="24" height="24" viewBox="0 0 24 24" fill={on === "goals" ? "currentColor" : "none"} stroke="currentColor" strokeWidth="1.600" strokeLinejoin="round">
        <path d="M11.600 5.700c.2-1.300 1-2 2.300-1.800l5 .7c1.400.2 2.100 1 1.900 2.400l-1.400 9.500c-.2 1.400-1.100 2-2.400 1.800l-2.700-.4" />
        <rect x="-4.850" y="-6.400" width="9.700" height="12.800" rx="2.100" transform="translate(8.700 12.600) rotate(-7.500)" fill={on === "goals" ? "currentColor" : "var(--i-page)"} />
      </svg>
    ),
    agent: <Face line={on !== "agent"} />,
    profile: (
      <svg width="24" height="24" viewBox="0 0 24 24" fill={on === "profile" ? "currentColor" : "none"} stroke="currentColor" strokeWidth="1.600" strokeLinejoin="round">
        <circle cx="12" cy="7.300" r="3.900" />
        <path d="M4.700 18.400c0-2.900 3.200-4.900 7.300-4.900s7.300 2 7.300 4.900c0 1.200-.6 1.700-1.700 1.700H6.400c-1.100 0-1.700-.5-1.700-1.700Z" />
      </svg>
    ),
  };
  return (
    <div className="i-tabs">
      {TABS.map((tab) => (
        <span key={tab} data-on={tab === on || undefined}>
          {sign[tab]}
          <Finger on={tap === tab} />
        </span>
      ))}
    </div>
  );
}

/** The field at the foot, and Speak beside it. */
export const Field = ({ words }: { words: string }) => (
  <div className="i-field">
    <span>{words}</span>
    <span>
      <SkyMark size={26} />
    </span>
  </div>
);

/** A finger, for the moment it touches something. */
export const Finger = ({ on }: { on: boolean }) => (on ? <i className="i-finger" /> : null);

// ── Tasks ──

/** A task's circle: its parts drawn round it, filled and ticked once done. */
export const Circle = ({ done = false, part = 0, dashed = false, size = 18 }: { done?: boolean; part?: number; dashed?: boolean; size?: number }) => (
  <svg className="i-circle" data-done={done} width={size} height={size} viewBox="0 0 18 18" fill="none" strokeWidth={(1.550 * 18) / size} strokeLinecap="round" strokeLinejoin="round">
    <circle className="r" cx="9" cy="9" r="8.200" strokeDasharray={dashed ? "2.900 2.820" : undefined} strokeLinecap={dashed ? "butt" : undefined} />
    {part > 0 && <circle className="a" cx="9" cy="9" r="8.200" pathLength="100" strokeDasharray={`${part * 100} 100`} transform="rotate(-90 9 9)" />}
    <circle className="f" cx="9" cy="9" r="9" />
    <path className="k" d="M5.300 9.300 7.900 11.800 12.700 6.500" />
  </svg>
);

export const Size = ({ children }: { children: ReactNode }) => <span className="i-size">{children}</span>;

export type RowProps = { title: string; under?: string; size: string; day?: string; done?: boolean; touched?: boolean; chip?: ReactNode; picked?: boolean; isNew?: boolean; id?: string; children?: ReactNode };

/** A task in its card. */
export function Row({ title, under, size, day, done, touched = false, chip, picked, isNew, id, children }: RowProps) {
  return (
    <div className="i-row" data-row={id} data-done={done || undefined} data-picked={picked || undefined} data-new={isNew ? "" : undefined} data-tall={under ? "" : undefined}>
      <div className="i-line">
        <span className="i-box">
          <Circle done={done} />
          <Finger on={touched} />
        </span>
        <span className="i-name">
          <span data-title="">{title}</span>
          {under && <small>{under}</small>}
        </span>
        {chip}
        <i className="i-gap" />
        {day && (
          <span data-day="" className="i-day">
            {day}
          </span>
        )}
        <Size>{size}</Size>
      </div>
      {children}
    </div>
  );
}

/** The groups under the day's tasks. */
export const Chips = ({ words, count }: { words: [string, string, string]; count: [number, number, number] }) => (
  <div className="i-chips">
    {words.map((word, i) => (
      <span key={i}>
        {[<Dashed key="d" />, <Circle key="c" size={16} />, <Check key="k" size={15} w={1.700} />][i]}
        {word} <em>{count[i]}</em>
      </span>
    ))}
  </div>
);
