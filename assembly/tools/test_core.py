import sys,subprocess,random,os
import os; _H=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,_H)
from logk4 import *
sd=SD(os.path.join(_H,'..','src','sd','rev1.tsv'))
B=sys.argv[1] if len(sys.argv)>1 else '/tmp/t_v4'
def run(cmd,data):
    return subprocess.run([B],input=cmd+data,capture_output=True).stdout
random.seed(7)
bad=0;n=0
def chk_h(d):
    global bad,n
    n+=1
    r=run(b'H',d)
    if len(r)!=8 or int.from_bytes(r,'little')!=h64(d): bad+=1; print("H FAIL",d[:40])
def chk_e(d):
    global bad,n
    n+=1
    r=run(b'E',d); e=encode_text(sd,d)
    if r!=e: bad+=1; print("E FAIL",d[:60],r.hex()[:80],e.hex()[:80])
for d in [b"",b"git status",b"sudo nixos-rebuild switch",b"lk\x1fcommands",b"\x00\xff"]: chk_h(d)
for _ in range(60): chk_h(bytes(random.randrange(256) for _ in range(random.randrange(0,300))))
words=[t for i,t in sd.text]
cases=[b"",b"a",b"ls",b"git status",b"git commit -m 'fix the bug'",b"sudo nixos-rebuild switch --option extra-substituters \"https://nixos-cuda.org\"",
 b"\xe2\x9f\xa8odd\xff bytes\x00\x1f",b"9999",b"Hello, World 123!"*40,b"~"*2047,("é"*300).encode()]
for c in cases: chk_e(c)
for _ in range(400):
    parts=[]
    for _ in range(random.randrange(0,14)):
        r=random.random()
        if r<.5: parts.append(random.choice(words))
        elif r<.8: parts.append(bytes(random.choice(b"abcdefghijklmnopqrstuvwxyz ETAOIN0123456789.,-_/:'()") for _ in range(random.randrange(1,90))))
        else: parts.append(bytes(random.randrange(256) for _ in range(random.randrange(1,30))))
    chk_e(b"".join(parts)[:4000])
for L in (35,36,37,72,73,300,1000):    # chunk-boundary stress: all-escape and mixed
    chk_e(b"9"*L); chk_e(b"\xff"*L); chk_e(b"z9"*L)
print("tests",n,"failures",bad)
