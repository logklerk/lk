#!/usr/bin/env python3
"""Reference implementation of LOGK v4 (independent oracle for the asm build)."""
import struct, os
M64=(1<<64)-1
def h64(b):
    h=0xcbf29ce484222325
    for x in b: h=((h^x)*0x100000001b3)&M64
    h^=h>>33; h=(h*0xff51afd7ed558ccd)&M64
    h^=h>>33; h=(h*0xc4ceb9fe1a85ec53)&M64
    h^=h>>33; return h
def ptr48(b): return h64(b)>>16
ALPHA=" etaoinshrdlcumwfgypbvkjxqz"+"ETAOINSHRDLCUMFPB"+"012345678"+".,-_/:'()"
assert len(ALPHA)==62 and len(set(ALPHA))==62
REV={c:i for i,c in enumerate(ALPHA.encode())}
EPOCH=1577836800
def pack6(data):
    acc=0;nb=0;out=bytearray()
    for c in data:
        if c in REV: acc|=REV[c]<<nb; nb+=6
        else: acc|=62<<nb; nb+=6; acc|=c<<nb; nb+=8
        while nb>=8: out.append(acc&0xFF); acc>>=8; nb-=8
    if nb: acc|=(0xFF<<nb); out.append(acc&0xFF)
    return bytes(out)
def unpack6(p):
    acc=0;nb=0;i=0;out=bytearray()
    while True:
        while nb<6 and i<len(p): acc|=p[i]<<nb; nb+=8; i+=1
        if nb<6: break
        c=acc&63; acc>>=6; nb-=6
        if c==63: break
        if c==62:
            while nb<8 and i<len(p): acc|=p[i]<<nb; nb+=8; i+=1
            if nb<8: break
            out.append(acc&0xFF); acc>>=8; nb-=8
        else: out.append(ALPHA.encode()[c])
    return bytes(out)
def leb(n):
    o=bytearray()
    while True:
        b=n&0x7F; n>>=7
        if n: o.append(b|0x80)
        else: o.append(b); return bytes(o)
def rleb(b,i):
    n=0;s=0
    while True:
        x=b[i]; i+=1; n|=(x&0x7F)<<s; s+=7
        if not x&0x80:
            if n>0xFFFFFFFF: raise ValueError("leb")
            return n,i
        if s>=35: raise ValueError("leb")
class SD:
    def __init__(s,path):
        s.ent={}
        for ln in open(path,"rb").read().split(b"\n"):
            if not ln: continue
            i,k,t=ln.split(b"\t",2); s.ent[int(i)]=(k.decode(),t)
        s.text=[(i,t) for i,(k,t) in s.ent.items() if k=="TEXT"]
        s.hash=h64(b"".join(t for i,(k,t) in sorted(s.ent.items())))
    def tok(s,i):
        if i<128: return bytes([i])
        if i<8320: v=i-128; return bytes([0xC0|(v>>8),v&0xFF])
        v=i-8320; return bytes([0xE0|(v>>16),(v>>8)&0xFF,v&0xFF])
    def minlen(s,i): return 2 if i<128 else (4 if i<8320 else 6)
def lit_chunks(data):
    out=bytearray();cur=bytearray();bits=0
    def flush():
        nonlocal cur,bits
        if cur:
            p=pack6(bytes(cur)); assert 1<=len(p)<=64
            out.append(0x80|(len(p)-1)); out.extend(p); cur=bytearray(); bits=0
    for c in data:
        cost=6 if c in REV else 14
        if bits+cost>512: flush()
        cur.append(c); bits+=cost
    flush(); return bytes(out)
def encode_text(sd,data):
    out=bytearray();p=0;ls=0;n=len(data)
    while p<n:
        best=None
        for i,t in sd.text:
            L=len(t)
            if L>=sd.minlen(i) and data.startswith(t,p):
                if best is None or L>best[0] or (L==best[0] and i<best[1]): best=(L,i)
        if best:
            out+=lit_chunks(data[ls:p]); out+=sd.tok(best[1]); p+=best[0]; ls=p
        else: p+=1
    out+=lit_chunks(data[ls:]); return bytes(out)
def firstword(a):
    i=0
    while i<len(a) and a[i] in b"\t\n\v\f\r ": i+=1
    j=i
    while j<len(a) and a[j] not in b"\t\n\v\f\r ": j+=1
    return a[i:j]
HDR_FLAG_CLEAN=2
def header(t_first,tz,flags=0,t_last=0,count=0,sd_rev=1):
    return b"LOGK"+bytes([4,0])+struct.pack("<HBBhIII",flags,sd_rev,1,tz,t_first,t_last,count)+b"\0"*8
