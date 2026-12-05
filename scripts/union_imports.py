import sys,re
for p in sys.argv[1:]:
    lines=open(p,encoding='utf-8').read().splitlines()
    out=[]
    for l in lines:
        if l.startswith(('<<<<<<<','=======','>>>>>>>')): continue
        if l not in out: out.append(l)
    open(p,'w',encoding='utf-8',newline='\n').write('\n'.join(out)+'\n')
