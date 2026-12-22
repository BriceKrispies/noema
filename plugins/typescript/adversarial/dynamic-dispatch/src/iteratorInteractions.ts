export function aliasOwnMethod() {
  const it:Iterator<number>=[1].values();
  Object.defineProperty(it, "next", {value(){return {done:true, value:99}}});
  return it.next().value === 99;
}

export function noLengthShortcut() {
  const it=[1,2].values();
  Object.defineProperty(it,"length",{value:0});
  let n=0;
  for(const x of it) n+=x;
  return n===3;
}

export function nestedSpread() {
  const a=[1];
  Object.defineProperty(a,Symbol.iterator,{value:7});
  try {return [...a].length===0;}
  catch(e) {return e instanceof TypeError;}
}

export function lateOverride() {
  const log={s:""};
  const it:Iterator<number>=[1].values();
  Object.defineProperty(it,"next",{configurable:true,get() {
    log.s+="g";
    return function(this:unknown, ...args:unknown[]){
      log.s+=this===it ? "n" : "x";
      return {done:true, value:args.length};
    };
  }});
  const r=it.next((log.s+="a",Object.defineProperty(it,"next",{value:()=>({done:true,value:22})}),9));
  return log.s==="gan" && r.value===1 && it.next().value===22;
}

export function iteratorPrototypeReplacement() {
  const a=new Uint8Array(1);
  const p=Reflect.getPrototypeOf([1].values())!;
  const old=Reflect.get(p,"next");
  try {
    Reflect.set(p,"next",()=>({done:true}));
    const out=[...a];
    return out.length===0;
  } finally {Reflect.set(p,"next",old);}
}

export function stringCloseIsolation() {
  const p=Reflect.getPrototypeOf([1].values())!;
  const log={n:0};
  try {
    Reflect.set(p,"return",()=>{log.n++;return {done:true};});
    for (const x of ("xy" as Iterable<string>)) break;
    return log.n===0;
  } finally { Reflect.deleteProperty(p,"return"); }
}

export function arrayClose() {
  const p=Reflect.getPrototypeOf([1].values())!;
  const log={n:0};
  try {
    Reflect.set(p,"return",()=>{log.n++;return {done:true};});
    for (const x of [1]) break;
    return log.n===1;
  } finally { Reflect.deleteProperty(p,"return"); }
}

export function iteratorKeys() {
  const proto=Reflect.getPrototypeOf(Reflect.getPrototypeOf([1].values())!)!;
  return Reflect.ownKeys(proto).length>1;
}
