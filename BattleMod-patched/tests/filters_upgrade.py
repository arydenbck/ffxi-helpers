import re, xml.etree.ElementTree as ET, sys
O='/home/claude/bm/orig/'; P='/home/claude/bm/patched/'
ACTIONS=['melee','ranged','damage','healing','misses','items','uses','readies','casting','all']
TARGETS=['me','party','alliance','others','my_pet','my_fellow','other_pets','enemies','monsters']
def load(path):
    root=ET.parse(path).getroot().find('global'); d={}
    def walk(e,pre):
        for c in e:
            if len(c): walk(c,pre+(c.tag,))
            else: d[pre+(c.tag,)]=(c.text.strip()=='true')
    walk(root,()); return d
tmpl_text=open(O+'filters.xml',encoding='utf-8',newline='').read().replace('\r\n','\n')
tmpl=load(O+'filters.xml')

def upgrade(job):
    old=load(O+f'filters-{job}.xml')
    new=dict(tmpl)                       # start from the modern defaults (all keys present)
    # plain actor sections
    for actor in ['me','party','alliance','others','my_pet','other_pets']:
        for a in ACTIONS+['target']:
            if (actor,a) in old: new[(actor,a)]=old[(actor,a)]
    # monster-as-actor sections: the old file had one 'monsters' section used for every mob.
    # 'monsters' (unclaimed) and 'enemies' (party-claimed) both inherit it so behaviour is unchanged.
    # my_fellow keeps the stock defaults (it did not exist in the old files, so nothing to preserve).
    # A claimed mob (target 'enemies') is still a monster, so it inherits monsters.monsters.
    for actor in ['monsters','enemies']:
        for tg in TARGETS:
            if tg=='my_fellow': continue
            src={'enemies':'monsters'}.get(tg,tg)
            for a in ACTIONS:
                new[(actor,tg,a)]=old.get(('monsters',src,a),False)
    return new

# write out by substituting leaf values in the template, so comments/layout of the modern file are kept
leaf=re.compile(r'^(\s*)<(\w+)>(true|false)</\2>(.*)$')
open_tag=re.compile(r'^\s*<(\w+)>(?!.*</\1>)')
close_tag=re.compile(r'^\s*</(\w+)>')
def render(vals,job):
    out=[]; stack=[]
    for line in tmpl_text.split('\n'):
        m=leaf.match(line)
        if m:
            key=tuple(stack)+(m.group(2),)
            if key in vals:
                line=f"{m.group(1)}<{m.group(2)}>{'true' if vals[key] else 'false'}</{m.group(2)}>{m.group(4)}"
        else:
            c=close_tag.match(line)
            if c: stack.pop() if stack else None
            else:
                o=open_tag.match(line)
                if o and o.group(1) not in ('settings',):
                    stack.append(o.group(1))
        out.append(line)
    txt='\n'.join(out)
    # strip the 'global' wrapper from path (stack includes 'global')
    return txt
# the path stack includes 'global' as first element; adapt keys
def run(job):
    vals={('global',)+k:v for k,v in upgrade(job).items()}
    txt=render(vals,job)
    txt=txt.replace('<settings>\n<!-- Filters','<settings>\n<!-- '+job+' filters (upgraded to the current schema: adds my_fellow + enemies; your old "monsters" values are copied to both monsters and enemies, my_fellow keeps stock defaults).\n     Filters',1)
    open(P+f'filters-{job}.xml','w',encoding='utf-8',newline='').write(txt)
    return load(P+f'filters-{job}.xml')
for job in ['DNC','WAR','WHM']:
    n=run(job); old=load(O+f'filters-{job}.xml')
    # verification: every value the old file set is preserved; new sections inherit old monsters values
    bad=0
    for (a,*rest),v in [(k,v) for k,v in old.items()]:
        k=(a,*rest)
        if a=='monsters' and len(rest)==2:
            for actor in ('monsters','enemies'):
                if n[(actor,rest[0],rest[1])]!=v: bad+=1
        elif n.get(k)!=v: bad+=1
    print(job,'keys',len(n),'mismatches vs old',bad)
