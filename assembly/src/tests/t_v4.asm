        .intel_syntax noprefix
        .include "config/consts.inc"
        .globl _start
        .section .bss
        .balign 16
fd:         .skip 8
sess_mode:  .skip 8
logk_hdr:   .skip 64
tbuf:       .skip 4194304
obuf:       .skip 4194304
        .section .data
opos:       .quad 0
        .text
write_all:
        push rbx; push r12; push r13
        mov ebx, edi; mov r12, rsi; mov r13, rdx
1:      test r13,r13; jz 2f
        mov eax,1; mov edi,ebx; mov rsi,r12; mov rdx,r13; syscall
        test rax,rax; jle 3f
        add r12,rax; sub r13,rax; jmp 1b
2:      xor eax,eax; jmp 4f
3:      mov rax,-1
4:      pop r13; pop r12; pop rbx; ret
strlen:
        xor eax,eax
1:      cmp byte ptr [rdi+rax],0; je 2f; inc rax; jmp 1b
2:      ret
tz_offset:
        xor eax,eax
        ret
        .include "core/logk4.asm"
        .include "core/logk4w.asm"
        .text
# put_hex(rsi=ptr, rcx=len) -> appends hex to obuf
put_hex:
        lea rdi,[rip+obuf]; add rdi,[rip+opos]
        lea r8,[rip+v4_hexd]
1:      test rcx,rcx; jz 2f
        movzx eax, byte ptr [rsi]; inc rsi; dec rcx
        mov edx,eax; shr edx,4; mov dl,[r8+rdx]; mov [rdi],dl
        and eax,15; mov al,[r8+rax]; mov [rdi+1],al
        add rdi,2; jmp 1b
2:      lea rax,[rip+obuf]; sub rdi,rax; mov [rip+opos],rdi
        ret
put_ch:
        lea rdi,[rip+obuf]; add rdi,[rip+opos]; mov [rdi],al; inc qword ptr [rip+opos]; ret
cb:
        push rbx
        mov rbx, rdi
        lea rsi,[rbx]; mov ecx,8; call put_hex_be
        mov al,' '; call put_ch
        mov rsi,[rbx+8]; mov rcx,[rbx+16]; call put_hex
        mov al,' '; call put_ch
        mov rsi,[rbx+24]; mov rcx,[rbx+32]; call put_hex
        mov al,' '; call put_ch
        mov rsi,[rbx+40]; mov rcx,[rbx+48]; call put_hex
        mov al,10; call put_ch
        xor eax,eax
        pop rbx
        ret
put_hex_be:                      # 8 bytes at rsi printed most significant first
        mov rax,[rsi]; bswap rax
        sub rsp,8; mov [rsp],rax; mov rsi,rsp; mov ecx,8; call put_hex; add rsp,8
        ret
_start:
        xor r12d,r12d
1:      mov eax,0; xor edi,edi; lea rsi,[rip+tbuf]; add rsi,r12; mov edx,4000000; sub rdx,r12; syscall
        test rax,rax; jle 2f
        add r12,rax; jmp 1b
2:      cmp r12,1; jb 9f
        lea rbx,[rip+tbuf]
        movzx eax, byte ptr [rbx]
        lea rsi,[rbx+1]; lea rcx,[r12-1]
        cmp al,'E'; je enc
        cmp al,'H'; je hsh
        cmp al,'D'; je dec
        jmp 9f
enc:    lea rdi,[rip+obuf]; call v4_enc_text
        lea rcx,[rip+obuf]; sub rax,rcx; mov [rip+opos],rax; jmp out
hsh:    call v4_h64
        lea rdi,[rip+obuf]; mov [rdi],rax; mov qword ptr [rip+opos],8; jmp out
dec:    mov rdi,rsi; mov rsi,rcx; lea rdx,[rip+cb]
        call v4_walk
        mov r13d,eax
        mov al,'#'; call put_ch
        mov eax,r13d; and eax,0xff; mov [rip+tbuf],al; lea rsi,[rip+tbuf]; mov ecx,1; call put_hex
        mov eax,[rip+v4_flags]; mov [rip+tbuf],al; lea rsi,[rip+tbuf]; mov ecx,1; call put_hex
        mov al,10; call put_ch
out:    mov edi,1; lea rsi,[rip+obuf]; mov rdx,[rip+opos]; call write_all
9:      mov eax,60; xor edi,edi; syscall
==> /opt/src/tests/t_w.asm <==
        .intel_syntax noprefix
        .include "config/consts.inc"
        .globl _start
        .section .bss
        .balign 16
fd:         .skip 8
sess_mode:  .skip 8
logk_hdr:   .skip 64
tbuf:       .skip 1048576
tagb:       .skip 512
ctxb:       .skip 2048
        .text
write_all:
        push rbx; push r12; push r13
        mov ebx, edi; mov r12, rsi; mov r13, rdx
1:      test r13,r13; jz 2f
        mov eax,1; mov edi,ebx; mov rsi,r12; mov rdx,r13; syscall
        test rax,rax; jle 3f
        add r12,rax; sub r13,rax; jmp 1b
2:      xor eax,eax; jmp 4f
3:      mov rax,-1
4:      pop r13; pop r12; pop rbx; ret
strlen:
        xor eax,eax
1:      cmp byte ptr [rdi+rax],0; je 2f; inc rax; jmp 1b
2:      ret
tz_offset:
        xor eax,eax
        ret
        .include "core/logk4.asm"
        .include "core/logk4w.asm"
        .text
