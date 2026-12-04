import sys,subprocess,random,struct,datetime
import os; _H=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,_H)
from logk4 import *
sd=SD(os.path.join(_H,'..','src','sd','rev1.tsv'))
B=sys.argv[1] if len(sys.argv)>1 else '/tmp/t_v4'
random.seed(int(sys.argv[2]) if len(sys.argv)>2 else 11)
def civil_key(utc,tz):
    d=datetime.datetime(1970,1,1)+datetime.timedelta(seconds=utc+tz*60)
    return (d.year<<40)|(d.month<<32)|(d.day<<24)|(d.hour<<16)|(d.minute<<8)|d.second
def expected(buf):
    rows,corrupt,h=Dec(sd).decode(buf)
    out=b""
    for utc,tz,tag,cx,act in rows:
        out+=("%016x %s %s %s\n"%(civil_key(utc,tz),tag.hex(),cx.hex(),act.hex())).encode()
    return out,corrupt
def asm(buf):
    r=subprocess.run([B],input=b'D'+buf,capture_output=True).stdout
    body,_,tail=r.rpartition(b'#')
    rc=int(tail[:2],16); fl=int(tail[2:4],16)
    return body,rc,fl
def tokpl(text): return encode_text(sd,text)
def ca(p): return b"\xf0"+p.to_bytes(6,'little')
def defrec(text,body=None):
    b=tokpl(text) if body is None else body
    return b"\x40"+leb(len(b))+b
def rec(dt,ctxtok,payload,t_abs=None):
    mode=0;dtb=b""
    if dt is None: mode=3;dtb=struct.pack("<I",t_abs)
    elif dt==0: mode=0
    elif dt<256: mode=1;dtb=bytes([dt])
    else: mode=2;dtb=leb(dt)
    c=(mode<<4)|((1 if ctxtok is not None else 0)<<3)
    ln=len(payload)
    if ln<=6: c|=ln;lnb=b""
    else: c|=7;lnb=leb(ln)
    return bytes([c])+dtb+(ctxtok or b"")+lnb+payload
def sdtok(sid): return sd.tok(sid)
def gen(seed):
    r=random.Random(seed)
    tz=r.choice([0,420,-300,330,60,-720,840])
    t0=r.randrange(0,400000000)
    flags=0;extra=b""
    body=b""
    defs={}
    names=[b"hyd\x1fGemini 4 Hydrogen",b"proj\x1f"+b"x"*r.randrange(1,40),b"gg\x1fGoogling",b"claude\x1fClaude"]
    texts=[b"sudo nixos-rebuild switch --option extra-substituters \"https://x\"",b"git commit -m \"a long repeated commit message here\"",bytes(r.randrange(256) for _ in range(30))]
    t=t0;ctxcur=b"\x00"
    for _ in range(r.randrange(1,40)):
        k=r.random()
        if k<.08: body+=b"\xc0"
        elif k<.14:
            t=t+r.randrange(0,100000); tz=r.choice([0,420,-300,330]); 
            ct=r.choice([sdtok(0),sdtok(2),sdtok(3),sdtok(1)]); body+=b"\x80"+struct.pack("<I",t)+struct.pack("<h",tz)+ct; ctxcur=ct
        else:
            dtk=r.random()
            if dtk<.3: dt=0
            elif dtk<.6: dt=r.randrange(1,256)
            elif dtk<.85: dt=r.randrange(256,300000)
            else: dt=None
            if dt is None:
                tt=r.randrange(0,t0+500000); newt=tt
            else: newt=t+dt
            ctxtok=None
            if r.random()<.6:
                c=r.random()
                if c<.3: ctxtok=sdtok(r.choice([0,2,3,1]))
                else:
                    n=r.choice(names); p=ptr48(n)
                    if p not in defs: body+=defrec(n); defs[p]=n
                    ctxtok=ca(p)
                ctxcur=ctxtok
            pl=b""
            for _ in range(r.randrange(0,4)):
                z=r.random()
                if z<.4: pl+=tokpl(r.choice([b"ls",b"git status",b"hello world ",b"https://a.b/c",b"x",b"9"*7]))
                elif z<.6:
                    tx=r.choice(texts);p=ptr48(tx)
                    if p not in defs: body+=defrec(tx); defs[p]=tx
                    pl+=ca(p)
                elif z<.7: pl+=sdtok(r.choice([5000,9000,776,10,6]))   # unknown / reserved ids -> placeholders
                else: pl+=tokpl(bytes(r.randrange(256) for _ in range(r.randrange(1,20))))
            if ctxcur==sdtok(1) or (ctxtok and ctxtok==sdtok(1)): pass
            # derived bash needs ctx token 1 state; fine either way
            body+=rec(dt,ctxtok,pl,newt)
            t=newt
        # type-mismatch / bad stuff only occasionally as the last record
    n_rec=0
    if r.random()<.25 and not body.endswith(b""): pass
    hdr=header(t0,tz if False else r.choice([0,420,-300]),0)
    # header tz: first rows use header tz; our dec uses header tz at start
    return hdr,body
