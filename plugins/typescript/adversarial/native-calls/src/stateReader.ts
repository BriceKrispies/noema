import {dispatch, change} from "./stateReexport.js";
export function liveCall() {
  change(4);
  return dispatch(change(7));
}