# stdin script: repeat { u32 t, i16 tz, u8 taglen, tag, u16 ctxlen, ctx, u16 actlen, act }; output goes to fd 3
_start:
        xor r12d,r12d
1:      xor eax,eax; xor edi,edi; lea rsi,[rip+tbuf]; add rsi,r12; mov edx,1000000; sub rdx,r12; syscall
        test rax,rax; jle 2f
        add r12,rax; jmp 1b
2:      lea rbx,[rip+tbuf]; lea r13,[rbx+r12]
        mov qword ptr [rip+fd],3
        mov qword ptr [rip+sess_mode],3
        xor r14d,r14d                       # header written flag
3:      lea rax,[rbx+8]; cmp rax,r13; ja 9f
        mov eax,[rbx]; mov [rip+v4_test_t],rax
        movsx rax, word ptr [rbx+4]; mov [rip+v4_test_tz],rax
        movzx ecx, byte ptr [rbx+6]; lea rsi,[rbx+7]
        lea rdi,[rip+tagb]; rep movsb; mov byte ptr [rdi],0
        movzx ecx, word ptr [rsi]; add rsi,2
        lea rdi,[rip+ctxb]; rep movsb; mov byte ptr [rdi],0
        movzx r15d, word ptr [rsi]; add rsi,2
        mov rbx,rsi                         # act ptr
        test r14d,r14d; jnz 4f
        mov edi,3; call v4_write_header
        mov r14d,1
4:      lea rdi,[rip+tagb]; lea rsi,[rip+ctxb]; mov rdx,rbx; mov rcx,r15
        call v4_emit_row
        test eax,eax; jnz 8f
        add rbx,r15
        jmp 3b
8:      mov edi,3; mov eax,60; syscall
9:      call v4_finish
        mov eax,60; xor edi,edi; syscall
==> /opt/tools/build.sh <==
#!/bin/sh
# Build lk-asm 0.2.0 (no Makefile in the bundle): regenerates the SD tables, assembles, links.
#   tools/build.sh [outdir]      -> outdir/lk (default ./build)
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-$here/build}
mkdir -p "$out"
python3 "$here/tools/gen_sd.py" "$here/src/sd/rev1.tsv" "$here/src/config/sd_rev1.inc"
cd "$here/src"
as -I . -o "$out/lk.o" main.asm
ld -o "$out/lk" "$out/lk.o"
# test harnesses (t_w is built with V4_TEST: injected clock, never part of the release binary)
as -I . -o "$out/t_v4.o" tests/t_v4.asm && ld -o "$out/t_v4" "$out/t_v4.o"
as --defsym V4_TEST=1 -I . -o "$out/t_w.o" tests/t_w.asm && ld -o "$out/t_w" "$out/t_w.o"
echo "built: $out/lk"
==> /opt/tools/fuzz_walk.py <==
import sys,os,subprocess,random,struct
sys.path.insert(0,os.path.dirname(__file__))
import test_walk as T      # reuses generator + comparator (runs its own suite first)
==> /opt/tools/gen_sd.py <==
#!/usr/bin/env python3
"""sd/rev1.tsv -> config/sd_rev1.inc (GNU as). Usage: gen_sd.py in.tsv out.inc"""
import sys
sys.path.insert(0,__file__.rsplit('/',1)[0])
from logk4 import SD, h64
sd=SD(sys.argv[1]); n=max(sd.ent)+1
rev=1
out=["# GENERATED by tools/gen_sd.py from sd/rev%d.tsv - do not edit"%rev,"        .section .rodata","        .balign 8",
"        .equ SD_REV,   %d"%rev,"        .equ SD_COUNT, %d"%n,"sd_hash:       .quad 0x%016x"%sd.hash,"sd_tab:"]
off=0;texts=[]
kindv={"TEXT":1,"CTX":2}
for i in range(n):
    if i in sd.ent:
        k,t=sd.ent[i]; kv=kindv[k]
        if i==1: kv=3
        out.append("        .long %d\n        .short %d\n        .byte %d,0"%(off,len(t),kv)); texts.append(t); off+=len(t)
    else:
        out.append("        .long 0\n        .short 0\n        .byte 0,0")
out.append("sd_text:")
blob=b"".join(texts)
for k in range(0,len(blob),24):
    out.append("        .byte "+",".join(str(x) for x in blob[k:k+24]))
out.append("        .byte 0")
# list of TEXT ids (ascending) for the encoder scan
tids=[i for i,(k,t) in sorted(sd.ent.items()) if k=="TEXT"]
out.append("        .equ SD_TEXTN, %d"%len(tids)); out.append("        .balign 4"); out.append("sd_textids:")
for k in range(0,len(tids),16): out.append("        .short "+",".join(str(x) for x in tids[k:k+16]))
from logk4 import ALPHA
out.append("v4_alpha:  .ascii \"%s\"" % ALPHA)
revt=[255]*256
for i,c in enumerate(ALPHA.encode()): revt[c]=i
out.append("v4_rev:")
for k in range(0,256,16): out.append("        .byte "+",".join(str(x) for x in revt[k:k+16]))
open(sys.argv[2],"w").write("\n".join(out)+"\n")
print("rev",1,"count",n,"text entries",len(tids),"hash %016x"%sd.hash)
==> /opt/tools/logk4.py <==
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

