#!/usr/bin/env python3
"""Pack this phone's vendor BDFs into ath10k's board API 2 format."""
import pathlib,struct
root=pathlib.Path('/lib/firmware/qcom/sm8150/oneplus/hotdogb')
def item(kind,b): return struct.pack('<II',kind,len(b))+b+b'\0'*((-len(b))%4)
magic=b'QCA-ATH10K-BOARD\0'; data=magic+b'\0'*((-len(magic))%4)
count=0
for p in sorted(root.glob('bdwlan.b*')):
 if len(p.suffix)!=4: continue
 try: board=int(p.suffix[2:],16)
 except ValueError: continue
 name=f'bus=snoc,qmi-board-id={board:x}'.encode()
 data+=item(0,item(0,name)+item(1,p.read_bytes()));count+=1
# Qualcomm's unqualified board data is the fallback ID 0xff.
p=root/'bdwlan.bin'
if p.exists(): data+=item(0,item(0,b'bus=snoc,qmi-board-id=ff')+item(1,p.read_bytes()));count+=1
out=pathlib.Path('/lib/firmware/ath10k/WCN3990/hw1.0');out.mkdir(parents=True,exist_ok=True)
(out/'board-2.bin').write_bytes(data)
print('Packed BDF entries:',count,'bytes:',len(data))
