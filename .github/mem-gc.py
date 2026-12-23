import re,sys
s=open(sys.argv[1],errors='replace').read(); o=open(sys.argv[2]).read()
rps=float(re.search(r'rps (\d+)',o)[1])
a=[int(x) for x in re.findall(r'after (\d+) allocated bytes',s)]
print(f'GC: {len(a)} collections in 8 s, {sum(a)/(rps*8):.0f} bytes/request, {sum(a)/8e6:.1f} MB/s')
g=re.findall(r'(?:Grow|Grew|Expand|expand|heap size|Heap size|heapsize)[^\n]*',s)
print('last heap lines:',*g[-3:],sep='\n  ')
