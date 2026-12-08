"""Paths (WG-6519, models/88_path.nm): std's Windows path rules, against std itself on this machine.

Each case runs the model item on a path text and the Rust item on the same text; results are compared as text
(`to_str`), so the encoding of the path type itself is not part of the comparison."""
from core import raw

BS = chr(92)
PATHS = ['', 'a', 'a/b', 'a/b/', '/a', BS + 'a' + BS + 'b', 'C:', 'C:a', 'C:' + BS + 'a' + BS + 'b', 'c:/x/../y',
         './a', '.', '..', 'a/./b', 'a//b', 'a/.', BS * 2 + 'server' + BS + 'share' + BS + 'x',
         BS * 2 + 'server' + BS + 'share', BS * 2 + 'server', BS * 2 + '?' + BS + 'C:' + BS + 'a' + BS + '.' + BS + 'b',
         BS * 2 + '?' + BS + 'UNC' + BS + 'srv' + BS + 'sh' + BS + 'x', BS * 2 + '?' + BS + 'pictures' + BS + 'a',
         BS * 2 + '.' + BS + 'COM1' + BS + 'x', '//server/share/x', '//?/C:/x', 'a/b.txt', 'a/.bashrc', 'a/b.tar.gz',
         'a/b.', 'a/..', 'x.y/', 'C:' + BS, BS * 2 + '?' + BS + 'C:', BS * 2 + '?' + BS + 'c:a', 'src/main.nyn',
         'C:/dev/valley/world.nyn', 'a/b/../c.d/e']


def nq(s):
    return '"' + s.replace(BS, BS + BS).replace('"', BS + '"') + '"'


def rq(s):
    return 'r#"' + s + '"#'


def P(s):
    return f'(PathBufMk {nq(s)})'


ID = lambda m: 'std::path::Path::' + m
OPT_PB = '(case {} (None (None)) (Some (q) (Some (h.pb_str q))))'
RS_OPT = '.map(|q| q.to_str().unwrap().to_string())'
ASP = '(lam ((p PathBuf)) p)'
ASS = '(lam ((s str)) s)'

for i, s in enumerate(PATHS):
    rp = f'std::path::Path::new({rq(s)})'
    raw(f'path.parent#{i}', OPT_PB.format(f'("{ID("parent")}" {P(s)})'), f'{rp}.parent(){RS_OPT}')
    raw(f'path.ancestors#{i}', f'(arr.map (h.collect_vec ("{ID("ancestors")}" {P(s)})) h.pb_str)',
        f'{rp}.ancestors().map(|q| q.to_str().unwrap().to_string()).collect::<Vec<_>>()')
    raw(f'path.file_name#{i}', f'("{ID("file_name")}" {P(s)})', f'{rp}.file_name(){RS_OPT}')
    raw(f'path.file_stem#{i}', f'("{ID("file_stem")}" {P(s)})', f'{rp}.file_stem(){RS_OPT}')
    raw(f'path.extension#{i}', f'("{ID("extension")}" {P(s)})', f'{rp}.extension(){RS_OPT}')
    raw(f'path.is_absolute#{i}', f'("{ID("is_absolute")}" {P(s)})', f'{rp}.is_absolute()')
    for k, e in enumerate(['rs', '', 'tar.gz']):
        raw(f'path.with_extension#{i}.{k}', f'(h.pb_str ("{ID("with_extension")}" {ASS} {P(s)} {nq(e)}))',
            f'{rp}.with_extension({rq(e)}).to_str().unwrap().to_string()')
    raw(f'path.with_file_name#{i}', f'(h.pb_str ("{ID("with_file_name")}" {ASS} {P(s)} "n.txt"))',
        f'{rp}.with_file_name("n.txt").to_str().unwrap().to_string()')

PAIRS = [(a, b) for a in PATHS[::3] for b in PATHS[1::4]]
for i, (a, b) in enumerate(PAIRS):
    ra, rb = f'std::path::Path::new({rq(a)})', f'std::path::Path::new({rq(b)})'
    raw(f'path.join#{i}', f'(h.pb_str ("{ID("join")}" {ASP} {P(a)} {P(b)}))', f'{ra}.join({rb}).to_str().unwrap().to_string()')
    raw(f'path.starts_with#{i}', f'("{ID("starts_with")}" {ASP} {P(a)} {P(b)})', f'{ra}.starts_with({rb})')
    raw(f'path.strip_prefix#{i}', f'(case ("{ID("strip_prefix")}" {ASP} {P(a)} {P(b)}) (Ok (q) (Some (h.pb_str q))) (Err (e) (None)))',
        f'{ra}.strip_prefix({rb}).ok(){RS_OPT}')
    raw(f'path.eq#{i}', f'("<std::path::PathBuf as std::cmp::PartialEq>::eq" {P(a)} {P(b)})', f'{ra}.to_path_buf() == {rb}.to_path_buf()')
    raw(f'path.cmp#{i}', f'("rust.std.h.dict.Ord.cmp@rust.std.std::path::PathBuf[]" {P(a)} {P(b)})', f'{ra}.cmp({rb})')
    raw(f'path.push#{i}', f'(case ("std::path::PathBuf::push" {ASP} {P(a)} {P(b)}) (T2 (u q) (h.pb_str q)))',
        f'{{ let mut q = {ra}.to_path_buf(); q.push({rb}); q.to_str().unwrap().to_string() }}')
# order across similar paths, where the shortcut past common components applies
ORD = ['a/b', 'a/b/', 'a/./b', 'a//b', 'a/bc', 'a/b/c', 'ab', 'a.b', './a/b', 'a/B']
for i, a in enumerate(ORD):
    for j, b in enumerate(ORD):
        raw(f'path.cmp_near#{i}.{j}', f'("rust.std.h.dict.Ord.cmp@rust.std.std::path::PathBuf[]" {P(a)} {P(b)})',
            f'std::path::Path::new({rq(a)}).cmp(std::path::Path::new({rq(b)}))')
