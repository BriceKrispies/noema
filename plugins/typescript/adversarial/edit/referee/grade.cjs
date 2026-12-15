"use strict";

const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const { createHash } = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { pathToFileURL } = require("node:url");

const before = "weekendDays";
const after = "parseWeekendDays";
const settingsFile = "src/settings.ts";
const compilerHash = "a7c60341ad521ea4212d623efa39e6bf3650dd6cf9626693d317a08abee1e23a";
const results = {};

function check(category, checkBody) {
  try {
    const detail = checkBody();
    results[category] = { pass: true, detail };
    return detail;
  } catch (error) {
    results[category] = { pass: false, error: error.message };
    return undefined;
  }
}

function names(dir) {
  const files = [];
  function walk(base) {
    for (const item of fs.readdirSync(path.join(dir, base), { withFileTypes: true })) {
      const name = path.posix.join(base, item.name);
      if (item.isDirectory()) walk(name);
      else if (item.isFile()) files.push(name);
      else throw Error("Unexpected filesystem entry: " + name);
    }
  }
  walk("");
  return files.sort();
}

function relative(root, name) {
  return path.relative(root, name).split(path.sep).join("/");
}

function failList(label, problems) {
  if (problems.length) throw Error(label + ": " + problems.join(", "));
}

function compiler() {
  const lib = process.env.TRIAL_TS || path.join(process.env.APPDATA, "npm/node_modules/typescript/lib/typescript.js");
  assert.equal(createHash("sha256").update(fs.readFileSync(lib)).digest("hex"), compilerHash);
  const ts = require(path.resolve(lib));
  assert.equal(ts.version, "5.0.2");
  return ts;
}

function project(ts, root) {
  const config = path.join(root, "tsconfig.json");
  const parsed = ts.getParsedCommandLineOfConfigFile(config, {}, {
    ...ts.sys,
    onUnRecoverableConfigFileDiagnostic: d => { throw Error(ts.flattenDiagnosticMessageText(d.messageText, "\n")); }
  });
  const program = ts.createProgram(parsed.fileNames, parsed.options);
  const checker = program.getTypeChecker();
  const source = rel => program.getSourceFile(path.join(root, rel));
  const roots = parsed.fileNames.map(f => relative(root, f)).sort();
  return { root, roots, program, checker, source, configErrors: parsed.errors };
}

function exportedFunction(ts, p, spelling) {
  const sf = p.source(settingsFile);
  const module = p.checker.getSymbolAtLocation(sf);
  const symbol = p.checker.getExportsOfModule(module).find(s => s.name === spelling);
  assert.ok(symbol && ts.isFunctionDeclaration(symbol.valueDeclaration), "Missing exported function " + spelling);
  const decl = symbol.valueDeclaration;
  assert.ok(decl.body && decl.name && decl.name.text === spelling);
  return { symbol, decl };
}

// Import and export property names address the upstream module's export table.
// Local references, aliases, and lexically shadowed uses go through the checker.
function binding(ts, p, id) {
  const parent = id.parent;
  let sym;
  if ((ts.isImportSpecifier(parent) || ts.isExportSpecifier(parent)) && parent.propertyName === id) {
    const statement = ts.isImportSpecifier(parent) ? parent.parent.parent.parent : parent.parent.parent;
    if (statement.moduleSpecifier) {
      const module = p.checker.getSymbolAtLocation(statement.moduleSpecifier);
      sym = module && p.checker.getExportsOfModule(module).find(s => s.name === id.text);
    }
  }
  sym ??= p.checker.getSymbolAtLocation(id);
  return sym && (sym.flags & ts.SymbolFlags.Alias ? p.checker.getAliasedSymbol(sym) : sym);
}

function children(ts, node) {
  const nodes = [];
  ts.forEachChild(node, child => { nodes.push(child); });
  return nodes;
}

function expectations(ts, p) {
  const { symbol, decl } = exportedFunction(ts, p, before);
  const refs = [];
  const calls = [];
  for (const file of p.roots.filter(name => name.endsWith(".ts"))) {
    const sf = p.source(file);
    function visit(node, trail) {
      if (ts.isIdentifier(node)) {
        const target = binding(ts, p, node) === symbol;
        if (target) refs.push({ file, trail, start: node.getStart(sf), end: node.end, spelling: node.text });
        if (ts.isCallExpression(node.parent) && node.parent.expression === node &&
            (target || node.text.startsWith("weekendDay"))) {
          const { line, character } = sf.getLineAndCharacterOfPosition(node.getStart(sf));
          assert.ok(binding(ts, p, node), "Unresolved classified call in " + file);
          calls.push({ file, line: line + 1, column: character + 1, callee: node.text, kind: target ? "target" : "decoy" });
        }
      }
      children(ts, node).forEach((child, index) => visit(child, [...trail, index]));
    }
    visit(sf, []);
  }
  return { refs, calls, decl };
}

