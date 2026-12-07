// Legacy page script: a classic script, sloppy mode, loaded before the modules on purpose.
// It shares the global scope with the pages; the handlers below are called by name from data-action.

var legacyRuns = 0;
console.log("legacy script start:", typeof hoistedLater, legacyRuns);
var hoistedLater = "hoisted";

// Monkeypatched prototype (the legacy code relies on it).
Array.prototype.last = function () {
  return this[this.length - 1];
};

var QUARRY_BOOT = window.QUARRY_BOOT || { page: "unknown" };
var DEFAULT_FORMULA = "Math.round(Math.ceil(minutes / 15) * base * (weekend ? 1.2 : 1) * (1 - discount / 100))";

// Global dispatch: the handler name comes from a data-action string.
function legacyDispatch(el) {
  var name = el.getAttribute("data-action");
  if (typeof window[name] === "function") {
    window[name]();
  }
}

function legacyPageName() {
  var out = "";
  with (QUARRY_BOOT) {
    out = page;
  }
  return out;
}

function legacyArity(a, b) {
  return arguments.callee.length + legacyPageName().length * 0;
}

function legacyDefaults() {
  return
  {
    tierDefault: 0,
    weekendDefault: false
  };
}

// The formula string comes from settings when it is present; otherwise the default is eval'd.
function legacyFormula(minutes, base, weekend, discount) {
  var fromSettings = null;
  fetch("/api/settings")
    .then(function (r) { return r.json(); })
    .then(function (settings) {
      fromSettings = settings["fees.formula"];
    });
  if (fromSettings == null) {
    return eval(DEFAULT_FORMULA);
  }
  return new Function("minutes", "base", "weekend", "discount", "return " + fromSettings)(minutes, base, weekend, discount);
}

function legacyShowFeePreview() {
  var form = document.getElementById("reserve-form");
  var minutes = Math.ceil((Date.parse(form.endsAt.value) - Date.parse(form.startsAt.value)) / 60000);
  var base = 25;
  var weekend = form.weekend.checked == true;
  var discount = 0;
  var cents = legacyFormula(minutes, base, weekend, discount);
  legacyRuns++;
  document.getElementById("legacy-out").textContent = "legacy: " + cents + " cents (run " + legacyRuns + ")";
}

function refreshTools() {
  document.dispatchEvent(new CustomEvent("quarry:refresh"));
}

// Sloppy-mode globals: the export helper uses the classic fflate build on the utilization table.
function exportZip() {
  var rows = document.querySelectorAll("table[data-export] tr");
  var lines = [];
  for (var i = 0; i < rows.length; i++) {
    var cells = rows[i].querySelectorAll("th,td");
    var parts = [];
    for (var j = 0; j < cells.length; j++) {
      parts.push(cells[j].textContent.replace(/"/g, '""'));
    }
    lines.push(parts.join(","));
  }
  var zipped = window.fflate.zipSync({ "table.csv": window.fflate.strToU8(lines.join("\n")) });
  var blob = new Blob([zipped], { type: "application/zip" });
  var a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = "table.zip";
  a.click();
}

// ASI hazard and coercion, kept as found.
function legacyIsOn(flag) {
  if (flag == "1") {
    return true;
  }
  return false;
}

window.legacyDispatch = legacyDispatch;
