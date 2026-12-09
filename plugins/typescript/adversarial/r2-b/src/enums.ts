// Enums declared in one file and used in others. Numeric members auto-increment from an explicit initializer.

export enum Level {
  Low,
  Mid = 5,
  High,
}

export enum Tag {
  Ok = "ok",
  Bad = "bad",
}
