import xml.etree.ElementTree as ET
def load(path):
    root=ET.parse(path).getroot().find('global')
    def walk(e):
        d={}
        for c in e:
            d[c.tag]= walk(c) if len(c) else (c.text.strip()=='true')
        return d
    return walk(root)
def lua(v,ind=0):
    if isinstance(v,bool): return 'true' if v else 'false'
    return '{'+','.join(f"{k}={lua(x)}" for k,x in v.items())+'}'
out=['return {']
for ver,dir in (('old','orig'),('new','patched')):
    for job in ('DNC','WAR','WHM'):
        out.append(f"  {ver}_{job} = {lua(load(f'/home/claude/bm/{dir}/filters-{job}.xml'))},")
out.append(f"  default = {lua(load('/home/claude/bm/orig/filters.xml'))},")
out.append('}')
open('/home/claude/bm/tests/filters_data.lua','w').write('\n'.join(out))
