import sys,os,subprocess,hashlib,struct,random
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
from cryptography.hazmat.primitives.kdf.argon2 import Argon2id
T=sys.argv[1]; fails=0; n=0
def run(b): return subprocess.run([T],input=b,capture_output=True).stdout
def ck(name,c):
    global fails,n; n+=1
    if not c: fails+=1; print("FAIL",name)
random.seed(1)
# blake2b: sizes around block boundaries, keyed and unkeyed, many outlens
for ln in list(range(0,300))+[1023,1024,1025,4096]:
    d=os.urandom(ln)
    for ol,kl in ((64,0),(32,0),(20,0),(1,0),(64,32),(20,64),(32,1)):
        k=os.urandom(kl)
        ck("b2b %d %d %d"%(ln,ol,kl), run(bytes([1,ol,kl])+k+d)==hashlib.blake2b(d,digest_size=ol,key=k).digest())
# chacha20-poly1305 vs library
for i in range(400):
    key=os.urandom(32); nonce=os.urandom(12); aad=os.urandom(random.choice([0,1,15,16,17,48,100])); pt=os.urandom(random.choice([0,1,15,16,17,63,64,65,127,128,129,500,4096]))
    exp=ChaCha20Poly1305(key).encrypt(nonce,pt,aad)
    req=bytes([2])+key+nonce+struct.pack("<I",len(aad))+aad+pt
    ck("aead enc %d"%i, run(req)==exp)
    out=run(bytes([3])+key+nonce+struct.pack("<I",len(aad))+aad+exp)
    ck("aead dec %d"%i, out==b"\x01"+pt)
    bad=bytearray(exp); bad[random.randrange(len(bad))]^=1<<random.randrange(8)
    ck("aead tamper %d"%i, run(bytes([3])+key+nonce+struct.pack("<I",len(aad))+aad+bytes(bad))==b"\x00")
# poly1305 edge: all-0xff messages exercise the carry/final reduction
for ln in (16,32,64,1000):
    key=b"\xff"*32; nonce=b"\xff"*12; pt=b"\xff"*ln
    ck("aead ff %d"%ln, run(bytes([2])+key+nonce+struct.pack("<I",0)+pt)==ChaCha20Poly1305(key).encrypt(nonce,pt,b""))
# argon2id vs library (no secret/ad, as lkcrypt uses it)
cases=[(8,1,1),(64,1,1),(64,3,1),(32,2,2),(64,3,4),(256,2,3),(128,1,8),(16384,3,1),(4096,1,1),(50,2,3),(1000,2,5)]
for m,t,p in cases:
    for pwl,sl in ((8,16),(0,16),(33,16),(100,16),(1,8)):
        pw=os.urandom(pwl); salt=os.urandom(sl)
        # library requires m>=8p; lkcrypt rounds m down to a multiple of 4p, so only compare when equal
        mp=max(m,8*p); mp-=mp%(4*p)
        exp=Argon2id(salt=salt,length=32,iterations=t,lanes=p,memory_cost=mp).derive(pw)
        got=run(bytes([4])+struct.pack("<IIII",m,t,p,len(pw))+pw+struct.pack("<I",len(salt))+salt)
        ck("argon2id m=%d t=%d p=%d pw=%d"%(m,t,p,pwl), got==exp)
print("crypto tests",n,"failures",fails); sys.exit(1 if fails else 0)
