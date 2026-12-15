'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const [lib, input, output, roundArg] = process.argv.slice(2);
const ts = require(path.join(lib, 'typescript.js'));
const round = Number(roundArg);
const configPath = path.join(input, 'tsconfig.json');
const config = ts.readConfigFile(configPath, ts.sys.readFile);
if (config.error) throw new Error(ts.flattenDiagnosticMessageText(config.error.messageText, '\n'));
const parsed = ts.parseJsonConfigFileContent(config.config, ts.sys, input, {}, configPath);
if (parsed.errors.length) throw new Error(ts.flattenDiagnosticMessageText(parsed.errors[0].messageText, '\n'));
const host = {
  ...ts.sys,
  useCaseSensitiveFileNames: () => ts.sys.useCaseSensitiveFileNames,
  getCurrentDirectory: () => input,
  getCompilationSettings: () => parsed.options,
  getScriptFileNames: () => parsed.fileNames,
  getScriptVersion: () => '0',
  getScriptSnapshot(file) {
    if (!ts.sys.fileExists(file)) return undefined;
    return ts.ScriptSnapshot.fromString(fs.readFileSync(file, 'utf8'));
  },
  getDefaultLibFileName: ts.getDefaultLibFilePath,
};
const service = ts.createLanguageService(host);
const program = service.getProgram();
const checker = program.getTypeChecker();
const files = parsed.fileNames.map(name => program.getSourceFile(name));

function collect(root, predicate) {
  const matches = [];
  function visit(node) {
    if (predicate(node)) matches.push(node);
    ts.forEachChild(node, visit);
  }
  visit(root);
  return matches;
}

function only(nodes) {
  if (nodes.length !== 1) throw new Error('Expected exactly one match, found ' + nodes.length);
  return nodes[0];
}

function label(decl) {
  if (ts.isParameter(decl)) return label(decl.parent) + '.' + decl.name.text;
  const rel = path.relative(path.join(input, 'src'), decl.getSourceFile().fileName);
  return rel.split(path.sep).join('/') + '#' + decl.name.text;
}

const functions = files.flatMap(file => file.statements.filter(ts.isFunctionDeclaration));
const fn = name => only(functions.filter(d => d.name.text === name));
const binding = (root, name) => only(collect(root, n => ts.isVariableDeclaration(n) && n.name.text === name));
const calls = decl => collect(decl.body, ts.isCallExpression);
const target = call => checker.getResolvedSignature(call).declaration;
const callTo = (decl, callee) => only(calls(decl).filter(call => target(call) === callee));
const forecast = fn('forecast');
const probe = fn('probe');
const tariff = files.find(file => path.basename(file.fileName) === 'tariff.ts');
const edges = functions.flatMap(caller => calls(caller).map(call => [caller, target(call)]));

function field(type, key, site) {
  return checker.getTypeOfSymbolAtLocation(checker.getPropertyOfType(type, key), site);
}

function leaves(decl) {
  const result = {};
  function walk(type, keys) {
    if (!(type.flags & ts.TypeFlags.Object)) {
      result[keys.join('.')] = checker.typeToString(type);
      return;
    }
    for (const symbol of checker.getPropertiesOfType(type)) {
      walk(checker.getTypeOfSymbolAtLocation(symbol, decl), [...keys, symbol.name]);
    }
  }
  walk(checker.getReturnTypeOfSignature(checker.getSignatureFromDeclaration(decl)), []);
  return result;
}

function paths(start, end) {
  function closure(seed, direction) {
    const found = new Set([seed]);
    for (const current of found) {
      for (const pair of edges) if (pair[direction] === current) found.add(pair[1 - direction]);
    }
    return found;
  }
  const fromStart = closure(start, 0);
  const toEnd = closure(end, 1);
  const names = edges.filter(([a, b]) => fromStart.has(a) && toEnd.has(b))
    .map(([a, b]) => label(a) + '->' + label(b));
  return [...new Set(names)].sort();
}