function checkBindings(ts, p, expected) {
  const { symbol, decl } = exportedFunction(ts, p, after);
  const module = p.checker.getSymbolAtLocation(decl.getSourceFile());
  assert.ok(!p.checker.getExportsOfModule(module).some(s => s.name === before), "Old export present");
  const errors = [];
  for (const ref of expected.refs) {
    let node = p.source(ref.file);
    for (const index of ref.trail) {
      if (!node) break;
      node = children(ts, node)[index];
    }
    if (!node || !ts.isIdentifier(node) || node.text !== (ref.spelling === before ? after : ref.spelling) ||
        binding(ts, p, node) !== symbol) errors.push(ref.file + "@" + ref.start);
  }
  failList("Missing or changed binding", errors);
  return { verifiedTargetIdentifiers: expected.refs.length, requiredSpellingChanges: expected.refs.filter(r => r.spelling === before).length };
}

function maskedSource(p, file, edits, body) {
  const raw = fs.readFileSync(path.join(p.root, file));
  const sf = p.source(file);
  const content = raw.toString("utf8");
  assert.ok(Buffer.from(content).equals(raw), "Invalid UTF-8 in " + file);
  const prefix = content.slice(0, content.length - sf.text.length);
  assert.ok(("" === prefix || "\uFEFF" === prefix) && content === prefix + sf.text, "Unexpected source encoding");
  const changes = edits.map(r => ({ start: r.start, end: r.end, text: after }));
  if (body) changes.push({ start: body.getStart(sf) + 1, end: body.end - 1, text: "\0body\0" });
  let text = sf.text;
  for (const edit of changes.sort((a, b) => b.start - a.start)) {
    text = text.slice(0, edit.start) + edit.text + text.slice(edit.end);
  }
  return Buffer.from(prefix + text);
}

function checkBytes(ts, original, candidate, expected, files) {
  const errors = [];
  for (const file of files) {
    const edits = expected.refs.filter(r => r.file === file && r.spelling === before);
    let left, right;
    if (edits.length || file === settingsFile) {
      const oldBody = file === settingsFile && expected.decl.body;
      const sf = candidate.source(file);
      const newDecl = file === settingsFile && sf.statements.find(s =>
        ts.isFunctionDeclaration(s) && [before, after].includes(s.name?.text));
      left = maskedSource(original, file, edits, oldBody);
      right = maskedSource(candidate, file, [], newDecl?.body);
    } else {
      left = fs.readFileSync(path.join(original.root, file));
      right = fs.readFileSync(path.join(candidate.root, file));
    }
    if (!left.equals(right)) errors.push(file);
  }
  failList("Unexpected bytes", errors);
  return { filesChecked: files.length };
}

function checkReport(file, calls) {
  const report = JSON.parse(fs.readFileSync(file, "utf8").replace(/^\uFEFF/, ""));
  assert.deepEqual(Object.keys(report), ["calls"]);
  assert.ok(Array.isArray(report.calls), "calls must be an array");
  const keys = ["callee", "column", "file", "kind", "line"];
  function normalized(items) {
    return items.map(row => {
      assert.deepEqual(Object.keys(row).sort(), keys);
      return JSON.stringify(keys.map(k => row[k]));
    }).sort();
  }
  assert.deepEqual(normalized(report.calls), normalized(calls));
  return { targets: calls.filter(c => c.kind === "target").length, decoys: calls.filter(c => c.kind === "decoy").length };
}

function compile(ts, p) {
  const diagnostics = [...p.configErrors, ...ts.getPreEmitDiagnostics(p.program)];
  const out = new Map();
  const emit = p.program.emit(undefined, (filename, data, bom) => {
    const key = relative(path.join(p.root, "dist"), filename);
    assert.ok(!key.startsWith("..") && !path.isAbsolute(key), "Unexpected emit path " + key);
    out.set(key, (bom ? "\uFEFF" : "") + data);
  });
  diagnostics.push(...emit.diagnostics);
  if (diagnostics.length) throw Error(diagnostics.map(d =>
    (d.file ? relative(p.root, d.file.fileName) + " " : "") + "TS" + d.code + " " +
    ts.flattenDiagnosticMessageText(d.messageText, "\n")).join("\n"));
  assert.ok(!emit.emitSkipped && out.size > 0, "No compiler output");
  return out;
}

