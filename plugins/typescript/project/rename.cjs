"use strict";
const {span} = require("../export/telemetry.cjs");
const {replaceTerminals}=require("./syntax.cjs");
const {logical}=require("./compiler.cjs");

// Compare declaration identities, including alias targets, at every identifier.
// The map translates positions through the proposed token edits. Source names
// alone cannot detect a rename that captures an existing reference.
function bindings(ts,p,mapPosition) {
  const checker=p.program.getTypeChecker(), result=new Map();
  function declarations(sym) {
    return (sym?.declarations || []).map(n=>{
      const sf=n.getSourceFile();
      const at=(n.name || n).getStart(sf);
      return [sf.fileName,mapPosition(sf.fileName,at),n.kind];
    }).sort();
  }
  for(const sf of p.checked) {
    function walk(n) {
      if(ts.isIdentifier(n) || ts.isPrivateIdentifier(n)) {
        const s=checker.getSymbolAtLocation(n);
        const ids=[declarations(s)];
        if(s && s.flags & ts.SymbolFlags.Alias) ids.push(declarations(checker.getAliasedSymbol(s)));
        if(ts.isShorthandPropertyAssignment(n.parent))
          ids.push(declarations(checker.getShorthandAssignmentValueSymbol(n.parent)));
        result.set(sf.fileName+":"+mapPosition(sf.fileName,n.getStart(sf)),JSON.stringify(ids));
      }
      ts.forEachChild(n,walk);
    }
    walk(sf);
  }
  return result;
}

function rename(ts,before,texts,stored,file,at,name) {
  const sf=before.program.getSourceFile(logical(file));
  if(!sf) throw Error("rename file is outside the checked project");
  const coords=/^([1-9]\d*):([1-9]\d*)$/.exec(at);
  if(!coords || !ts.isIdentifierText(name,ts.ScriptTarget.Latest)) throw Error("expected line:column and a valid identifier");
  const pos=sf.getPositionOfLineAndCharacter(Number(coords[1])-1,Number(coords[2])-1);
  const ls=before.languageService();
  const changes=new Map();
  try {
    const info=span("ts.rename.info", () => ls.getRenameInfo(sf.fileName,pos,{allowRenameOfImportPath:false}));
    if(!info.canRename || info.fileToRename) throw Error(info.localizedErrorMessage || "file rename requires a module edit");
    const locations=span("ts.rename.locations", () => ls.findRenameLocations(sf.fileName,pos,false,false,true));
    for(const loc of locations || []) {
      if(loc.prefixText || loc.suffixText) throw Error("rename needs a shorthand or alias insertion at "+loc.fileName);
      const p=loc.fileName.slice("/project/".length), text=texts.get(p);
      if(text===undefined || logical(p)!==loc.fileName) throw Error("rename requires a source outside this project");
      const {start,length}=loc.textSpan;
      const old=text.slice(start,start+length);
      if(!ts.isIdentifierText(old,ts.ScriptTarget.Latest)) throw Error("rename needs an escaped or non-identifier spelling");
      const arr=changes.get(loc.fileName)||[];
      arr.push({start,old,token:[String(ts.SyntaxKind.Identifier),"word",name,""]});
      changes.set(loc.fileName,arr);
    }
  } finally {ls.dispose();}
  if(!changes.size) throw Error("no checker-resolved rename sites");
  const mapped=(file,pos)=>(changes.get(file)||[]).reduce((n,e)=>n+(e.start+e.old.length<=pos ? name.length-e.old.length : 0),pos);
  const oldBindings=span("ts.rename.original-bindings", () => bindings(ts,before,mapped));
  let count=0;
  for(const [file,edits] of changes) {
    const path=file.slice("/project/".length);
    const model=stored.find(f=>f.path===path);
    if(!model) throw Error("rename lacks a stored file model: "+path);
    texts.set(path,replaceTerminals(model,edits));
    count+=edits.length;
  }
  return {sites:count,value:name,check(after) {
    const actual=bindings(ts,after,(_,n)=>n);
    if(actual.size!==oldBindings.size) throw Error("rename changed the number of bound identifiers");
    for(const [k,v] of oldBindings)
      if(actual.get(k)!==v) throw Error("rename changed a binding at "+k);
  }};
}
module.exports={rename};
