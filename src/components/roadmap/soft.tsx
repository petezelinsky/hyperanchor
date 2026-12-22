"use client";

/*
 * What comes and goes on the Roadmap does it softly: the new one is there before the old one leaves, so nothing blinks
 * and nothing under them shows through. How it looks is in roadmap.css ([data-on], .rd-soft-in).
 */
import { useEffect, useLayoutEffect, useRef, useState } from "react";

/** How long what has left stays to fade away. */
const STAY = 360;

/** The keys in `on`, and after them the ones that have just left it (`on` false): in the order they came, so none of them
 *  is ever taken out and put back. `late`: it came after the page was first drawn, so it fades in. */
export function useLinger(on: string[]): { key: string; on: boolean; late: boolean }[] {
  type Kept = { print: string; first: ReadonlySet<string>; list: string[] };
  const print = on.join("\n");
  const [kept, setKept] = useState<Kept>(() => ({ print, first: new Set(on), list: on }));
  let now = kept;
  if (kept.print !== print) {
    now = { print, first: new Set([...kept.first].filter((k) => kept.list.includes(k))), list: [...kept.list, ...on.filter((k) => !kept.list.includes(k))] };
    setKept(now);
  }
  const extra = now.list.length > on.length;
  useEffect(() => {
    if (!extra) return;
    const timer = setTimeout(() => setKept((k) => (k.print === print ? { ...k, list: k.list.filter((x) => print.split("\n").includes(x)) } : k)), STAY);
    return () => clearTimeout(timer);
  }, [print, extra]);
  return now.list.map((key) => ({ key, on: on.includes(key), late: !now.first.has(key) }));
}

/** One thing at a time in a place of its own: another `id` fades in while the last one fades away where it was. */
export function Soft({ id, children }: { id: string | null; children: React.ReactNode }) {
  type Shown = { id: string; node: React.ReactNode };
  const last = useRef<Shown | null>(null);
  const [state, setState] = useState<{ id: string | null; old: Shown | null }>({ id, old: null });
  let now = state;
  if (state.id !== id) {
    now = { id, old: last.current };
    setState(now);
  }
  useLayoutEffect(() => {
    last.current = id === null ? null : { id, node: children };
  });
  const { old } = now;
  useEffect(() => {
    if (!old) return;
    const timer = setTimeout(() => setState((s) => (s.old === old ? { ...s, old: null } : s)), 200);
    return () => clearTimeout(timer);
  }, [old]);
  return (
    <>
      {old && old.id !== id && (
        <div key={old.id} className="rd-soft-in" data-on="false" aria-hidden="true">
          {old.node}
        </div>
      )}
      {id !== null && (
        <div key={id} className="rd-soft-in" data-on="true">
          {children}
        </div>
      )}
    </>
  );
}
