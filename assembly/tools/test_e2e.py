import sys,os,subprocess,glob,shutil,random
sys.path.insert(0,os.path.dirname(__file__))
from logk4 import *
LK=sys.argv[1]; sd=SD(os.path.join(os.path.dirname(__file__),'..','src','sd','rev1.tsv'))
H="/tmp/lk_e2e_home"; fails=0
def conf(ext="logk",ver="4"):
    os.makedirs(H+"/.config/logklerk",exist_ok=True)
    open(H+"/.config/logklerk/lk.conf","w").write('[settings]\nLK_DIR="$HOME/logs/"\nLK_DEFAULT_EXTENSION="%s"\nLK_LOGK_VERSION="%s"\nLK_BANNER="false"\n[taxonomy]\nhyd="Gemini 4 Hydrogen"\n'%(ext,ver))
def fresh(ext="logk",ver="4"):
    shutil.rmtree(H,ignore_errors=True); os.makedirs(H+"/logs"); conf(ext,ver)
def lk(args,inp=None,tz=None):
    env={**os.environ,"HOME":H}
    if tz: env["TZ"]=tz
    return subprocess.run([LK]+args,input=inp,capture_output=True,env=env)
def ok(name,cond):
    global fails
    print(("PASS " if cond else "FAIL ")+name)
    if not cond: fails+=1
# 1. 300 random rows round-trip through the real binary (+ non-default tz)
fresh(); random.seed(5)
words=["git status","the quick brown","héllo wörld ✓","https://example.com/a?b=c&d=e","sudo nixos-rebuild switch","\"quoted\" 'single'","x"*40,"9"*30]
exp=[]
for i in range(300):
    t=" ".join(random.choice(words) for _ in range(random.randrange(1,6)))
    if random.random()<.1: t=t*random.randrange(5,40)
    t=t[:1900].rstrip()          # lk itself trims trailing blanks from an input line
    if random.random()<.5 and i>5: t=exp[random.randrange(len(exp))]
    exp.append(t)
lk([],("\n".join("hyd "+t for t in exp)+"\n").encode(),tz="Asia/Jakarta")
fs=[f for f in glob.glob(H+"/logs/*.logk") if os.path.getsize(f)>1000]
rows,c,h=Dec(sd).decode(open(fs[0],"rb").read())
ok("300 rows round-trip",[r[4].decode() for r in rows]==exp and not c)
ok("header CLEAN/count/tz",h['flags']&2 and h['count']==300 and h['tz']==420)
# 2. lkc and lks read it back
out=lk(["lkc","all"]).stdout.decode()
ok("lkc reads v4",out.count("Gemini 4 Hydrogen")>=300)
ok("lks finds v4 rows",b"matches" in lk(["lks","newest","quick brown"]).stdout)
# 3. crash: SIGKILL leaves a readable, non-CLEAN file
fresh()
import time,signal
p=subprocess.Popen([LK],stdin=subprocess.PIPE,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,env={**os.environ,"HOME":H})
p.stdin.write(("".join("hyd row %d here\n"%i for i in range(70))).encode()); p.stdin.flush(); time.sleep(1.0)
p.send_signal(signal.SIGKILL); p.wait()
f=glob.glob(H+"/logs/*.logk")[0]; rows,c,h=Dec(sd).decode(open(f,"rb").read())
ok("crash: 70 rows decodable, not CLEAN, count<=rows",len(rows)==70 and not c and not (h['flags']&2) and h['count']<=70)
# 4. legacy and other formats unaffected
for ext,ver,magic in (("logk","2",b"LOGKLERK"),("csv","4",b"date,tags"),("md","4",b"- # [[")):
    fresh(ext,ver); lk([],b"hyd regression a\necho hi\nhyd regression b\n")
    f=glob.glob(H+"/logs/*."+ext)[0]
    ok("format %s v%s"%(ext,ver),open(f,"rb").read(16).startswith(magic) and lk(["lkc","all"]).stdout.count(b"regression")==2)
# 5. mixed folder
fresh("logk","2"); lk([],b"hyd mixed two\n"); time.sleep(1.1); conf("logk","4"); lk([],b"hyd mixed four\n")
o=lk(["lkc","all"]).stdout
ok("mixed v2+v4 folder",b"mixed two" in o and b"mixed four" in o)
# 6. version
v=lk(["--version"]).stdout.decode()
ok("--version has 0.3.0 + SD hash","0.3.0" in v and "%016x"%sd.hash in v)
# 7. corrupt v4 file: warning once, rows before damage still shown
fresh(); lk([],b"hyd good one\nhyd good two\n"); f=glob.glob(H+"/logs/*.logk")[0]
b=open(f,"rb").read(); open(f,"wb").write(b+b"\xf1\xf1\xf1")
r=lk(["lkc","all"]); ok("corrupt tail: rows kept + warning",b"good two" in r.stdout and b"rusak" in r.stderr)
# 8. future major version
open(f,"wb").write(b"LOGK\x05\x00"+b"\0"*40); r=lk(["lkc","all"]); ok("major 5 rejected with message",b"lebih baru" in r.stderr)
print("e2e failures:",fails); sys.exit(1 if fails else 0)
