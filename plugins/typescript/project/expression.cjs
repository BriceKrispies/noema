"use strict";
const {logical} = require("./compiler.cjs");

function startPosition(sf, at) {
  const match = /^([1-9]\d*):([1-9]\d*)$/.exec(at);
  if (!match) throw Error("expected a one-based LINE:COLUMN expression start");
  const line = Number(match[1]) - 1, column = Number(match[2]) - 1;
  const starts = sf.getLineStarts();
  const position = starts[line] + column;
  if (!Number.isSafeInteger(position) || position >= (starts[line + 1] ?? sf.text.length))
    throw Error("expression start is outside the specified line");
  return position;
}

function editableExpression(ts, n) {
  return ts.isExpression(n) && ts.isExpressionNode(n) && !ts.isDeclarationName(n) &&
    !(ts.isPropertyAccessExpression(n.parent) && n.parent.name === n);
}

function expressionAt(ts, sf, start, spelling) {
  if (!spelling || !sf.text.startsWith(spelling, start)) throw Error("expression spelling differs at the requested position");
  const end = start + spelling.length;
  const found = [];
  function visit(n) {
    if (n.pos > start || n.end < end || ts.isTypeNode(n)) return;
    if (n.end === end && n.getStart(sf) === start && editableExpression(ts, n)) {
      found.push(n);
    }
    ts.forEachChild(n, visit);
  }
  visit(sf);
  if (found.length !== 1) throw Error("expected one complete expression at the requested span");
  return found[0];
}

function expressionWithin(ts, sf, declaration, spelling) {
  const matches = [];
  function visit(n) {
    if (ts.isTypeNode(n) || n.end - n.pos < spelling.length) return;
    if (editableExpression(ts, n) && n.end - n.getStart(sf) === spelling.length &&
        n.getText(sf) === spelling) matches.push(n);
    ts.forEachChild(n, visit);
  }
  ts.forEachChild(declaration, visit);
  if (matches.length !== 1)
    throw Error("expected one matching expression inside " + declaration.name.text + ", found " + matches.length);
  return matches[0];
}

// Compare both concrete trees with one expression removed. Normalizing the
// positions across that hole retains the boundaries of every surrounding token.
function checkSurroundings(oldFile, oldNode, newFile, newNode) {
  const start = oldNode.getStart(oldFile);
  function outside(position, end) {
    if (position <= start) return position;
    if (position >= end) return position - (end - start);
    throw Error("replacement overlaps the surrounding syntax");
  }
  const pending = [[oldFile, newFile]];
  let matched = false;
  while (pending.length) {
    const [a, b] = pending.pop();
    if (a === oldNode && b === newNode) { matched = true; continue; }
    if (a === oldNode || b === newNode || a.kind !== b.kind ||
        outside(a.pos, oldNode.end) !== outside(b.pos, newNode.end) ||
        outside(a.getStart(oldFile), oldNode.end) !== outside(b.getStart(newFile), newNode.end) ||
        outside(a.end, oldNode.end) !== outside(b.end, newNode.end)) {
      throw Error("replacement changes syntax outside the selected expression");
    }
    const left = a.getChildren(oldFile), right = b.getChildren(newFile);
    if (left.length !== right.length) throw Error("replacement changes the surrounding child list");
    for (let i = 0; i < left.length; i++) pending.push([left[i], right[i]]);
  }
  if (!matched) throw Error("replacement did not occupy the same compiler tree position");
}

function replaceExpression(ts, before, texts, file, at, old, value, declaration) {
  const sf = before.program.getSourceFile(logical(file));
  if (!texts.has(file) || !sf || sf.scriptKind === ts.ScriptKind.JSON || sf.isDeclarationFile)
    throw Error("expression file must be a stored implementation source");
  const node = declaration ? expressionWithin(ts, sf, declaration, old) : expressionAt(ts, sf, startPosition(sf, at), old);
  const start = node.getStart(sf);
  texts.set(file, sf.text.slice(0, start) + value + sf.text.slice(node.end));
  return {old, value, check(after) {
    if (before.files.length !== after.files.length || before.files.some((f, i) => f.path !== after.files[i].path))
      throw Error("expression replacement changes the project file set");
    const edited = after.program.getSourceFile(sf.fileName);
    const replacement = expressionAt(ts, edited, start, value);
    checkSurroundings(sf, node, edited, replacement);
  }};
}

module.exports = {replaceExpression};
