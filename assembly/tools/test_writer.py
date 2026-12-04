import sys,subprocess,random,struct,os
import os; _H=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,_H)
from logk4 import *
sd=SD(os.path.join(_H,'..','src','sd','rev1.tsv'))
W=sys.argv[1] if len(sys.argv)>1 else '/tmp/t_w'
def run(rows):
    """rows: list of (t_since_2020, tzmin, tag, ctx, act) -> decoded rows, header, bytes, rc"""
    sc=b""
    for t,tz,tag,ctx,act in rows:
        sc+=struct.pack("<IhB",t,tz,len(tag))+tag+struct.pack("<H",len(ctx))+ctx+struct.pack("<H",len(act))+act
    path="/tmp/w.logk"
    open(path,"wb").close()
    with open(path,"r+b") as f3:
        r=subprocess.run([W],input=sc,stdout=subprocess.DEVNULL,pass_fds=(3,),stderr=subprocess.DEVNULL,
                         preexec_fn=lambda: os.dup2(f3.fileno(),3))
    b=open(path,"rb").read()
    return b,r.returncode
def expect(rows): return [(t+EPOCH,tz,tag,ctx,act) for t,tz,tag,ctx,act in rows]
bad=0;n=0
def check(name,rows,rc_ok=0):
    global bad,n
    n+=1
    b,rc=run(rows)
    if rc!=rc_ok: bad+=1; print("RC",name,rc); return b
    if rc_ok: return b
    got,corrupt,h=Dec(sd).decode(b)
    ok=(got==expect(rows) and not corrupt and h['count']==len(rows) and h['flags']&2 and h['t_first']==rows[0][0] and h['tz']==rows[0][1])
    ok=ok and h['t_last']==max(r[0] for r in rows)
    if not ok:
        bad+=1; print("FAIL",name,"corrupt",corrupt,h)
        for i,(g,e) in enumerate(zip(got,expect(rows))):
            if g!=e: print(" first diff row",i,g,e); break
        if len(got)!=len(rows): print(" row count",len(got),len(rows))
    return b
T=100000000
check("single",[(T,0,b"hyd",b"Gemini",b"hello")])
check("builtin ctx",[(T,0,b"none",b"",b"note"),(T+1,0,b"lk",b"commands",b"lkc"),(T+2,0,b"lk",b"lktags",b"x")])
check("bash derived/not",[(T,0,b"bash",b"git",b"git status"),(T,0,b"bash",b"git",b"git log"),(T,0,b"bash",b"other",b"git log"),(T,0,b"bash",b"",b""),(T,0,b"bash",b"ls",b"  ls -la")])
check("dt sizes",[(T,0,b"a",b"b",b"1"),(T,0,b"a",b"b",b"2"),(T+1,0,b"a",b"b",b"3"),(T+255,0,b"a",b"b",b"4"),(T+255+256,0,b"a",b"b",b"5"),(T+255+256+70000,0,b"a",b"b",b"6")])
check("clock backwards",[(T+500,0,b"a",b"b",b"1"),(T+100,0,b"a",b"b",b"2"),(T+101,0,b"a",b"b",b"3")])
check("tz change (DST) -> SYNC",[(T,420,b"a",b"b",b"1"),(T+10,420,b"a",b"b",b"2"),(T+20,480,b"a",b"b",b"3"),(T+30,480,b"a",b"b",b"4"),(T+40,-300,b"hyd",b"c",b"5")])
check("tz change then ctx reuse",[(T,0,b"hyd",b"x",b"1"),(T+5,60,b"hyd",b"x",b"2"),(T+6,60,b"hyd",b"x",b"3")])
long1=b"sudo nixos-rebuild switch --option extra-substituters \"https://nixos-cuda.org\""
check("repeated payload -> CA",[(T+i,0,b"hyd",b"Gemini 4 Hydrogen",long1) for i in range(6)])
check("short payload not interned",[(T+i,0,b"a",b"b",b"short one") for i in range(4)])
check("empty payload",[(T,0,b"a",b"b",b""),(T,0,b"a",b"b",b"")])
check("binary bytes",[(T,0,b"a",b"b",bytes(range(1,256))*3)])
check("max act 4096",[(T,0,b"a",b"b",b"~"*4096)])
check("act 4097 rejected",[(T,0,b"a",b"b",b"x"*4097)],rc_ok=3)
check("E too long rejected",[(T,0,b"a",b"c"*1023,b"x")],rc_ok=3)
check("E max ok",[(T,0,b"a",b"c"*1022,b"x")])
check("tag with 0x1f rejected",[(T,0,b"a\x1fb",b"c",b"x")],rc_ok=3)
check("non-ascii ctx",[(T,0,b"t",bytes(range(1,31))+bytes(range(32,127)),b"x")])
# table pressure: >1536 distinct long payloads and >1536 distinct contexts, each repeated
rows=[];t=T
for i in range(2000):
    rows.append((t,0,b"c%d"%i,b"ctx number %d"%i,b"unique payload text number %d for pressure"%i)); t+=1
for i in range(2000):
    rows.append((t,0,b"c%d"%i,b"ctx number %d"%i,b"unique payload text number %d for pressure"%i)); t+=1
check("table pressure 4000 rows",rows)
random.seed(3)
for k in range(40):
    rows=[];t=T+random.randrange(1000);tz=random.choice([0,420,-300])
    for _ in range(random.randrange(1,60)):
        t+=random.choice([0,0,1,2,300,100000]) if random.random()<.9 else -random.randrange(0,500)
        t=max(t,0)
        if random.random()<.1: tz=random.choice([0,420,-300,330])
        tag=random.choice([b"bash",b"hyd",b"lk",b"none",b"x"]); ctx=random.choice([b"",b"commands",b"lktags",b"git",b"Gemini 4 Hydrogen",b"z"*random.randrange(1,60)])
        act=random.choice([b"git status",b"ls",long1,b"git commit -m \"a long message that repeats\"",bytes(random.randrange(1,256) for _ in range(random.randrange(0,80)))])
        rows.append((t,tz,tag,ctx,act))
    check("random%d"%k,rows)
print("writer tests",n,"failures",bad)
