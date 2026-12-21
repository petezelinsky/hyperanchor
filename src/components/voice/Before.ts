import { Component } from "react";

/**
 * Calls `look` right before the page changes for a new `when`, while everything still stands (and moves) as it was: what
 * is measured then is where something comes from when it glides to its new place. It draws nothing itself.
 */
export class Before extends Component<{ when: unknown; look: () => void }> {
  getSnapshotBeforeUpdate(was: Readonly<{ when: unknown }>) {
    if (was.when !== this.props.when) this.props.look();
    return null;
  }
  // (React wants this one beside it)
  componentDidUpdate() {}
  render() {
    return null;
  }
}
