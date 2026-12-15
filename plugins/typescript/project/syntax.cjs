"use strict";

// Preorder of the compiler's concrete tree. Trivia belongs to the following
// terminal, including EOF. No source buffer is part of the model.
function model(ts, sf, file) {
  const nodes = [];
  let cursor = 0;
  const text = sf.text;
  function trivia(stop) {
    const result = [];
    if (stop < cursor) throw Error(file + ": overlapping tokens");
    if (cursor === stop) return result;
    const scan = ts.createScanner(ts.ScriptTarget.Latest, false, ts.LanguageVariant.Standard, text.slice(cursor, stop));
    for (let k = scan.scan(); k !== ts.SyntaxKind.EndOfFileToken; k = scan.scan()) {
      const s = scan.getTokenText();
      switch (k) {
        case ts.SyntaxKind.WhitespaceTrivia: case ts.SyntaxKind.NewLineTrivia: result.push(["space", s]); break;
        case ts.SyntaxKind.SingleLineCommentTrivia: result.push(["line", s.slice(2)]); break;
        case ts.SyntaxKind.MultiLineCommentTrivia:
          if (!s.endsWith("*/")) throw Error(file + ": unclosed block comment");
          result.push(["block", s.slice(2, -2)]); break;
        case ts.SyntaxKind.ShebangTrivia: result.push(["shebang", s.slice(2)]); break;
        default: throw Error(file + ":" + cursor + ": unowned trivia " + ts.SyntaxKind[k]);
      }
    }
    return result;
  }
  const jsdoc = n => n.kind >= ts.SyntaxKind.FirstJSDocNode && n.kind <= ts.SyntaxKind.LastJSDocNode;
  function walk(n) {
    const kind = String(n.kind);
    if (n.kind > ts.SyntaxKind.LastToken) {
      const children = n.getChildren(sf).filter(c => !jsdoc(c));
      nodes.push([kind, children.length]);
      for (const c of children) walk(c);
      return;
    }
    if (n.kind === ts.SyntaxKind.EndOfFileToken) {
      nodes.push([kind,"eof","","",trivia(text.length)]);
      cursor = text.length;
      return;
    }
    const start = n.getStart(sf, false);
    const leading = trivia(start);
    const raw = text.slice(start,n.end);
    const fixed = ts.tokenToString(n.kind);
    let form, val, spelling = "";
    if (raw === fixed) { form = "fixed"; val = fixed; }
    else if (ts.isStringLiteral(n) && ["'",'"'].includes(raw[0]) && raw.slice(1,-1) === n.text) {
      form = raw[0] === "'" ? "single" : "double"; val = n.text;
    } else if (typeof n.text === "string" && raw === n.text) { form = "word"; val = n.text; }
    else {
      const cooked = n.text ?? fixed;
      if (typeof cooked !== "string") throw Error(file + ":" + start + ": unknown token " + ts.SyntaxKind[n.kind]);
      // Encoded explicitly so unpaired UTF-16 surrogates survive JSON/Lean transport.
      form = "spelled"; val = Buffer.from(cooked,"utf16le").toString("hex"); spelling = raw;
    }
    nodes.push([kind,form,val,spelling,leading]);
    cursor = n.end;
  }
  walk(sf);
  if (cursor !== text.length) throw Error("unconsumed source in " + file);
  return {path:file,scriptKind:ts.ScriptKind[sf.scriptKind],nodes};
}

function leadingText(facts) {
  return facts.map(([kind,s])=>{
    switch(kind) {
      case "space": return s;
      case "line": return "//"+s;
      case "block": return "/*"+s+"*/";
      case "shebang": return "#!"+s;
      default: throw Error("unknown trivia " + kind);
    }
  }).join("");
}
function terminal(row) {
  switch(row[1]) {
    case "word": case "fixed": return row[2];
    case "spelled": return row[3];
    case "single": return "'"+row[2]+"'";
    case "double": return '"'+row[2]+'"';
    case "eof": return "";
    default: throw Error("unknown terminal " + row[1]);
  }
}
function replaceTerminals(file,edits) {
  const wanted=new Map(edits.map(e => [e.start,e]));
  if(wanted.size!==edits.length) throw Error("overlapping semantic edits");
  let offset=0;
  const chunks=[];
  for(const row of file.nodes) {
    if(row.length===2) continue;
    const trivia=leadingText(row[4]);
    chunks.push(trivia);
    offset+=trivia.length;
    const old=terminal(row);
    const edit=wanted.get(offset);
    if(edit) {
      if(edit.old!==old) throw Error("edit span differs from the stored terminal");
      const replacement=[...edit.token,row[4]];
      row.splice(0,row.length,...replacement);
      wanted.delete(offset);
    }
    chunks.push(terminal(row));
    offset+=old.length;
  }
  if(wanted.size) throw Error("edit is not anchored to a stored terminal");
  return chunks.join("");
}
// UTF-16 starts include the spelling of prior tokens and every trivia owner.
// The flattened writer tree uses preorder indices, unlike ts.forEachChild.
function identifierTerminals(ts,file) {
  const found = new Map();
  let offset = 0;
  for (const [index,row] of file.nodes.entries()) {
    if (row.length===2) continue;
    offset += leadingText(row[4]).length;
    const text = terminal(row);
    if (row[0]===String(ts.SyntaxKind.Identifier)) {
      if (found.has(offset)) throw Error("ambiguous identifier terminal");
      found.set(offset,{index,end:offset+text.length,text,form:row[1]});
    }
    offset += text.length;
  }
  return found;
}
module.exports = {model,replaceTerminals,identifierTerminals};
