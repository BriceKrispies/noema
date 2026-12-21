import {dispatch, change} from "./stateReexport.js";
namespace Unknown {
  export const result = change(9);
}
export function guardedCall() { return dispatch(1); }
export function guardedType() { return typeof dispatch; }
export function mixedUse() { return typeof dispatch === "function" && dispatch.name; }