# ---------- decoder ----------
class Dec:
    def __init__(s,sd): s.sd=sd; s.maxdepth=0
    def expand_tok(s,b,i,mode,defs):
        """returns (bytes,newi,ok). mode 'T' text or 'C' context"""
        c=b[i]
        if c<0x80: sid=c; n=1
        elif c<0xC0:
            n=1+((c&0x3F)+1)
            if i+n>len(b): return None
            return unpack6(b[i+1:i+n]),i+n
        elif c<0xE0:
            if i+2>len(b): return None
            sid=128+(((c&0x1F)<<8)|b[i+1]); n=2
        elif c<0xF0:
            if i+3>len(b): return None
            sid=8320+(((c&0x0F)<<16)|(b[i+1]<<8)|b[i+2]); n=3
        elif c==0xF0:
            if i+7>len(b): return None
            p=int.from_bytes(b[i+1:i+7],"little")
            e=defs.get(p)
            if e is None: return ("⟨undef:%012x⟩"%p).encode(),i+7
            if e=="AMB": return ("⟨ambiguous:%012x⟩"%p).encode(),i+7
            s.maxdepth=max(s.maxdepth,e[1]+1)
            return e[0],i+7
        else: return None
        ent=s.sd.ent.get(sid)
        if ent is None:
            return ("⟨sd:%d⟩"%sid).encode(),i+n
        k,t=ent
        if mode=='T' and k!="TEXT": raise ValueError("type")
        if mode=='C' and k!="CTX": raise ValueError("type")
        return t,i+n
    def decode(s,buf):
        """-> (rows list of (utc,tz,tag,ctx,act), corrupt flag, header dict)"""
        if buf[:4]!=b"LOGK" or buf[4]!=4: raise ValueError("hdr")
        flags,sdrev,halg,tz,tf,tl,cnt=struct.unpack("<HBBhIII",buf[6:24])
        htz=tz
        end=len(buf)
        if flags&4 and len(buf)>=32+12:
            fl=struct.unpack("<I",buf[-8:-4])[0]
            if buf[-4:]==b"LGKI" and 12<=fl<=len(buf)-32: end=len(buf)-fl
        i=32;t=tf;defs={};ctxtok=bytes([0]);rows=[];corrupt=False
        def ctxres(tok,act):
            if tok[0]==1: return b"bash",firstword(act)
            if tok[0]==0xF0:
                r=s.expand_tok(tok,0,'T',defs)[0]
            elif tok[0]>=0x80 and tok[0]<0xC0:
                r=s.expand_tok(tok,0,'T',defs)[0]
            else: r=s.expand_tok(tok,0,'C',defs)[0]
            if b"\x1f" not in r:
                if r.startswith("⟨".encode()): return b"?",r
                raise ValueError("ctxtype")
            a,_,c=r.partition(b"\x1f"); return a,c
        def toklen(b,j):
            c=b[j]
            if c<0x80: return 1
            if c<0xC0: return 2+(c&0x3F)
            if c<0xE0: return 2
            if c<0xF0: return 3
            if c==0xF0: return 7
            return 0
        try:
            while i<end:
                c=buf[i]; k=c>>6
                if k==0:
                    dt=(c>>4)&3; hasctx=(c>>3)&1; ln=c&7; i+=1
                    if dt==1: t+=buf[i]; i+=1
                    elif dt==2: v,i=rleb(buf,i); t+=v
                    elif dt==3: t=struct.unpack("<I",buf[i:i+4])[0]; i+=4
                    if hasctx:
                        n=toklen(buf,i)
                        if n==0 or i+n>end: raise ValueError("ctxtok")
                        ctxtok=bytes(buf[i:i+n]); i+=n
                    if ln==7: ln,i=rleb(buf,i)
                    if i+ln>end: raise ValueError("trunc")
                    pl=buf[i:i+ln]; i+=ln
                    act=bytearray();j=0
                    while j<len(pl):
                        n=toklen(pl,j)
                        if n==0 or j+n>len(pl): raise ValueError("pl")
                        r=s.expand_tok(pl,j,'T',defs); act+=r[0]; j=r[1]
                    act=bytes(act)
                    if len(act)>16384: raise ValueError("actmax")
                    tag,cx=ctxres(ctxtok,act)
                    rows.append((t+EPOCH,tz,tag,cx,act))
                elif k==1:
                    if c!=0x40: raise ValueError("def")
                    ln,i=rleb(buf,i+1)
                    if i+ln>end: raise ValueError("deftrunc")
                    body=buf[i:i+ln]; i+=ln
                    e=bytearray();j=0;s.maxdepth=0
                    while j<len(body):
                        n=toklen(body,j)
                        if n==0 or j+n>len(body): raise ValueError("body")
                        r=s.expand_tok(body,j,'T',defs); e+=r[0]; j=r[1]
                    if len(e)>4096 or s.maxdepth>16: raise ValueError("maxexp")
                    p=ptr48(bytes(e))
                    if p in defs and (defs[p]=="AMB" or defs[p][0]!=bytes(e)): defs[p]="AMB"
                    elif p not in defs: defs[p]=(bytes(e),s.maxdepth)
                elif k==2:
                    if c!=0x80: raise ValueError("sync")
                    t=struct.unpack("<I",buf[i+1:i+5])[0]; tz=struct.unpack("<h",buf[i+5:i+7])[0]; i+=7
                    n=toklen(buf,i)
                    if n==0 or i+n>end: raise ValueError("synctok")
                    ctxtok=bytes(buf[i:i+n]); i+=n
                else:
                    if c!=0xC0: raise ValueError("pad")
                    i+=1
        except (ValueError,IndexError,struct.error) as ex:
            corrupt=True
        return rows,corrupt,dict(flags=flags,sd_rev=sdrev,tz=htz,t_first=tf,t_last=tl,count=cnt)
