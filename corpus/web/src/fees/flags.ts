// Fee flag bits (CONTRACT.md) and the tool class names shown in the UI.

export const enum FeeFlag {
  Weekend = 1,
  Waived = 2,
}

export enum ToolClassId {
  Hand = 0,
  Laser = 1,
  Mill = 2,
  Plasma = 3,
}

export function toolClassName(id: number): string {
  return ToolClassId[id] ?? `class ${id}`;
}
