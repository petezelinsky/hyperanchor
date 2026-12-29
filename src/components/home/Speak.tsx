"use client";

import dynamic from "next/dynamic";
import { useEffect, useRef, useState } from "react";
import { Told } from "./Found";
import type { Words } from "./words";

/** The sky and the voice are asked for once the page is near them. */
const Scene = dynamic(() => import("./SpeakScene"), { ssr: false });

export function Speak({ w }: { w: Words }) {
  const box = useRef<HTMLDivElement>(null);
  const [near, setNear] = useState(false);
  useEffect(() => {
    const io = new IntersectionObserver(([e]) => e.isIntersecting && setNear(true), { rootMargin: "900px" });
    io.observe(box.current!);
    return () => io.disconnect();
  }, []);
  return (
    <div ref={box} className="hp-stage" role="img" aria-label={w.said}>
      {near ? <Scene w={w} /> : <Told w={w} />}
    </div>
  );
}
