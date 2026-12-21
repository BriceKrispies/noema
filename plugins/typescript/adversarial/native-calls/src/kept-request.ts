import { count } from "./state.js";
import { type Token } from "./side.js";
import "./side.js";

// Same module text, distinct requests. The bare import must survive.
export function keptRequest(): number {
  const token: Token = "";
  return token === "" ? count : -1;
}
