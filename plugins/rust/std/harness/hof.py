"""Lists the models with an arrow-typed parameter: the candidates for a heap-threading variant."""
import glob
import sys
from sx import read_all, show

here = sys.argv[1] if len(sys.argv) > 1 else '.'
cnt = 0
tot = 0
for f in sorted(glob.glob(here + '/models/*.nm')):
    for form in read_all(open(f, encoding='utf-8').read()):
        if isinstance(form, list) and form and form[0] == 'def':
            tot += 1
            ty = None
            for x in form:
                if isinstance(x, list) and x and x[0] == '->':
                    ty = x
                    break
            if ty is None:
                continue
            args = ty[1:-1]
            ar = [a for a in args if isinstance(a, list) and a and a[0] == '->']
            if ar:
                cnt += 1
                lam = form[-1]
                names = lam[1] if isinstance(lam, list) and len(lam) > 1 and lam[0] == 'lam' else []
                print(f.split('/')[-1][:2], str(form[1])[:70].replace('"', ''), '|',
                      ' '.join(('F' if isinstance(a, list) and a[0] == '->' else '.') for a in args), '|',
                      ' '.join(n if isinstance(n, str) else n[0] for n in names))
print(cnt, tot)
