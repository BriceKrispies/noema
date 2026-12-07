// @ts-nocheck
// Plain JavaScript custom element. Checking is opted out on purpose: it is old-style code.
import { registerElement } from "./registry.js";

class Sparkline extends HTMLElement {
  connectedCallback() {
    var values = (this.dataset.values || "").split(",").map(Number);
    var max = Math.max.apply(null, values) || 1;
    var points = values.map(function (v, i) {
      return i * 4 + "," + (10 - (v / max) * 10);
    });
    this.innerHTML =
      '<svg viewBox="0 0 ' + values.length * 4 + ' 10" width="80" height="16" role="img">' +
      "<style>polyline{fill:none;stroke:currentColor}</style>" +
      '<polyline points="' + points.join(" ") + '"/></svg>';
  }
}

registerElement("quarry-sparkline", Sparkline);
