"""Randomness checks for `lk lkcrypt stream` (the worst case: every frame encrypts the SAME 4 KiB plaintext).
Implements ent's statistics (entropy, chi-square, mean, Monte-Carlo pi, serial correlation) plus a
per-chunk chi-square p-value uniformity check, bit-frequency/runs tests and a byte-pair test.
dieharder is an external program: the exact command is printed at the end (it needs `apt install dieharder`)."""
import sys,os,subprocess,math,shutil
import numpy as np
from scipy import stats
LK=sys.argv[1]; MB=int(sys.argv[2]) if len(sys.argv)>2 else 32
H="/tmp/lk_ent_home"; shutil.rmtree(H,ignore_errors=True); os.makedirs(H+"/.config/logklerk"); os.makedirs(H+"/logs")
open(H+"/.config/logklerk/lk.conf","w").write('[settings]\nLK_DIR="$HOME/logs/"\nLK_BANNER="false"\n')
open(H+"/k","wb").write(b"entropy test passphrase")
need=MB<<20
p=subprocess.Popen([LK,"lkcrypt","stream","-k",H+"/k","-m","1024","-t","1"],stdout=subprocess.PIPE,env={**os.environ,"HOME":H})
buf=bytearray()
while len(buf)<need:
    c=p.stdout.read(min(1<<20,need-len(buf)))
    if not c: break
    buf+=c
p.kill(); p.wait()
d=np.frombuffer(bytes(buf[:need]),dtype=np.uint8); n=len(d); fails=0; CH=8<<20
def chk(name,ok,detail=""):
    global fails
    print(("PASS " if ok else "FAIL ")+name+("  "+detail if detail else ""))
    if not ok: fails+=1
chk("stream produced %d MiB"%MB,n==need)
# --- ent
cnt=np.bincount(d,minlength=256); pr=cnt/n
ent=-(pr[pr>0]*np.log2(pr[pr>0])).sum()
exp=n/256; chi=((cnt-exp)**2/exp).sum(); pchi=stats.chi2.sf(chi,255)
mean=d.mean()
x=d[:CH//6*6].reshape(-1,6).astype(np.float64); xs=x[:,:3]@[65536,256,1]; ys=x[:,3:]@[65536,256,1]
inside=((xs/16777215.0)**2+(ys/16777215.0)**2<=1).mean(); pi=4*inside
dd=d[:CH].astype(np.float64); sc=np.corrcoef(dd[:-1],dd[1:])[0,1]
print("ent-style: entropy=%.6f bits/byte  chi2=%.2f (p=%.4f)  mean=%.4f  pi=%.5f (err %.4f%%)  serial corr=%.6f"%(ent,chi,pchi,mean,pi,abs(pi-math.pi)/math.pi*100,sc))
chk("entropy > 7.9999 bits/byte",ent>7.9999)
chk("chi-square p in (0.001,0.999)",0.001<pchi<0.999,"p=%.4f"%pchi)
chk("mean within 127.5 +- 0.05",abs(mean-127.5)<0.05)
chk("Monte-Carlo pi error < 0.1%",abs(pi-math.pi)/math.pi<0.001)
chk("serial correlation |r| < 0.002 (5 sigma for 8 MiB)",abs(sc)<0.002)
# --- chi-square on independent 1 MiB chunks: p-values must look uniform (a single p can be unlucky)
chunk=1<<20; ps=[]
for i in range(n//chunk):
    c=np.bincount(d[i*chunk:(i+1)*chunk],minlength=256); e=chunk/256; ps.append(stats.chi2.sf(((c-e)**2/e).sum(),255))
ks=stats.kstest(ps,"uniform") if len(ps)>=8 else None
if ks is not None: chk("per-MiB chi-square p-values uniform (KS)",ks.pvalue>0.001,"KS p=%.4f over %d chunks"%(ks.pvalue,len(ps)))
chk("no chunk with chi-square p < 1e-4 or > 1-1e-4",all(1e-4<q<1-1e-4 for q in ps))
# --- bits (chunked so that 256 MiB+ fits in constant memory)
CH=8<<20; ones=0; runs=0; last=None
for i in range(0,n,CH):
    bb=np.unpackbits(d[i:i+CH]); ones+=int(bb.sum()); runs+=int(np.count_nonzero(bb[1:]!=bb[:-1]))+(0 if last is None else int(last!=bb[0])); last=bb[-1]
nb=n*8; z=(ones-nb/2)/math.sqrt(nb*0.25)
chk("monobit |z| < 4",abs(z)<4,"z=%.3f"%z)
runs+=1; pr1=ones/nb; er=2*nb*pr1*(1-pr1); sdv=2*math.sqrt(2*nb)*pr1*(1-pr1)
chk("runs test |z| < 4",abs((runs-er)/sdv)<4,"z=%.3f"%((runs-er)/sdv))
# --- every bit position unbiased, byte-pair chi-square (65536 cells)
pos=[float(np.mean(d[:CH]>>b&1)) for b in range(8)]
chk("each of the 8 bit positions within 0.5 +- 0.0005",all(abs(q-0.5)<0.0005 for q in pos))
pc=np.zeros(65536,dtype=np.int64)
for i in range(0,n-1,CH):
    seg=d[i:min(i+CH+1,n)]; pc+=np.bincount((seg[:-1].astype(np.int64)<<8)|seg[1:],minlength=65536)
e=pc.sum()/65536
pchi2=stats.chi2.sf(((pc-e)**2/e).sum(),65535); chk("byte-pair chi-square (65535 df)",0.001<pchi2<0.999,"p=%.4f"%pchi2)
# --- frames really are different although the plaintext is identical: no repeated 32-byte block anywhere
blk=d[:(n//32)*32].reshape(-1,32); h=set(map(bytes,blk[:200000])); chk("no repeated 32-byte block in the first 200k blocks",len(h)==200000)
print("\nTo run dieharder yourself (needs the dieharder package):\n  %s lkcrypt stream -k KEYFILE | dieharder -a -g 200"%LK)
print("  and:  %s lkcrypt stream -k KEYFILE | head -c 1G | ent"%LK)
print("entropy failures:",fails); sys.exit(1 if fails else 0)
