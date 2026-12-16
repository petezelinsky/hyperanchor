"use client";

import type { ComponentType } from "react";
import "./landing.css";
import { RoadScene } from "./RoadScene";
import { SpeakScene } from "./SpeakScene";
import { TasksScene } from "./TasksScene";
import { WeekScene } from "./WeekScene";

type SceneProps = { t: number; paused: boolean };
const SCENES = { speak: SpeakScene, sizes: TasksScene, road: RoadScene, week: WeekScene } satisfies Record<string, ComponentType<SceneProps>>;
export type SceneName = keyof typeof SCENES;

/**
 * A slide's scene at its moment `t`. The showcase loads this module, the scenes and their styles (landing.css) in a
 * chunk of their own.
 */
export function Scene({ name, t, paused }: SceneProps & { name: SceneName }) {
  const Shown: ComponentType<SceneProps> = SCENES[name];
  return <Shown t={t} paused={paused} />;
}
