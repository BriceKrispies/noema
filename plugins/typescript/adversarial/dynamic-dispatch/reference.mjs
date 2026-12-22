// Run only compiler-emitted code. No AST instrumentation, frozen built-ins,
// synthesized host responses, or execution by the native translator.
import {readFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {join} from 'node:path';
if (process.version !== 'v24.15.0') throw Error('reference runtime mismatch');
for (const row of readFileSync(process.argv[2], 'utf8').trimEnd().split(/\r?\n/)) {
  const [id,key] = row.split('\t');
  const [path, fn] = key.split(':');
  const url = pathToFileURL(join(process.argv[3], path.slice(4,-3) + '.js'));
  url.searchParams.set('case', id);
  const fixture = await import(url.href);
  const result = await fixture[fn]();
  if (result !== true) throw Error(id + ' did not witness the intended behavior: ' + result);
  console.log(id + '\tbool:1');
}
