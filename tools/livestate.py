#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""liveState.function and wordVectors.function in Python, standard library only (also the check that their texts are complete).

    python3 tools/livestate.py                    compare liveState's examples
    python3 tools/livestate.py model.gguf         compare those of wordVectors too (Gemma 3 1B)
    python3 tools/livestate.py --answer < cases   answer lines written like liveState.input
"""
import re,json,math,struct,base64,sys
from pathlib import Path
F=str(Path(__file__).resolve().parent.parent/"functions")+"/"
txt=open(F+"liveState.function/liveState.functionality",encoding="utf8").read()
def fold(s):
    s=re.sub("[A-Z]",lambda m:m[0].lower(),s.strip()); s=re.sub("[\u064b-\u0652\u0670\u0640\u200c\u200e\u200f]","",s)
    for a,b in [("يى","ی"),("ك","ک"),("ةۀ","ه"),("أإآ","ا"),("ؤ","و"),("ئ","ی"),("àáâä","a"),("èéêë","e"),("ìíîï","i"),("òóôö","o"),("ùúûü","u")]:
        for c in a:s=s.replace(c,b)
    s=re.sub("[،؛؟«»….,;:!?\"'()\\[\\]\\-]"," ",s); return re.sub(r"[ \t\n\r\f\v]+"," ",s).strip()
S={m[1]:{fold(w) for w in m[3].split()} for m in re.finditer(r"^\| ([A-Z]+) \| ([^|]*) \| ([^|]*) \|$",txt,re.M)}
UNDO={fold(x) for x in["undo","undo that","برگردون","برگردان","اینو برگردون","آخری رو برگردون","تغییر آخر رو برگردون"]}
NUM={}
for i,r in enumerate("یک یه one a;دو two;سه three;چهار چار four;پنج five;شش شیش six;هفت seven;هشت eight;نه nine;ده ten".split(";"),1):
    for w in r.split():NUM[w]=i
def num(w):
    if w in NUM:return NUM[w]
    d=w.translate({ord(c):str(i%10) for i,c in enumerate("۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩")}); return int(d) if re.fullmatch("[0-9]+",d) and int(d)>0 else None
def tokens(t):
    o=[]
    for p in t.split():
        n=fold(p)
        if not n:continue
        if " " in n:o+=[(x,x) for x in n.split()];continue
        w=re.sub("[،؛؟«»…]","",p.strip(".,;:!?\"'()[]")); o.append((w or n,n))
    return o
def strip(t):
    f=S["HELPER"]|S["OBJ"]|S["THAT"]|S["JOIN"];t=list(t)
    while t and t[0][1] in f:t.pop(0)
    while t and t[-1][1] in f:t.pop()
    return t
def first(t,k,a=0): return next((i for i in range(a,len(t)) if t[i][1] in S[k]),None)
def parse(t):
    while len(t)>1 and t[0][1] in S["LEAD"]:t=t[1:]
    n=[x[1] for x in t]; at=lambda i:n[i] if 0<=i<len(n) else None
    if " ".join(n) in UNDO:return dict(op="undo")
    ref=None
    for i in range(len(n)):
        if n[i] not in S["WORD"]:continue
        c=num(n[i-1]) if i else None; a=i-1 if c else i; b=i; af,bf=at(i+1),at(a-1); r=None
        if af in S["LAST"]:r=(a,b+1,True,c)
        elif at(i-1) in S["LAST"]:r=(i-1,b,True,1)
        elif bf in S["LAST"]:r=(a-1,b,True,c)
        elif af in S["BACK"]:r=(a,b+1,False,c)
        elif bf in S["BACK"]:r=(a-1,b,False,c)
        elif af in S["GO"] and at(i+2) in S["BACK"]:r=(a,b+2,False,c)
        elif c and af in S["RETURN"]:r=(a,b+1,False,c)
        elif c and bf in S["RETURN"]:r=(a,b,False,c)
        if r:
            a,b,wh,c=r
            if at(a-1) in S["GO"] or at(a-1)=="the":a-=1
            ref=(a,b,wh,c or 1);break
    if ref and ref[0]<=1:
        a,b,wh,c=ref; rest=t[:a]+t[b+1:]; base=dict(back=c,whole=wh)
        v=first(rest,"REPLACE")
        if v is not None:
            w=first(rest,"WITH")
            if w is None:return None
            x=strip([rest[i] for i in range(w+1,len(rest)) if i!=v]); return dict(base,op="replace",new=x) if x else None
        v=first(rest,"SAY")
        if v is not None:
            x=strip(rest[v+1:]);return dict(base,op="replace",new=x) if x else None
        if first(rest,"DELETE") is not None:return dict(base,op="delete")
        v=first(rest,"RUN")
        if v is not None:return dict(base,op="run",target=strip(rest[:v]+rest[v+1:]) or None)
        return None
    if n[:2]==["به",fold("جای")] or n[:2]==["instead","of"]:
        v=first(t,"SAY"); return dict(op="replace",target=strip(t[2:v]),new=strip(t[v+1:])) if v is not None and 3<=v<len(t)-1 else None
    end=lambda v:v==len(t)-1 or (v==len(t)-2 and n[-1] in S["HELPER"])
    v=first(t,"REPLACE")
    if v==0:
        w=first(t,"WITH",2)
        if w is not None and w<len(t)-1:return dict(op="replace",target=strip(t[1:w]),new=strip(t[w+1:]))
    elif v is not None and v>=4 and end(v):
        o=first(t,"OBJ")
        if o and at(o+1) in S["WITH"] and v>o+2:return dict(op="replace",target=t[:o],new=t[o+2:v])
    v=first(t,"DELETE")
    if v==0 and len(t)>1:return dict(op="delete",target=strip(t[1:]))
    if v is not None and v>=2 and end(v) and n[v-1] in S["OBJ"]:return dict(op="delete",target=t[:v-1])
fl=lambda x:math.floor(x+.5)
def spelling(n):
    c=["^",*n,"$"];v=[0]*51
    for k in(2,3):
        for i in range(len(c)-k+1):
            h=5381
            for b in "".join(c[i:i+k]).encode():h=(h*33+b)%2**32
            h=(h*69069+1)%2**32; v[h//65536%51]+=1 if h%65536>=32768 else -1
    if not any(v):v[0]=1
    l=math.sqrt(sum(x*x for x in v)); return [fl(x/l*1000) for x in v]
class Live:
    def __init__(s):s.fr=[];s.k=0;s.st=[]
    def seek(s,k):
        k=max(0,min(k,len(s.fr)))
        while s.k<k:f=s.fr[s.k];s.st[f["at"]:f["at"]+len(f["old"])]=f["new"];s.k+=1
        while s.k>k:s.k-=1;f=s.fr[s.k];s.st[f["at"]:f["at"]+len(f["new"])]=f["old"]
        return s.text()
    def text(s):return " ".join(w for w,_ in s.st)
    def push(s,**f):
        s.seek(len(s.fr)); f={"at":len(s.st),"old":[],"new":[],**f,"phi":len(s.fr)+1}; s.fr.append(f);s.seek(f["phi"]);return s.show(f)
    def show(s,f):return {**f,"old":[w for w,_ in f["old"]],"new":[w for w,_ in f["new"]]}
    def undo(s,say=""):
        done=set()
        for f in reversed(s.fr):
            if f["kind"]=="undo" and f.get("of"):done.add(f["of"])
            elif (f["old"] or f["new"]) and f["phi"] not in done:return s.push(kind="undo",of=f["phi"],at=f["at"],old=f["new"],new=f["old"],say=say)
        return s.push(kind="note",note="nothingToUndo",say=say)
    def where(s,t,l):
        n=[x[1] for x in l];t=[x[1] for x in t]
        return next((i for i in range(len(n)-len(t),-1,-1) if t and n[i:i+len(t)]==t),None)
    def hear(s,say):
        s.seek(len(s.fr));t=tokens(say)
        if not t:return []
        for i in range(len(t)):
            if i and t[i][1] not in S["MARK"]:continue
            q=parse(t[i:])
            if q and q.get("target") is not None and q["op"]!="run" and s.where(q["target"],s.st) is None and s.where(q["target"],t[:i]) is None:q=None
            if q:
                out=[s.push(kind="add",new=t[:i],say=say)] if i else []
                return out+[s.do(q,say)]
        return [s.push(kind="add",new=t,say=say)]
    def do(s,q,say):
        if q["op"]=="undo":return s.undo(say)
        if "back" in q:
            if q["back"]>len(s.st):return s.push(kind="note",note="tooFarBack",say=say)
            at=len(s.st)-q["back"];c=q["back"] if q["whole"] else 1
        if q["op"]=="run":return s.push(kind="run",run=" ".join(w for w,_ in (q["target"] or s.st[at:])),say=say)
        if q.get("target"):
            at=s.where(q["target"],s.st);c=len(q["target"])
            if at is None:return s.push(kind="note",note="notFound",say=say)
        return s.push(kind=q["op"],at=at,old=s.st[at:at+c],new=q.get("new",[]),say=say)
    def sum(s):return [sum(c) for c in zip([0]*51,*(spelling(n) for _,n in s.st))]
    def point(s):
        p=[0,0,0]
        for i,x in enumerate(s.sum(),1):
            z=1-(i-.5)*2/51;r=math.sqrt(1-z*z);a=i*2.399963
            for k,y in enumerate((r*math.cos(a),r*math.sin(a),z)):p[k]+=x*y
        l=math.sqrt(sum(x*x for x in p));return [] if l<1e-9 else [fl(x/l*1000) for x in p]
    def qubit(s):
        v=s.sum();l=math.sqrt(sum(x*x for x in v))
        if not l:return []
        u=[x/l for x in v]+[0]*13;p=sum(x*x for x in u[::2]);c=sum(a*b for a,b in zip(u[::2],u[1::2]))
        x,z=2*c,2*p-1;r=min(1,math.hypot(x,z));e=-sum(l*math.log2(l) for l in((1+r)/2,(1-r)/2) if l>1e-12)
        return [fl(q*1000) for q in(x,0,z,r,e)]
def liveCase(steps):
    L=Live();o=[]
    for n,*a in steps:
        o.append([list(x) for x in tokens(a[0])] if n=="tokens" else spelling(a[0]) if n=="spelling" else L.push(kind="snapshot",verdict=a[0],say="") if n=="snapshot" else getattr(L,n)(*a))
    return o
def norm(x):
    if isinstance(x,dict):return {k:norm(v) for k,v in x.items()}
    return [norm(v) for v in x] if isinstance(x,list) else x
class Gemma:
    def __init__(s,path):
        s.f=open(path,"rb");h=s.f.read(16<<20);p=[4]
        def u(f,n):v=struct.unpack_from("<"+f,h,p[0])[0];p[0]+=n;return v
        def t():n=u("Q",8);p[0]+=n;return h[p[0]-n:p[0]]
        Z={0:1,1:1,7:1,2:2,3:2,4:4,5:4,6:4,10:8,11:8,12:8}
        def skip(k):
            if k==8:t()
            elif k==9:
                k=u("I",4);n=u("Q",8)
                if k in Z:p[0]+=n*Z[k]
                else:
                    for _ in range(n):skip(k)
            else:p[0]+=Z[k]
        u("I",4);T=u("Q",8);K=u("Q",8);al=32
        for _ in range(K):
            n=t();k=u("I",4)
            if n==b"tokenizer.ggml.tokens":u("I",4);s.ids={t():i for i in range(u("Q",8))}
            elif n==b"general.alignment":al=u("I",4)
            else:skip(k)
        for _ in range(T):
            n=t();d=[u("Q",8) for _ in range(u("I",4))];k=u("I",4);o=u("Q",8)
            if n==b"token_embd.weight":assert d==[1152,262144] and k==8;off=o
        s.at=-(-p[0]//al)*al+off
        b=open(F+"../frontend/apps/kos/gemmabasis.lua").read()
        sc=[float(x) for x in re.search(r"scale = \{([^}]*)\}",b)[1].split(",")];q=base64.b64decode("".join(re.findall(r'^ +"([^"]+)"',b,re.M)))
        s.R=[[x*sc[r] for x in struct.unpack_from("1152b",q,r*1152)] for r in range(53)]
    def pieces(s,w):
        a=["▁",*w]
        while True:
            c=[(s.ids[(a[i]+a[i+1]).encode()],i) for i in range(len(a)-1) if (a[i]+a[i+1]).encode() in s.ids]
            if not c:return [s.ids[x.encode()] for x in a if x.encode() in s.ids]
            i=min(c)[1];a[i:i+2]=[a[i]+a[i+1]]
    def word(s,w):
        v=[0]*1152
        for i in s.pieces(w):
            s.f.seek(s.at+i*1224);d=s.f.read(1224)
            for b in range(36):
                e=struct.unpack_from("<e",d,b*34)[0]
                for j,x in enumerate(struct.unpack_from("32b",d,b*34+2)):v[b*32+j]+=x*e
        l=math.sqrt(sum(x*x for x in v));m=s.R[51 if any(0xD8<=b<=0xDB for b in w.encode()) else 52]
        y=[x/l-c for x,c in zip(v,m)];o=[sum(a*b for a,b in zip(r,y)) for r in s.R[:51]];l=math.sqrt(sum(x*x for x in o));return [x/l for x in o]
def compare(name,fn):
    bad=0
    for i,(a,b) in enumerate(zip(*(open(F+f"{name}.function/{name}.{e}",encoding="utf8") for e in("input","output"))),1):
        g=norm(fn(json.loads(a)));w=json.loads(b)
        if g!=w:
            bad+=1
            for s,x,y in zip(json.loads(a),g,w):
                if x!=y:print(name,i,s,"\n  py ",str(x)[:300],"\n  lua",str(y)[:300])
    print(name,"lines differing:",bad)
    return bad
if __name__=="__main__":
    if sys.argv[1:]==["--answer"]:
        for l in sys.stdin:print(json.dumps(liveCase(json.loads(l)),ensure_ascii=False,sort_keys=True))
        sys.exit()
    bad=compare("liveState",liveCase)
    if sys.argv[1:]:
        g=Gemma(sys.argv[1])
        def vectors(c):
            o=[]
            for n,*a in c:
                if n=="pieces":o.append(g.pieces(a[0]))
                elif n=="vector":o.append([fl(x*1000) for x in g.word(a[0])])
                else:o.append(fl(1000*sum(x*y for x,y in zip(g.word(a[0]),g.word(a[1])))))
            return o
        bad+=compare("wordVectors",vectors)
    sys.exit(bad>0)
