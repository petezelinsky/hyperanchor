import { Row } from "./ios";
import type { Words } from "./words";

/** What was said, as the tasks it has become, each with its day. */
export const Found = ({ w }: { w: Words }) => (
  <div className="hp-found i-part">
    {w.found.map(([title, day, size]) => (
      <Row key={title} title={title} day={day} size={size} isNew />
    ))}
  </div>
);

/** Speak as it ends: what stands there before the sky has come, with less motion, and without scripts. */
export const Told = ({ w }: { w: Words }) => (
  <div className="hp-hear" data-phase="list">
    <Found w={w} />
  </div>
);
