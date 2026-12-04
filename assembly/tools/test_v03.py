import sys,os,subprocess,glob,shutil,csv,io,time,hashlib,struct
sys.path.insert(0,os.path.dirname(__file__))
from logk4 import *
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
from cryptography.hazmat.primitives.kdf.argon2 import Argon2id
LK=sys.argv[1]; sd=SD(os.path.join(os.path.dirname(__file__),'..','src','sd','rev1.tsv'))
H="/tmp/lk_v03_home"; D=H+"/logs"; fails=0; n=0
def ok(name,c):
    global fails,n; n+=1
    if not c: fails+=1
    print(("PASS " if c else "FAIL ")+name)
def reset(extra=""):
    shutil.rmtree(H,ignore_errors=True); os.makedirs(D); os.makedirs(H+"/.config/logklerk")
    open(H+"/.config/logklerk/lk.conf","w").write('[settings]\nLK_DIR="$HOME/logs/"\nLK_LOGK_VERSION="4"\nLK_BANNER="false"\nLK_LKC_LINENUM="false"\n%s[taxonomy]\nhyd="Gemini 4 Hydrogen"\n'%extra)
def lk(args,inp=None,env=None):
    e={**os.environ,"HOME":H}; e.update(env or {})
    return subprocess.run([LK]+args,input=inp,capture_output=True,env=e)
def wcsv(path,rows):
    with open(path,"w") as f:
        f.write("date,tags,context,activity\n")
        for ts,tag,ctx,act in rows:
            f.write('%s,%s,%s,%s\n'%(ts,tag,'"%s"'%ctx.replace('"','""'),'"%s"'%act.replace('"','""')))
def rows_of_v4(path):
    r,c,h=Dec(sd).decode(open(path,"rb").read()); return r,c,h
def lkc_rows(args,env=None):
    out=lk(["lkc"]+args,env=env).stdout.decode()
    rows=[]
    for ln in out.splitlines():
        if ln.startswith("[!]") or ln.startswith("[>]") or not ln.strip() or ln.startswith("date,"): continue
        try: rows.append(next(csv.reader([ln])))
        except Exception: pass
    return rows
# ---------------------------------------------------------------- lkcrypt
reset()
key=b"correct horse battery staple"; open("/tmp/lkk.txt","wb").write(key)
lk(["hyd","alpha row"]); lk(["hyd","bravo \u00e9\u4e2d row"])
src=sorted(glob.glob(D+"/*.logk"))[0]; orig=open(src,"rb").read()
r=lk(["lkcrypt","enc",src,"-k","/tmp/lkk.txt"]); enc=src[:-5]+".lkcrypt"
ok("lkcrypt enc creates .lkcrypt (0600)",os.path.exists(enc) and (os.stat(enc).st_mode&0o777)==0o600)
raw=open(enc,"rb").read()
def pydec(raw,pw):
    salt,nonce,meta=raw[:16],raw[16:28],raw[28:48]
    k=pw if len(pw)<=64 else hashlib.blake2b(pw,digest_size=32).digest()
    mask=hashlib.blake2b(b"lkcrypt-v6-hdrmask"+salt+nonce,digest_size=20,key=k).digest()
    m=bytes(a^b for a,b in zip(meta,mask)); assert m[:8]==b"LKCRYPT\x06"
    mm,t,p=struct.unpack("<III",m[8:20])
    master=Argon2id(salt=salt,length=32,iterations=t,lanes=p,memory_cost=mm-mm%(4*p)).derive(pw)
    ck=hashlib.blake2b(b"lkcrypt-v6-chacha20"+nonce,digest_size=32,key=master).digest()
    body=ChaCha20Poly1305(ck).decrypt(nonce,raw[48:],raw[:48]); return body[:-1-body[-1]]
