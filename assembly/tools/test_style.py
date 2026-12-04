import sys,os,subprocess,glob,shutil,time,signal
sys.path.insert(0,os.path.dirname(__file__))
from logk4 import *
LK=sys.argv[1]; sd=SD(os.path.join(os.path.dirname(__file__),'..','src','sd','rev1.tsv'))
H="/tmp/lk_style_home"; fails=0
def conf(style,ext="logk",ver="4",extra=""):
    os.makedirs(H+"/.config/logklerk",exist_ok=True)
    open(H+"/.config/logklerk/lk.conf","w").write('[settings]\nLK_DIR="$HOME/logs/"\nLK_DEFAULT_EXTENSION="%s"\nLK_LOGK_VERSION="%s"\nLK_CREATION_STYLE="%s"\nLK_BANNER="false"\n%s[taxonomy]\nhyd="Gemini 4 Hydrogen"\n'%(ext,ver,style,extra))
def fresh(*a,**k):
    shutil.rmtree(H,ignore_errors=True); os.makedirs(H+"/logs"); conf(*a,**k)
def lk(args,inp=None):
    return subprocess.run([LK]+args,input=inp,capture_output=True,env={**os.environ,"HOME":H})
def ok(name,c):
    global fails
    print(("PASS " if c else "FAIL ")+name)
    if not c: fails+=1
def files(ext="logk"): return sorted(os.path.basename(f) for f in glob.glob(H+"/logs/*."+ext))
lt=time.localtime()
exp={"hourly":time.strftime("%Y%m%d%H",lt),"daily":time.strftime("%Y%m%d",lt),"monthly":time.strftime("%Y%m",lt),"yearly":time.strftime("%Y",lt),"unified":"unified"}
for st,nm in exp.items():
    for ext,ver in (("logk","4"),("logk","2"),("csv","4"),("md","4")):
        fresh(st,ext,ver)
        lk(["hyd","first row one"]); lk(["hyd","second row two"]); lk([],b"hyd third row three\nhyd fourth row four\n")
        fs=files(ext)
        ok("%s %s v%s -> single file %s.%s"%(st,ext,ver,nm,ext),fs==[nm+"."+ext])
        out=lk(["lkc","all"]).stdout
        ok("   all 4 rows readable",all(w in out for w in (b"first row one",b"second row two",b"third row three",b"fourth row four")))
        if ext=="logk" and ver=="4" and fs:
            rows,c,h=Dec(sd).decode(open(H+"/logs/"+fs[0],"rb").read())
            ok("   oracle: all rows decode, not corrupt, CLEAN, header count matches",len(rows)>=4 and not c and (h["flags"]&2) and h["count"]==len(rows) and any(r[4]==b"fourth row four" for r in rows))
# session style unchanged
fresh("session"); lk(["hyd","a"]); time.sleep(1.1); lk(["hyd","b"])
ok("session style: one file per run",len(files())==2)
# killed daily v4 session -> next session must not append behind a possibly torn frame
fresh("daily")
p=subprocess.Popen([LK],stdin=subprocess.PIPE,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,env={**os.environ,"HOME":H})
p.stdin.write(b"hyd killed one\nhyd killed two\n"); p.stdin.flush(); time.sleep(.8); p.send_signal(signal.SIGKILL); p.wait()
lk(["hyd","after kill"]); lk(["hyd","after kill 2"])
fs=files(); ok("kill: new _1 file, later runs append to it",fs==[exp["daily"]+".logk",exp["daily"]+"_1.logk"])
out=lk(["lkc","all"]).stdout; ok("kill: all rows readable",b"killed two" in out and b"after kill 2" in out)
# concurrent live writer holds the lock -> second session goes to _1
fresh("daily")
p=subprocess.Popen([LK],stdin=subprocess.PIPE,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,env={**os.environ,"HOME":H})
p.stdin.write(b"hyd live one\n"); p.stdin.flush(); time.sleep(.6)
lk(["hyd","concurrent"]); p.stdin.write(b"hyd live two\n"); p.stdin.close(); p.wait()
fs=files(); out=lk(["lkc","all"]).stdout
ok("concurrent: two files, nothing lost",len(fs)==2 and b"live two" in out and b"concurrent" in out and b"live one" in out)
print("style failures:",fails); sys.exit(1 if fails else 0)
