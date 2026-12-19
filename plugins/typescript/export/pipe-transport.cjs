"use strict";
// SyncTransport for TypeScript's --api stdio protocol. AppContainer cannot
// open the Node client's system named pipe. The launcher supplies two private
// anonymous pipes instead. Only realpath is delegated, within the same sandbox.
const fs = require("node:fs");
const path = require("node:path");

// The compiler's default Windows resolver walks from the drive root. The
// sandbox can inspect only granted subtrees, so start at the checkout root.
// Resolve each symlink against its containing directory and bound cycles.
function checkoutPath(root,file,links,depth=0) {
  if (depth>40) throw Error("too many symbolic links: "+file);
  const rel=path.relative(root,file);
  if (path.isAbsolute(rel)||rel===".."||rel.startsWith(".."+path.sep)) {
    if (depth) throw Error("link leaves the granted checkout: "+file);
    return {kind:"useOS"};
  }
  const parts=rel.split(path.sep);
  let current=root;
  for(let i=0;i<parts.length;i++) {
    const next=path.join(current,parts[i]);
    if (!links.has(next)) links.set(next,linkAt(next));
    const link=links.get(next);
    if (link!==null) {
      const target=path.resolve(current,link,...parts.slice(i+1));
      return checkoutPath(root,target,links,depth+1);
    }
    current=next;
  }
  return {kind:"value",value:current.split(path.sep).join("/")};
}
const linkAt=file=>fs.lstatSync(file).isSymbolicLink() ? fs.readlinkSync(file) : null;
const {spawn} = require("node:child_process");

module.exports = function pipeTransport(exe,cwd,checkout,{writeBinHeader,binHeaderSize}) {
  const links=new Map();
  const child=spawn(exe,["--api","--cwd",cwd,"--useCaseSensitiveFileNames=false","--callbacks=realpath"],
    {windowsHide:true,stdio:[3,6,2]});
  fs.closeSync(3);
  fs.closeSync(6);
  const read=5, write=4;
  const buffer=Buffer.allocUnsafe(65536);
  let start=0, end=0, closed=false;
  function take(n) {
    if (n>0x20000000) throw Error("oversized compiler response");
    const bytes=Buffer.allocUnsafe(n);
    for (let offset=0;offset<n;) {
      if (start===end) {
        start=0;
        end=fs.readSync(read,buffer,0,buffer.length,null);
        if (!end) throw Error("compiler channel closed during response");
      }
      const size=Math.min(n-offset,end-start);
      buffer.copy(bytes,offset,start,start+size);
      start+=size;
      offset+=size;
    }
    return bytes;
  }
  function binary() {
    const width=({196:1,197:2,198:4})[take(1)[0]]; // bin8, bin16, bin32
    if (!width) throw Error("invalid compiler binary field");
    return take(take(width).readUIntBE(0,width));
  }
  function send(tag,name,data) {
    // MessagePack [request, method, payload].
    const bytes=Buffer.allocUnsafe(2+binHeaderSize(name.length)+name.length+binHeaderSize(data.length)+data.length);
    bytes[0]=0x93; bytes[1]=tag;
    let pos=writeBinHeader(bytes,2,name.length);
    pos+=name.copy(bytes,pos);
    data.copy(bytes,writeBinHeader(bytes,pos,data.length));
    for (let i=0;i<bytes.length;) {
      const n=fs.writeSync(write,bytes,i,bytes.length-i);
      if (!n) throw Error("compiler pipe write failed");
      i+=n;
    }
  }
  function request(method,payload) {
    if (closed) throw Error("compiler channel closed");
    const name=Buffer.from(method), data=Buffer.from(payload);
    send(1,name,data);
    for (;;) {
      const header=take(2);
      if (header[0]!==0x93) throw Error("invalid compiler response");
      const tag=header[1]===0xcc ? take(1)[0] : header[1];
      const response=binary(), result=binary();
      if (tag===6 && response.toString()==="realpath") {
        let answer;
        try {
          answer=checkoutPath(checkout,JSON.parse(result),links);
        } catch(e) {
          if (!["ENOENT","ENOTDIR"].includes(e.code)) throw e;
          answer={kind:"useOS"};
        }
        send(2,response,Buffer.from(JSON.stringify(answer)));
        continue;
      }
      if (!response.equals(name)) throw Error("compiler method mismatch");
      if (tag===5) throw Error(result.toString());
      if (tag!==4) throw Error("unexpected compiler response");
      transport.lastBytesSent=data.length;
      transport.lastBytesReceived=result.length;
      return result;
    }
  }
  const transport={
    lastBytesSent:0, lastBytesReceived:0,
    requestSync:(method,payload)=>request(method,payload).toString(),
    requestBinarySync:request,
    validate() {
      for(const [file,link] of links)
        if(linkAt(file)!==link) throw Error("compiler path changed: "+file);
    },
    close() {
      if (closed) return;
      closed=true;
      fs.closeSync(write);
      fs.closeSync(read);
      child.kill();
    }
  };
  return transport;
};