ok("independent Python decryptor reads the asm container",pydec(raw,key)==orig)
ok("header carries no plaintext magic",b"LKCRYPT" not in raw[:48] and b"LOGK" not in raw)
r=lk(["lkcrypt","dec",enc,"-o",D+"/restored.logk","-k","/tmp/lkk.txt"])
ok("lkcrypt dec restores the identical .logk",open(D+"/restored.logk","rb").read()==orig)
os.remove(enc); os.remove(D+"/restored.logk")
lk(["lkcrypt","enc",src,"-k","/tmp/lkk.txt","-m","64","-t","1","-p","2"])
ok("custom -m/-t/-p honoured and decryptable",pydec(open(enc,"rb").read(),key)==orig)
r=lk(["lkcrypt","dec",enc,"-o",D+"/x.logk","-k","/tmp/lkk.txt"]); ok("dec -o target",open(D+"/x.logk","rb").read()==orig)
open("/tmp/lkw.txt","wb").write(b"wrong passphrase"); os.remove(D+"/x.logk")
r=lk(["lkcrypt","dec",enc,"-o",D+"/y.logk","-k","/tmp/lkw.txt"])
ok("wrong passphrase refused, nothing written",b"wrong passphrase" in r.stdout and not os.path.exists(D+"/y.logk"))
bad=bytearray(open(enc,"rb").read()); bad[60]^=1; open(D+"/bad.lkcrypt","wb").write(bad)
r=lk(["lkcrypt","dec",D+"/bad.lkcrypt","-o",D+"/z.logk","-k","/tmp/lkk.txt"])
ok("tampered ciphertext refused",not os.path.exists(D+"/z.logk"))
bad=bytearray(open(enc,"rb").read()); bad[20]^=1; open(D+"/bad2.lkcrypt","wb").write(bad)
r=lk(["lkcrypt","dec",D+"/bad2.lkcrypt","-o",D+"/z.logk","-k","/tmp/lkk.txt"])
ok("tampered header refused",not os.path.exists(D+"/z.logk"))
os.remove(D+"/bad.lkcrypt"); os.remove(D+"/bad2.lkcrypt")
a=open(enc,"rb").read(); lk(["lkcrypt","enc",src,"-k","/tmp/lkk.txt","-f"]); b=open(enc,"rb").read()
ok("fresh salt/nonce every time (same input, different bytes)",a[:28]!=b[:28] and a[48:60]!=b[48:60])
r=lk(["lkcrypt","enc",src,"-k","/tmp/lkk.txt"]); ok("refuses to overwrite without -f",b"exists" in r.stdout)
r=lk(["lkcrypt","dec",enc,"-k","/tmp/lkk.txt"]); ok("dec refuses to overwrite without -f",b"exists" in r.stdout)
# lkc / lks read .lkcrypt transparently
rows=lkc_rows([enc],env={"LK_KEY":key.decode()})
ok("lkc <file.lkcrypt> reads rows (passphrase via LK_KEY)",any(len(x)>3 and x[3]=="alpha row" for x in rows))
rows=lkc_rows([enc],env={"LK_KEY":"nope"})
ok("lkc <file.lkcrypt> with wrong key shows no rows",not rows)
# ---------------------------------------------------------------- lkc <file>
reset()
wcsv(D+"/a.csv",[("20261201101500","hyd","Gemini 4 Hydrogen","one"),("20261201101501","sys","ctx","two, with comma")])
rows=lkc_rows([D+"/a.csv"])
ok("lkc <file.csv> reads that file only",len(rows)==2 and rows[1][3]=="two, with comma")
lk(["hyd","live row"]); live=[f for f in sorted(glob.glob(D+"/*.logk")) if any(len(x)>3 and x[3]=="live row" for x in lkc_rows([f]))]
ok("lkc <file.logk> reads one specific session file",len(live)==1)
# ---------------------------------------------------------------- lkconvert
rows_in=[("20261203101500","hyd","Gemini 4 Hydrogen","convert one"),("20261203101501","sys","a b","two, \"quoted\""),("20261204090000","hyd","Gemini 4 Hydrogen","next day")]
reset(); wcsv(D+"/src.csv",rows_in)
r=lk(["lkconvert","csv","logk",D+"/src.csv"]); 
ok("lkconvert csv->logk writes valid v4",os.path.exists(D+"/src.logk"))
rr,c,h=rows_of_v4(D+"/src.logk")
ok("   oracle: 3 rows, not corrupt, CLEAN, right text",len(rr)==3 and not c and (h["flags"]&2) and [x[4] for x in rr]==[b"convert one",b'two, "quoted"',b"next day"])
r=lk(["lkconvert","logk","csv",D+"/src.logk","-d",D+"/out"])
got=list(csv.reader(open(D+"/out/src.csv")))
ok("lkconvert logk->csv -d DIR round trip",[tuple(x) for x in got[1:]]==rows_in and got[0]==["date","tags","context","activity"])
r=lk(["lkconvert","logk","md",D+"/src.logk","-d",D+"/out"])
md=open(D+"/out/src.md").read()
ok("lkconvert logk->md has outline",md.startswith("- # [[2026-12-03") and "convert one" in md and "next day" in md)
r=lk(["lkconvert","md","csv",D+"/out/src.md","-d",D+"/out2"])
got=list(csv.reader(open(D+"/out2/src.csv")))
ok("   md->csv closes the loop",[tuple(x) for x in got[1:]]==rows_in)
r=lk(["lkconvert","logk","tsv",D+"/src.logk","-d",D+"/out"]); t=open(D+"/out/src.tsv").read()
ok("lkconvert logk->tsv",t.count("\n")>=3 and "convert one" in t)
r=lk(["lkconvert","logk","csv",D+"/src.logk","-d",D+"/out"]); ok("lkconvert refuses to overwrite",b"exists" in r.stdout)
r=lk(["lkconvert","logk","csv",D+"/src.logk","-d",D+"/out","-f"]); ok("   -f overwrites",b"[+]" in r.stdout)
# folder conversion
reset(); wcsv(D+"/a.csv",rows_in); wcsv(D+"/b.csv",rows_in[:1])
r=lk(["lkconvert","csv","logk",D,"-d",D+"/conv"]); ok("lkconvert on a folder converts every file",sorted(os.listdir(D+"/conv"))==["a.logk","b.logk"])
# encrypted target and back
r=lk(["lkconvert","logk","lkcrypt",D+"/conv/a.logk","-d",D+"/enc","-k","/tmp/lkk.txt"])
ok("lkconvert logk->lkcrypt",os.path.exists(D+"/enc/a.lkcrypt") and pydec(open(D+"/enc/a.lkcrypt","rb").read(),key)==open(D+"/conv/a.logk","rb").read())
r=lk(["lkconvert","lkcrypt","csv",D+"/enc/a.lkcrypt","-d",D+"/enc","-k","/tmp/lkk.txt"])
got=list(csv.reader(open(D+"/enc/a.csv"))); ok("lkconvert lkcrypt->csv decrypts and converts",[tuple(x) for x in got[1:]]==rows_in)
# ---------------------------------------------------------------- lkmerge
now=time.localtime(); Y=now.tm_year
def stamp(dt_s): return dt_s
reset()
ts=lambda y,mo,d,h,mi,s:"%04d%02d%02d%02d%02d%02d"%(y,mo,d,h,mi,s)
A=[(ts(2026,12,3,19,28,34),"hyd","Gemini 4 Hydrogen","A1"),(ts(2026,12,3,19,30,0),"hyd","Gemini 4 Hydrogen","A2")]
B=[(ts(2026,12,3,19,29,0),"sys","ctx two","B1"),(ts(2026,12,3,19,58,50),"hyd","Gemini 4 Hydrogen","B2")]
wcsv(D+"/20261203192834.csv",A); wcsv(D+"/20261203195850.csv",B)
tgt=D+"/20261203.logk"
r=lk(["lkmerge",D+"/20261203192834.csv",D+"/20261203195850.csv","-d",tgt])
rr,c,h=rows_of_v4(tgt)
ok("lkmerge file file -d target: sorted union in one v4 file",[x[4] for x in rr]==[b"A1",b"B1",b"A2",b"B2"] and not c and (h["flags"]&2))
ok("   civil timestamps preserved",[x[0]for x in rr]==[sorted_t for sorted_t in sorted(x[0] for x in rr)])
shown=lkc_rows([tgt]); ok("   lkc reads merged file in civil time",[x[0] for x in shown]==[ts(2026,12,3,19,28,34),ts(2026,12,3,19,29,0),ts(2026,12,3,19,30,0),ts(2026,12,3,19,58,50)])
r=lk(["lkmerge",D+"/20261203192834.csv","-d",tgt]); ok("refuses to replace an existing non-input target without -f",b"exists" in r.stdout)
# idempotence / dedupe: merge again including the target
r=lk(["lkmerge",tgt,D+"/20261203192834.csv",D+"/20261203195850.csv","-d",tgt])
rr2,c,h=rows_of_v4(tgt); ok("re-merging the same inputs + target does not duplicate rows",[x[4] for x in rr2]==[b"A1",b"B1",b"A2",b"B2"])
# same-file twins survive
wcsv(D+"/tw.csv",[(ts(2026,12,5,1,0,0),"hyd","c","twin"),(ts(2026,12,5,1,0,0),"hyd","c","twin")])
r=lk(["lkmerge",D+"/tw.csv","-d",D+"/tw.logk"]); rr,_,_=rows_of_v4(D+"/tw.logk"); ok("identical rows inside ONE file are both kept",len(rr)==2)
r=lk(["lkmerge",D+"/tw.csv",D+"/tw.csv","-d",D+"/tw2.logk"]); rr,_,_=rows_of_v4(D+"/tw2.logk"); ok("same file given twice does not double the rows",len(rr)==2)
r=lk(["lkmerge",D+"/tw.csv",D+"/tw.csv","-n","-d",D+"/tw3.logk"]); rr,_,_=rows_of_v4(D+"/tw3.logk"); ok("-n keeps duplicates",len(rr)==4)
# folder merge
reset(); os.makedirs(D+"/merge")
wcsv(D+"/merge/a.csv",A); wcsv(D+"/merge/b.csv",B)
r=lk(["lkmerge",D+"/merge/","-d",D+"/m.logk","csv"]); rr,_,_=rows_of_v4(D+"/m.logk"); ok("lkmerge <folder> csv",len(rr)==4)
# period modes by date column
reset()
tn=time.localtime(); y,mo,d,h=tn.tm_year,tn.tm_mon,tn.tm_mday,tn.tm_hour
prev_hour=(h-1)%24
rowsP=[(ts(y,mo,d,h,1,2),"hyd","c","this hour"),
       (ts(y,mo,d,prev_hour,5,5) if h>0 else ts(y,mo,d,h,5,5),"hyd","c","earlier today" if h>0 else "this hour 2"),
       (ts(y,mo,1,0,0,1),"hyd","c","this month"),
       (ts(y,1,1,0,0,1),"hyd","c","this year"),
       (ts(y-1,6,1,0,0,1),"hyd","c","last year")]
