"use client";

import type { ComponentType } from "react";
import "./landing.css";
import { RoadScene } from "./RoadScene";
import { SpeakScene } from "./SpeakScene";
import { TasksScene } from "./TasksScene";
import { WeekScene } from "./WeekScene";

/** `t`: its moment. `paused`: everything on the page stands still (the showcase's button). `leaving`: another scene takes its place. */
type SceneProps = { t: number; paused: boolean; leaving: boolean };
const SCENES = { speak: SpeakScene, sizes: TasksScene, road: RoadScene, week: WeekScene } satisfies Record<string, ComponentType<SceneProps>>;
export type SceneName = keyof typeof SCENES;

/**
 * A slide's scene at its moment `t`. The showcase loads this module, the scenes and their styles (landing.css) in a
 * chunk of their own.
 */
export function Scene({ name, ...at }: SceneProps & { name: SceneName }) {
  const Shown: ComponentType<SceneProps> = SCENES[name];
  return <Shown {...at} />;
}
