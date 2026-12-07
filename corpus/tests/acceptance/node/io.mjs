// Shared stdin/stdout plumbing for the node helpers. Diagnostics from imported modules go to stderr:
// stdout carries only the JSON answer.
console.log = console.error;

export async function readStdinJson() {
  let s = "";
  process.stdin.setEncoding("utf8");
  for await (const chunk of process.stdin) s += chunk;
  return JSON.parse(s);
}

export function writeStdoutJson(value) {
  process.stdout.write(JSON.stringify(value));
}
