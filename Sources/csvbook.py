"""Strict CSV <-> one text-only OOXML sheet, entirely in memory."""
import csv
import io
import re
import zipfile
from xml.etree import ElementTree as ET
from xml.sax.saxutils import escape

NS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
Q = "{"+NS+"}"
REL = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
PKG = "http://schemas.openxmlformats.org/package/2006/relationships"
ESC = re.compile(r"_x[0-9a-fA-F]{4}_")
LIMIT = 8*1024*1024

def need(ok):
    if not ok:
        raise ValueError("Unsupported CSV or workbook change")

def address(i,j):
    col=""
    while j:
        j,n=divmod(j-1,26)
        col=chr(65+n)+col
    return col+str(i)

def decode(data):
    need(0<len(data)<=LIMIT)
    for bom,enc in [(b'\xef\xbb\xbf','utf8'),(b'\xff\xfe','utf-16le'),(b'\xfe\xff','utf-16be')]:
        if data.startswith(bom):
            return data[len(bom):].decode(enc),enc,bom
    try:
        return data.decode('utf8'),'utf8',b''
    except UnicodeDecodeError:
        return data.decode('gb18030'),'gb18030',b''

def parse(data):
    text,enc,bom=decode(data)
    need(bom+text.encode(enc)==data and not re.search(r'[\x00-\x08\x0b\x0c\x0e-\x1f]',text))
    # Keep original quoting, spaces, record terminators, delimiters and BOM.
    first=text.splitlines()[0] if text else ''
    sep=','
    if ',' not in first:
        choices=[s for s in ['\t',';'] if s in first]
        need(len(choices)<=1)
        if choices: sep=choices[0]
    pattern=re.compile(r'("(?:[^"]|"")*"|[^"\r\n'+sep+r']*)('+sep+r'|\r\n|\r|\n|\Z)')
    pos=0; rows=[]; cells=[]; row=[]
    while pos<len(text):
        m=pattern.match(text,pos)
        need(m and m.end()>pos)
        raw,end=m.groups()
        value=raw[1:-1].replace('""','"') if raw.startswith('"') else raw
        need(len(value.encode('utf-16le'))<=65534 and not ESC.search(value))
        row.append(value)
        cells.append((len(rows)+1,len(row),raw,end,value))
        need(len(cells)<=100000 and len(row)<=16384)
        pos=m.end()
        if end==sep and pos==len(text):
            row.append('')
            cells.append((len(rows)+1,len(row),'','',''))
        if end!=sep or pos==len(text):
            rows.append(row);row=[]
    need(rows and len(cells)<=100000 and max(map(len,rows))<=16384)
    reference=csv.reader(io.StringIO(text,newline=''),delimiter=sep,strict=True)
    for row in rows:
        other=next(reference,None)
        need(other is not None and (other or [''])==row)
    need(next(reference,None) is None)
    return rows,cells,enc,bom,sep

def make(data):
    rows,_,_,_,_=parse(data)
    buf=io.BytesIO()
    with zipfile.ZipFile(buf,'w',zipfile.ZIP_DEFLATED) as z:
        z.writestr('[Content_Types].xml','''<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>''')
        z.writestr('_rels/.rels',f'<Relationships xmlns="{PKG}"><Relationship Id="rId1" Type="{REL}/officeDocument" Target="xl/workbook.xml"/></Relationships>')
        z.writestr('xl/workbook.xml',f'<workbook xmlns="{NS}" xmlns:r="{REL}"><sheets><sheet name="CSV" sheetId="1" r:id="rId1"/></sheets></workbook>')
        z.writestr('xl/_rels/workbook.xml.rels',f'<Relationships xmlns="{PKG}"><Relationship Id="rId1" Type="{REL}/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="{REL}/styles" Target="styles.xml"/></Relationships>')
        z.writestr('xl/styles.xml',f'''<styleSheet xmlns="{NS}"><fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>
<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>
<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>''')
        out=[f'<worksheet xmlns="{NS}"><cols><col min="1" max="{max(map(len,rows))}" width="22" customWidth="1" style="1"/></cols><sheetData>']
        for i,r in enumerate(rows,1):
            out.append(f'<row r="{i}">')
            for j,v in enumerate(r,1):
                t=escape(v).replace('\r','_x000D_')
                out.append(f'<c r="{address(i,j)}" t="inlineStr" s="1"><is><t xml:space="preserve">{t}</t></is></c>')
            out.append('</row>')
        out.append('</sheetData></worksheet>')
        z.writestr('xl/worksheets/sheet1.xml',''.join(out))
        # Keep tiny Office containers above the compound file small-stream boundary.
        if buf.tell()<4096: z.comment=b' '*(4096-buf.tell())
    book=buf.getvalue()
    need(restore(book,data)==data)
    return book

def xml(z,path):
    need(z.getinfo(path).file_size<=32*1024*1024)
    data=z.read(path)
    need(b'<!DOCTYPE' not in data and b'\x00' not in data)
    return ET.fromstring(data)

def text_value(node):
    need(node is not None and len(node)==1 and node[0].tag==Q+'t')
    v=(node[0].text or '').replace('_x000D_','\r').replace('_x000d_','\r')
    need(not ESC.search(v))
    return v

def restore(book,original):
    rows,cells,enc,bom,sep=parse(original)
    with zipfile.ZipFile(io.BytesIO(book)) as z:
        names=z.namelist()
        need(len(names)==len(set(names)) and sum(a.file_size for a in z.infolist())<=64*1024**2)
        need(not any(n.startswith(('xl/charts/','xl/drawings/','xl/comments','xl/externalLinks/','xl/tables/','xl/media/')) for n in names))
        sheets=xml(z,'xl/workbook.xml').find(Q+'sheets')
        need(sheets is not None and len(sheets)==1 and sheets[0].get('name')=='CSV')
        shared=[]
        if 'xl/sharedStrings.xml' in names:
            shared=[text_value(n) for n in xml(z,'xl/sharedStrings.xml').findall(Q+'si')]
        sheet=xml(z,'xl/worksheets/sheet1.xml')
        need(sheet.tag==Q+'worksheet' and sheet.find(Q+'sheetData') is not None)
        need(not any(n.startswith('xl/worksheets/') and n.endswith('.xml') and n!='xl/worksheets/sheet1.xml' for n in names))
        need(all(sheet.find(Q+t) is None for t in ['mergeCells','hyperlinks','drawing','oleObjects']))
        vals={}
        for cell in sheet.iter(Q+'c'):
            ref=cell.get('r')
            need(ref and ref not in vals and cell.find(Q+'f') is None)
            kind=cell.get('t','n')
            val=cell.findtext(Q+'v') or ''
            if kind=='s':
                need(val.isdigit() and int(val)<len(shared))
                val=shared[int(val)]
            elif kind=='inlineStr': val=text_value(cell.find(Q+'is'))
            else: need(kind=='n' and not val)
            vals[ref]=val
    # A missing nonempty cell could be a deleted row. Reject instead of erasing data.
    out=[]; edited=[row[:] for row in rows]
    for i,j,raw,end,old in cells:
        ref=address(i,j)
        new=vals.pop(ref,'')
        if old!=new:
            need(new and not new.lstrip().startswith(('=','+','-','@')))
            raw='"'+new.replace('"','""')+'"' if raw.startswith('"') or any(c in new for c in (sep,'"','\r','\n')) else new
            edited[i-1][j-1]=new
        out.extend((raw,end))
    need(not any(vals.values()))
    result=bom+''.join(out).encode(enc)
    need(parse(result)[0]==edited)
    return result
