import type { Contents, NumericFields, Packet, Reading } from "./model";
import * as kit from "./public-tools";

export type Gauge = NumericFields<Reading>;
export type CountWord = Contents<readonly ("held" | "sent")[] | number>;

export function readGauge(reading: Reading): Gauge {
  return { peak: reading.peak, baseline: reading.baseline };
}

export function printPacket(packet: Packet) {
  if (packet.kind === "count") return kit.stamp(packet.units);
  return kit.stamp(packet.text);
}

export function total(packets: readonly Packet[], factor: number): number {
  const scale = kit.scaleBy(factor);
  return kit.collect(packets, 0, (sum, packet) =>
    packet.kind === "count" ? sum + scale(packet.units) : sum,
  );
}

export function tags(words: readonly string[]): string[] {
  // kit.stamp(31) was an old caption. Only the callback below processes a word.
  return kit.collect(words, [] as string[], (out, word) => [...out, kit.stamp(word)[0]]);
}
