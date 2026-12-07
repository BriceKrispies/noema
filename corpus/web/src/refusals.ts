// Refusal codes from CONTRACT.md ("Booking rules" and the fee rule) and the messages shown for them.

export const REFUSALS: Readonly<Record<number, string>> = {
  [-1]: "The fee rule refuses the length: it must be 1 to 1440 minutes.",
  [-2]: "The fee rule does not know this tool class.",
  [-3]: "The fee rule does not know this membership tier.",
  [-4]: "The fee rule does not know one of the option flags.",
  [-10]: "That slot is already booked for this tool.",
  [-11]: "This tool is retired and cannot be booked.",
  [-12]: "You already hold as many active reservations as your tier allows.",
  [-13]: "This reservation is already cancelled.",
  [-14]: "The tool or the member does not exist.",
  [-15]: "The request is malformed: check the times (the end must be after the start) and the values.",
};

export function refusalMessage(code: number | undefined, fallback: string): string {
  if (code === undefined) {
    return fallback;
  }
  return REFUSALS[code] ?? `${fallback} (code ${code})`;
}