function checkRuntime(out) {
  const parent = fs.realpathSync(os.tmpdir());
  const dir = fs.mkdtempSync(path.join(parent, "quarry-referee-"));
  try {
    for (const [name, contents] of out) {
      const dest = path.join(dir, name);
      fs.mkdirSync(path.dirname(dest), { recursive: true });
      fs.writeFileSync(dest, contents);
    }
    fs.writeFileSync(path.join(dir, "package.json"), '{"type":"module"}');
    const child = spawnSync(process.execPath, [__filename, "--probe", dir], { encoding: "utf8", timeout: 15000 });
    if (child.error) throw child.error;
    assert.equal(child.status, 0, child.stderr || "Probe process terminated");
    return JSON.parse(child.stdout);
  } finally {
    const real = fs.realpathSync(dir);
    assert.equal(path.dirname(real), parent);
    assert.ok(path.basename(real).startsWith("quarry-referee-"));
    fs.rmSync(real, { recursive: true });
  }
}

async function probe(dir) {
  const load = suffix => import(pathToFileURL(path.join(dir, suffix)).href);
  const settings = await load("settings.js");
  const calendar = await load("test-clients/calendar.js");
  const dashboard = await load("test-clients/dashboard.js");
  const api = await load("test-clients/settings-api.js");
  const regional = await load("test-clients/regional.js");
  assert.ok(!(before in settings));
  assert.equal(api.configuredDays, settings[after]);
  assert.equal(calendar.settingLabel, before);
  const cases = [
    ["", []], [", ,\t,\n", []], [" 6,0,6,1,0,5 ", [6, 0, 1, 5]],
    ["01,+2,-0,3.0,3e0,0x4,0b10,0o1,1_0,NaN,Infinity,7,-1", []],
    ["\u00a00\u2003,\t5\n,\ufeff2\ufeff,6,５,٠,\u200b4", [0, 5, 2, 6]],
    ["2,4,bad,,,  3 ,42,4,6", [2, 4, 3, 6]], ["0,1,2,3,4,5,6", [0, 1, 2, 3, 4, 5, 6]]
  ];
  function days(value, wanted) {
    assert.ok(value instanceof Set, "Expected a Set");
    assert.deepEqual([...value], wanted);
  }
  for (const [input, wanted] of cases) {
    days(settings[after](input), wanted);
    days(calendar.calendarDays(input), wanted);
    days(dashboard.auditColumns(input), wanted);
    const [configured, region] = dashboard.dashboardColumns(input, "Friday");
    days(configured, wanted);
    days(region, [5]);
  }
  days(regional.weekendDays("other"), [0]);
  days(regional.weekendDaysForRegion("Friday"), [5]);
  days(calendar.inheritedDays("Gulf"), [5, 6]);
  days(calendar.inheritedDays("other"), [6, 0]);
  return { parserCases: cases.length, checkedEntryPointsPerCase: 4, regionalAndShadowCases: 4 };
}

function grade(originalDir, candidateDir) {
  const ts = compiler();
  const baseline = project(ts, path.resolve(originalDir));
  const files = names(baseline.root);
  const expected = expectations(ts, baseline);
  const baseOutput = compile(ts, baseline);
  const root = path.resolve(candidateDir);
  check("inventory", () => {
    assert.deepEqual(names(root), [...files, "report.json"].sort());
    return { originalFiles: files.length, reports: 1 };
  });
  check("impactReport", () => checkReport(path.join(root, "report.json"), expected.calls));
  const config = check("configuration", () => {
    assert.ok(fs.readFileSync(path.join(root, "tsconfig.json")).equals(fs.readFileSync(path.join(baseline.root, "tsconfig.json"))));
    return true;
  });
  const candidate = config && project(ts, root);
  check("bindings", () => checkBindings(ts, candidate, expected));
  check("sourceBytes", () => checkBytes(ts, baseline, candidate, expected, files));
  let output;
  check("compilation", () => {
    assert.deepEqual(candidate.roots, baseline.roots);
    output = compile(ts, candidate);
    assert.deepEqual([...output.keys()].sort(), [...baseOutput.keys()].sort());
    return { projectRoots: candidate.roots.length, diagnostics: 0, emittedFiles: output.size };
  });
  check("runtime", () => {
    assert.ok(output, "No compiled candidate output");
    return checkRuntime(output);
  });
  const pass = Object.values(results).every(r => r.pass);
  console.log(JSON.stringify({ compiler: ts.version, pass, categories: results }, null, 2));
  process.exitCode = pass ? 0 : 1;
}

if (process.argv[2] === "--probe") {
  probe(process.argv[3]).then(value => console.log(JSON.stringify(value))).catch(error => { console.error(error); process.exitCode = 1; });
} else if (process.argv.length === 4) {
  grade(process.argv[2], process.argv[3]);
} else {
  throw Error("Usage: node grade.cjs ORIGINAL_PROJECT SUBMITTED_PROJECT");
}
