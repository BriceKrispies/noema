"""The file-system effect models (WG-6519, models/89_io.nm) against std on a small directory fixture.

The fixture is written here, at case-generation time, under out/std/fsfix (no links: see RustStd/Host.lean).  The
Noema side answers the models' host requests from the same files (RustStd.Host).  Stated in 89_io.nm: a directory's
entries come in bytewise order, so the Rust side sorts what it lists; an error is compared as an error."""
import os
from core import raw

BS = chr(92)
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..', '..', 'out', 'std', 'fsfix'))
FILES = {'a.nyn': b'fn main() {}\n', 'B.txt': b'Upper\r\nCase\n', 'bad.bin': b'ok\xff\xfe', 'empty': b'',
         os.path.join('sub', 'c.nyn'): 'caf\u00e9 \u2603\n'.encode('utf-8'), os.path.join('sub', 'deeper', 'd.txt'): b'd'}
for rel, data in FILES.items():
    p = os.path.join(ROOT, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, 'wb') as f:
        f.write(data)
os.makedirs(os.path.join(ROOT, 'emptydir'), exist_ok=True)


def nq(s):
    return '"' + s.replace(BS, BS + BS).replace('"', BS + '"') + '"'


def rq(s):
    return 'r#"' + s + '"#'


def P(s):
    return f'(PathBufMk {nq(s)})'


ASP = '(lam ((p PathBuf)) p)'
TARGETS = [ROOT, os.path.join(ROOT, 'a.nyn'), os.path.join(ROOT, 'B.txt'), os.path.join(ROOT, 'bad.bin'),
           os.path.join(ROOT, 'empty'), os.path.join(ROOT, 'sub'), os.path.join(ROOT, 'sub', 'c.nyn'),
           os.path.join(ROOT, 'missing'), os.path.join(ROOT, 'missing', 'x'), os.path.join(ROOT, 'emptydir'),
           ROOT + BS + 'sub' + BS + '.' + BS + 'c.nyn', ROOT + '/sub/deeper']
META_NM = ('(case ("{f}" {a} {p}) (Ok (m) (Some (T3 ("std::fs::Metadata::is_dir" m) ("std::fs::Metadata::is_file" m) '
           '(if ("std::fs::Metadata::is_dir" m) 0u64 ("std::fs::Metadata::len" m))))) (Err (e) (None)))')
META_RS = '{f}({p}).map(|m| (m.is_dir(), m.is_file(), if m.is_dir() {{ 0u64 }} else {{ m.len() }})).ok()'
for i, t in enumerate(TARGETS):
    rp = rq(t)
    raw(f'fs.read_to_string#{i}', f'(case ("std::fs::read_to_string" {ASP} {P(t)}) (Ok (s) (Some s)) (Err (e) (None)))',
        f'std::fs::read_to_string({rp}).ok()')
    raw(f'fs.read#{i}', f'(case ("std::fs::read" {ASP} {P(t)}) (Ok (s) (Some s)) (Err (e) (None)))', f'std::fs::read({rp}).ok()')
    raw(f'fs.metadata#{i}', META_NM.format(f='std::fs::metadata', a=ASP, p=P(t)), META_RS.format(f='std::fs::metadata', p=rp))
    raw(f'fs.symlink_metadata#{i}', META_NM.format(f='std::fs::symlink_metadata', a=ASP, p=P(t)),
        META_RS.format(f='std::fs::symlink_metadata', p=rp))
    for m in ['exists', 'is_file', 'is_dir']:
        raw(f'fs.{m}#{i}', f'("std::path::Path::{m}" {P(t)})', f'std::path::Path::new({rp}).{m}()')
    ent = ('(lam ((e DirEntry)) (T5 ("std::fs::DirEntry::file_name" e) (h.pb_str ("std::fs::DirEntry::path" e)) '
           '(case ("std::fs::DirEntry::file_type" e) (Ok (k) ("std::fs::FileType::is_dir" k)) (Err (x) false)) '
           '(case ("std::fs::DirEntry::file_type" e) (Ok (k) ("std::fs::FileType::is_file" k)) (Err (x) false)) '
           '(case ("std::fs::DirEntry::file_type" e) (Ok (k) ("std::fs::FileType::is_symlink" k)) (Err (x) false))))')
    raw(f'fs.read_dir#{i}',
        f'(case ("std::fs::read_dir" {ASP} {P(t)}) (Ok (it) (case (h.res_collect it (arr.empty DirEntry)) '
        f'(Ok (es) (Some (arr.map es {ent}))) (Err (x) (None)))) (Err (e) (None)))',
        f'std::fs::read_dir({rp}).ok().map(|d| {{ let mut v: Vec<(String, String, bool, bool, bool)> = d.map(|e| {{ '
        f'let e = e.unwrap(); let k = e.file_type().unwrap(); (e.file_name().into_string().unwrap(), '
        f'e.path().to_str().unwrap().to_string(), k.is_dir(), k.is_file(), k.is_symlink()) }}).collect(); v.sort(); v }})')
