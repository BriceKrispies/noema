// Answer types for the endpoints that are not in the generated api-types.ts. Hand-written;
// they follow CONTRACT.md ("Rust server" table and "Product behaviour").

export interface Availability {
  toolId: number;
  day: string;
  freeSlots: string[];
}

export interface Balance {
  memberId: number;
  balanceCents: number;
}
