import type { Lane, Price } from "./model";
import { economy as defaultQuote, priority as rushQuote } from "./rates";

const routes: Readonly<Record<Lane, Price>> = {
  regular: defaultQuote,
  rush: rushQuote,
};

export function selected(lane: Lane, units: number): number {
  return routes[lane](units);
}

export function withPrice(price: Price, units: number): number {
  return price(units);
}

export function preferred(units: number): number {
  return defaultQuote(units);
}