cases=0;bad=0
def check(name,buf):
    global cases,bad
    cases+=1
    e,ec=expected(buf)
    a,rc,fl=asm(buf)
    ac=bool(fl&1)
    if a!=e or ac!=ec or rc!=0:
        bad+=1; print("MISMATCH",name,"asm_corrupt",ac,"py_corrupt",ec,"rc",rc); 
        al=a.split(b"\n"); el=e.split(b"\n")
        for i in range(max(len(al),len(el))):
            x=al[i] if i<len(al) else None; y=el[i] if i<len(el) else None
            if x!=y: print(" row",i,"\n  asm",x,"\n  py ",y); break
for s in range(600):
    hdr,body=gen(s)
    check("gen%d"%s,hdr+body)
# explicit edge cases
H=header(1000,60)
check("empty",H)
check("pad only",H+b"\xc0\xc0\xc0")
check("reserved pad",H+b"\xc1")
check("reserved ctl 0x41",H+b"\x41")
check("reserved tok f1",H+bytes([0x01])+b"\xf1")
check("rec trunc",H+b"\x07")
check("derived bash",H+rec(0,sdtok(1),tokpl(b"  git status")))
check("derived bash empty",H+rec(0,sdtok(1),b""))
check("derived bash running",H+rec(0,sdtok(1),tokpl(b"ls -la"))+rec(3,None,tokpl(b"cd /tmp")))
check("sd ctx in payload (mismatch)",H+rec(0,None,sdtok(2)))
check("sd text in ctx (mismatch)",H+rec(0,sdtok(16),b""))
check("unknown ctx sd",H+rec(0,sdtok(5000),tokpl(b"x")))
check("undef CA payload",H+rec(0,None,ca(0x123456789abc)))
check("undef CA ctx",H+rec(0,ca(0xabcdef012345),b""))
check("lit as ctx",H+rec(0,b"\x80"+pack6(b"")[:0] if False else None,b"")[:0]+H[:0]) if False else None
# DEF chains / depth / ambiguity / expansion limits
a=b"aaaa bbbb cccc dddd"; pa=ptr48(a)
chain=H+defrec(a)
prev=a;pp=pa
for i in range(18):
    nxt=prev+b"x"; chain+=defrec(nxt,body=ca(pp)+tokpl(b"x")); prev=nxt; pp=ptr48(prev)
    check("chain%d"%i,chain+rec(0,None,ca(pp)))
big=b"y"*4096; check("maxexp ok",H+defrec(big)+rec(0,None,ca(ptr48(big))))
big=b"y"*4097; check("maxexp over",H+defrec(big)+rec(0,None,tokpl(b"z")))
check("def body ref later",H+defrec(b"q",body=ca(ptr48(b"zz")))+rec(0,None,tokpl(b"k")))
# ambiguous: forge by two DEFs same ptr is impossible; verify via different text same ptr? (skipped: 2^-48)
# footer handling
foot=struct.pack("<I",1)+struct.pack("<QI",32,1000)+struct.pack("<I",4+12+4+4)+b"LGKI"
f=header(1000,0,4)+rec(0,sdtok(0),tokpl(b"ls"))
check("footer",f+foot)
check("footer bad magic",f+foot[:-4]+b"XXXX")
check("footer len huge",f+foot[:-8]+struct.pack("<I",9999)+b"LGKI")
check("no flag footer bytes",header(1000,0,0)+rec(0,sdtok(0),tokpl(b"ls"))+foot)
# header checks
bad_hdr=bytearray(header(1000,0)); bad_hdr[9]=2
r=subprocess.run([B],input=b'D'+bytes(bad_hdr),capture_output=True).stdout; print("hash_alg=2 rc",r.rpartition(b'#')[2][:2])
r=subprocess.run([B],input=b'D'+b"LOGK\x03\x00"+b"\0"*30,capture_output=True).stdout; print("v3 magic rc",r.rpartition(b'#')[2][:2])
r=subprocess.run([B],input=b'D'+header(1000,0,0,0,0,sd_rev=9)+rec(0,None,tokpl(b"ls")),capture_output=True).stdout; print("sd_rev 9 flags",r.rpartition(b'#')[2][:4])
print("cases",cases,"mismatches",bad)
