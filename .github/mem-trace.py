import re,sys,collections
n=int(sys.argv[2]); c=collections.Counter(); b=collections.Counter(); cur=None
def end():
    if cur:
        k=(cur[0],' < '.join(f for f in cur[2] if not f.startswith('GC_'))[:230]); c[k]+=1; b[k]+=cur[1]
for l in open(sys.argv[1],errors='replace'):
    m=re.match(r'A (\w+) (\d+)',l)
    if m: end(); cur=(m[1],int(m[2]),[]); continue
    m=re.match(r'#\d+\s+(?:0x[0-9a-f]+ in )?([\w.]+)',l)
    if m and cur: cur[2].append(m[1])
end()
print(f'allocations: {sum(c.values())/n:.1f}/request, {sum(b.values())/n:.0f} bytes/request ({n} requests)')
for k,v in b.most_common(12): print(f'  {v/n:8.0f} B {c[k]/n:6.2f}x {k[0]} < {k[1]}')
