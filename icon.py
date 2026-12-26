from pathlib import Path
import struct
def chunk(tag,data):
    return tag.encode()+struct.pack('>I',len(data)+8)+data
parts=[]
for tag,n in [('icp4',16),('icp5',32),('icp6',64),('ic07',128),('ic08',256),('ic09',512),('ic10',1024)]:
    file='icon_%dx%d.png'%(n,n) if n not in [64,1024] else 'icon_%dx%d@2x.png'%(n//2,n//2)
    parts.append(chunk(tag,(Path('build/MyVault.iconset')/file).read_bytes()))
Path('MyVault.icns').write_bytes(chunk('icns',b''.join(parts)))
