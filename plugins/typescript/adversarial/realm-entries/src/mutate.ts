import './cycle.js';
import {identity} from './shared.js';
export type Marker = string;

const proto = String.prototype;
const oldLower = proto.toLowerCase;
const oldOwn = Object.hasOwn;
proto.toLowerCase = () => 'patched';
Object.hasOwn = () => identity(0) !== 0;

export function restore() {
  proto.toLowerCase = oldLower;
  Object.hasOwn = oldOwn;
}