// Instrument emitted code only. The project and the service snapshots stay unchanged.
function observe(units) {
  const values = new Map();
  const loaded = new Map();
  const capture = (name, value) => { values.set(name, value); return value; };
  const trace = context => file => {
    const f = context.factory;
    function visit(node) {
      if (ts.isFunctionDeclaration(node)) {
        const record = child => {
          if (!ts.isReturnStatement(child) || !child.expression) return ts.visitEachChild(child, record, context);
          const args = [f.createStringLiteral(node.name.text), child.expression];
          return f.updateReturnStatement(child, f.createCallExpression(f.createIdentifier('__capture'), undefined, args));
        };
        return ts.visitEachChild(node, record, context);
      }
      return node;
    }
    return ts.visitEachChild(file, visit, context);
  };
  function load(file) {
    if (loaded.has(file)) return loaded.get(file);
    const js = ts.transpileModule(file.text, {
      fileName: file.fileName,
      compilerOptions: { target: parsed.options.target, module: ts.ModuleKind.CommonJS },
      transformers: { before: [trace] },
    }).outputText;
    const exports = {};
    loaded.set(file, exports);
    vm.runInNewContext(js, {
      exports, __capture: capture,
      require(spec) {
        const modulePath = path.resolve(path.dirname(file.fileName), spec.replace(/\.js$/, '.ts'));
        return load(only(files.filter(f => path.resolve(f.fileName) === modulePath)));
      },
    }, { filename: file.fileName });
    return exports;
  }
  const total = load(probe.getSourceFile())[probe.name.text](units);
  const line = values.get('invoice');
  return [line.base, line.usage.billed, values.get('net'), values.get('forecast'), total];
}

const edits = new Map();
function edit(file, start, end, text) {
  if (!files.includes(file)) throw new Error('Edit outside the supplied project');
  if (!edits.has(file)) edits.set(file, []);
  edits.get(file).push({ start, end, text });
}
function replace(node, text) {
  edit(node.getSourceFile(), node.getStart(), node.getEnd(), text);
}
function setConstant(name, value) {
  replace(binding(tariff, name).initializer, String(value));
}
function rename(decl, newName) {
  const locations = service.findRenameLocations(decl.getSourceFile().fileName, decl.name.getStart(), false, false, false);
  if (!locations?.length) throw new Error('No rename locations');
  for (const { fileName, textSpan: { start, length } } of locations) {
    const file = program.getSourceFile(fileName);
    if (file.text.slice(start, start + length) === decl.name.text) edit(file, start, start + length, newName);
  }
}

let answer;
if (round === 1) {
  const line = binding(probe, 'line').name;
  const usage = field(checker.getTypeAtLocation(line), 'usage', line);
  answer = {
    q1: label(target(only(calls(forecast)))),
    q2: checker.typeToString(checker.getTypeAtLocation(binding(tariff, 'freeUnits').name)),
    q3: checker.typeToString(field(usage, 'units', line)),
  };
  setConstant('freeUnits', 6);
} else if (round === 2) {
  const overage = fn('overage');
  const comparison = only(collect(fn('net').body, n => ts.isBinaryExpression(n) && n.operatorToken.kind === ts.SyntaxKind.GreaterThanToken));
  const breakdown = callTo(fn('invoice'), fn('breakdown'));
  const shorthand = only(collect(breakdown.arguments[0], n => ts.isShorthandPropertyAssignment(n) && n.name.text === 'units'));
  answer = {
    q1: [...new Set(edges.filter(([, b]) => b === overage).map(([a]) => label(a)))].sort(),
    q2: label(checker.getSymbolAtLocation(comparison.left).valueDeclaration),
    q3: label(checker.getShorthandAssignmentValueSymbol(shorthand).valueDeclaration),
  };
  rename(overage, 'excessFee');
} else if (round === 3) {
  const fee = fn('excessFee');
  answer = {
    q1: paths(probe, fee),
    q2: leaves(fn('invoice')),
    q3: observe(6),
  };
  setConstant('unitRate', 4);
  const increment = callTo(forecast, fee).arguments[0];
  replace(increment.right, '2');
  const sum = only(collect(probe.body, ts.isReturnStatement)).expression;
  const net = callTo(probe, fn('net'));
  const extra = callTo(probe, forecast);
  const [billed, credit] = net.arguments;
  const combined = billed.getText() + ' + ' + extra.getText();
  replace(sum, sum.left.left.getText() + ' + ' + net.expression.getText() + '(' + combined + ', ' + credit.getText() + ')');
} else {
  throw new Error('Expected round 1, 2, or 3');
}

fs.cpSync(input, output, { recursive: true, force: false, errorOnExist: true });
for (const [file, changes] of edits) {
  let source = file.text;
  let boundary = source.length;
  for (const { start, end, text } of changes.sort((a, b) => b.start - a.start)) {
    if (end > boundary) throw new Error('Overlapping edits');
    source = source.slice(0, start) + text + source.slice(end);
    boundary = start;
  }
  fs.writeFileSync(path.join(output, path.relative(input, file.fileName)), source);
}
process.stdout.write(JSON.stringify(answer));
