"use strict";
// A non-language provider. The key is intentionally in the second column.
const fs=require("node:fs");
const path=require("node:path");
const assert=require("node:assert/strict");
const {provider}=require("../runtime/demand/node.cjs");

module.exports=async function checkDemand(tmp,run) {
  const dir=path.join(tmp,"metrics");
  fs.mkdirSync(dir);
  const calls=[];
  const keys=["left","right"];
  const group=(name,arity,key,produce)=>({
    partitioned:true,relations:[{name,arity,key}],
    produce(i,scope) {
      calls.push(name+"."+scope);
      return [{name,arity,rows:produce(i,scope)}];
    }
  });
  const source=provider({dir,snapshot:"one",producer:"metrics",keys,
    tel:{span:(_,fn)=>fn(),count:()=>{}},
    groups:[
      group("preview_measure",2,2,(i,k)=>[[i+3,k]]),
      group("preview_blocked",1,1,(i,k)=>i?[[k]]:[]),
      group("preview_unused",1,0,()=>[[0]])
    ]});
  const ask=(q,fail=false,options=[])=>run("noema-query",
    ["--demand",dir,"--wait-ms","4000",...options,"datalog","-e",q],fail);
  const one='ok(N) :- preview_measure(N,"left"), !preview_blocked("left"). ? ok(N).';
  const aggregate='t(N) :- N = count K : (preview_measure(V,K)). ? t(N).';
  const timer=setInterval(()=>source.drain(),5);
  try {
    const result=await ask(one);
    assert.match(result,/\n3\r?\n/);
    assert.deepEqual(calls.sort(),["preview_blocked.left","preview_measure.left"]);
    assert.equal(await ask(one),result);
    assert.equal(calls.length,2);
    assert.match(await ask(aggregate),/\n2\r?\n/);
    assert.deepEqual(calls.slice(2),["preview_measure.right"]);
    assert.match(await ask(aggregate,false,["--scope","right"]),/\n1\r?\n/);
    assert.match(await ask('ok(K) :- preview_measure(V,K), !preview_blocked(K). ? ok(K).'),/\nleft\r?\n\(1 rows\)/);
    assert.deepEqual(calls.slice(3),["preview_blocked.right"]);
    assert.match(await ask('? preview_measure(N,"missing").',true),/unknown demand scope/);
    assert.match(await ask('? preview_unknown(N).',true),/unknown demand relation/);
    assert.match(await ask(one,true,["--db","x"]),/only reads/);
    source.status("closed");
    assert.equal(await ask(one),result);
    assert.match(await ask("? preview_unused(V).",true),/closed before materializing/);
    const file=path.join(dir,"blocks","0-0.json");
    const block=JSON.parse(fs.readFileSync(file,"utf8"));
    fs.writeFileSync(file,JSON.stringify({...block,snapshot:"two"}));
    assert.match(await ask(one,true),/wrong demand block identity/);
    block.relations[0].rows[0][1]="right";
    fs.writeFileSync(file,JSON.stringify(block));
    assert.match(await ask(one,true),/misplaced demand row/);
    source.status("failed");
    assert.match(await ask(one,true),/failed or unavailable/);
    console.log("Demand scopes, negation, full aggregates, snapshot isolation and refusal passed");
  } finally {clearInterval(timer);}
};