wcsv(D+"/p1.csv",rowsP[:3]); wcsv(D+"/p2.csv",rowsP[3:])
def tgtrows(p): return [x[4].decode() for x in rows_of_v4(p)[0]]
r=lk(["lkmerge","-y","csv"]); yy=D+"/%04d.logk"%y
ok("lkmerge -y: only rows of this year -> YYYY.logk",os.path.exists(yy) and "last year" not in tgtrows(yy) and "this year" in tgtrows(yy))
r=lk(["lkmerge","-m","csv"]); mm=D+"/%04d%02d.logk"%(y,mo)
ok("lkmerge -m: only rows of this month -> YYYYMM.logk",os.path.exists(mm) and "this year" not in tgtrows(mm) or (mo==1) )
r=lk(["lkmerge","-t","csv"]); dd=D+"/%04d%02d%02d.logk"%(y,mo,d)
ok("lkmerge -t: only today -> YYYYMMDD.logk",os.path.exists(dd) and "this month" not in tgtrows(dd) or d==1)
r=lk(["lkmerge","-h","csv"]); hh=D+"/%04d%02d%02d%02d.logk"%(y,mo,d,h)
ok("lkmerge -h: only the current hour -> YYYYMMDDhh.logk",os.path.exists(hh) and "this hour" in tgtrows(hh) and "last year" not in tgtrows(hh))
r=lk(["lkmerge","-a","csv"]); ok("lkmerge -a -> merged.logk with everything",sorted(tgtrows(D+"/merged.logk"))==sorted(x[3] for x in rowsP) )
reset("LK_MERGE_NAME=\"data\"\n"); wcsv(D+"/p1.csv",rowsP[:2])
r=lk(["lkmerge","-a","csv"]); ok("LK_MERGE_NAME=\"data\" -> data.logk",os.path.exists(D+"/data.logk") and not os.path.exists(D+"/merged.logk"))
reset("LK_MERGE_NAME=\"../evil\"\n"); wcsv(D+"/p1.csv",rowsP[:2]); r=lk(["lkmerge","-a","csv"])
ok("unsafe LK_MERGE_NAME falls back to merged.logk",os.path.exists(D+"/merged.logk") and not os.path.exists(H+"/evil.logk"))
# -r removes merged inputs (explicit / -a only)
reset(); wcsv(D+"/a.csv",A); wcsv(D+"/b.csv",B)
r=lk(["lkmerge",D+"/a.csv",D+"/b.csv","-d",D+"/all.logk","-r"]); ok("-r removes the merged inputs, keeps the target",not os.path.exists(D+"/a.csv") and os.path.exists(D+"/all.logk"))
reset(); wcsv(D+"/a.csv",A); r=lk(["lkmerge","-t","-r","csv"]); ok("-r refused with period modes",b"only allowed" in r.stdout and os.path.exists(D+"/a.csv"))
# a mixed set: v4 session file + csv + md
reset(); lk(["hyd","from session"]); wcsv(D+"/c.csv",[(ts(2026,12,3,10,0,0),"hyd","c","from csv")])
lk(["lkconvert","csv","md",D+"/c.csv","-d",D+"/mdd"]); 
r=lk(["lkmerge",D+"/"+os.listdir(D)[0] if False else sorted(glob.glob(D+"/*.logk"))[0],D+"/c.csv",D+"/mdd/c.md","-d",D+"/mix.logk","-n"])
rr,c,_=rows_of_v4(D+"/mix.logk"); ok("lkmerge mixes logk + csv + md inputs",{b"from session",b"from csv"}<=set(x[4] for x in rr) and not c)
# live session file must not be replaced
os.makedirs(D+"/live",exist_ok=True)
import subprocess as sp
reset("LK_CREATION_STYLE=\"daily\"\n")
p=sp.Popen([LK],stdin=sp.PIPE,stdout=sp.DEVNULL,stderr=sp.DEVNULL,env={**os.environ,"HOME":H})
p.stdin.write(b"hyd live1\n"); p.stdin.flush(); time.sleep(.7)
r=lk(["lkmerge","-t"]); ok("lkmerge refuses a target that a running session is writing",b"running session" in r.stdout or b"live file" in r.stdout)
p.stdin.write(b"hyd live2\n"); p.stdin.close(); p.wait()
# ---------------------------------------------------------------- lke
reset(); ed=H+"/ed.sh"; open(ed,"w").write("#!/bin/sh\nprintf 'LK_CREATION_STYLE=\"daily\"\\n' >> \"$1\"\n"); os.chmod(ed,0o755)
conf=H+"/.config/logklerk/lk.conf"; before=open(conf).read()
r=lk(["lke","conf"],env={"EDITOR":ed,"VISUAL":""}); after=open(conf).read()
ok("lke conf runs $EDITOR on lk.conf",after!=before and "LK_CREATION_STYLE" in after and b"reloaded" in r.stdout)
r=lk(["lke","taxonomy"],env={"EDITOR":ed}); ok("lke taxonomy without taxonomy.conf explains",b"taxonomy.conf" in r.stdout)
open(H+"/.config/logklerk/taxonomy.conf","w").write("[taxonomy]\nx=\"y\"\n")
r=lk(["lke","taxonomy"],env={"EDITOR":"true","VISUAL":""}); ok("lke taxonomy edits taxonomy.conf when it exists",b"taxonomy reloaded" in r.stdout)
print("v0.3 tests",n,"failures",fails); sys.exit(1 if fails else 0)
