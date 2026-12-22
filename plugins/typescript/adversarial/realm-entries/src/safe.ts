// A type-only dependency and a co-used inert leaf do not load the writer.
import type {Marker} from './mutate.js';
import {identity} from './shared.js';

const captured = 'A'.toLowerCase();
export function folded() { return captured; }
export function lower(s: Marker) { return s.toLowerCase(); }
export function own() { return Object.hasOwn({x: identity(1)}, 'x'); }
