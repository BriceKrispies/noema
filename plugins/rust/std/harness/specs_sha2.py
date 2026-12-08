"""block_buffer 0.10.4 and sha2 0.10.9 (WG-6519): the two model items, against the crates themselves.

`split_blocks` is private to block_buffer; it is observed through `BlockBuffer::digest_blocks` on an empty buffer, which
hands the closure exactly the blocks `split_blocks` gives and keeps exactly its tail.  `compress256` is sha2's own
(feature `compress`), which on this machine may run the SHA-extension backend."""
import random
from core import raw

rng = random.Random(20261208)
SPLIT = 'block_buffer::sealed::{impl#0}::split_blocks'
COMP = 'sha2::sha256::compress256'


def nm_u8s(bs):
    return '(arr.lit u8 ' + ' '.join(f'{b}u8' for b in bs) + ')'


def rs_u8s(bs):
    return '[' + ', '.join(f'{b}u8' for b in bs) + ']'


for n in [4, 16, 64]:
    for i, ln in enumerate([0, 1, n - 1, n, n + 1, 2 * n, 3 * n - 1, 3 * n + 5, 7]):
        data = [rng.randrange(256) for _ in range(ln)]
        rs = (f'{{ let mut bb = block_buffer::BlockBuffer::<generic_array::typenum::U{n}, block_buffer::Eager>::default(); '
              f'let mut out: Vec<Vec<u8>> = Vec::new(); let d: Vec<u8> = vec!{rs_u8s(data)}; '
              f'bb.digest_blocks(&d, |bs| for b in bs {{ out.push(b.to_vec()) }}); (out, bb.get_data().to_vec()) }}')
        raw(f'sha2.split_blocks@{n}#{i}', f'("{SPLIT}" {n}u64 {nm_u8s(data)})', rs)

for i in range(40):
    st = [rng.randrange(2 ** 32) for _ in range(8)]
    k = i % 4
    blocks = [[rng.randrange(256) for _ in range(64)] for _ in range(k)]
    nm = (f'("{COMP}" (arr.lit u32 ' + ' '.join(f'{x}u32' for x in st) + ') (arr.lit (array u8) ' +
          ' '.join(nm_u8s(b) for b in blocks) + '))')
    if k == 0:
        nm = f'("{COMP}" (arr.lit u32 ' + ' '.join(f'{x}u32' for x in st) + ') (arr.empty (array u8)))'
    rs = ('{ let mut st: [u32; 8] = [' + ', '.join(f'{x}u32' for x in st) + ']; '
          'let bs: Vec<generic_array::GenericArray<u8, generic_array::typenum::U64>> = vec![' +
          ', '.join(f'generic_array::GenericArray::clone_from_slice(&{rs_u8s(b)})' for b in blocks) + ']; '
          'sha2::compress256(&mut st, &bs); ((), st.to_vec()) }')
    raw(f'sha2.compress256#{i}', nm, rs)
