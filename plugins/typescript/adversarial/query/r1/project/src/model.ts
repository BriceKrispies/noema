export type Category = "workbench" | "kiln";

export interface WalkIn {
  kind: "walk-in";
  category: Category;
}

export interface Reservation {
  kind: "reserved";
  category: Category;
  override?: number;
  limit: number;
}

export type Item = WalkIn | Reservation;
