# Puts the simulated card into vAmiga (https://github.com/dirkwhoffmann/vAmiga) in place of its diagnostic board: patch_vamiga.py vAmiga/Core
# Every access of the 68000 to the card, autoconfig included, goes over a socket (ZSOCK) to cosim, which does it as a Zorro II cycle on the Verilog.
import sys
R=sys.argv[1]+'/Components/'
def ed(p,l):
    s=open(R+p).read()
    if 'bridge_rw' in s: return
    for a,b in l: assert s.count(a)>=1,(p,a); s=s.replace(a,b,1)
    open(R+p,'w').write(s)
ed('Zorro/DiagBoard.h',[
 ('namespace vamiga {','extern bool bridge_tas; namespace vamiga { u16 bridge_rw(class DiagBoard*b,int op,u32 a,u16 d,int be);'),
 ('return 1; }','return 8; }'),('ERT_ZORROII | ERTF_DIAGVALID','ERT_ZORROII'),('return 0x77;','return 0x67;'),('flags() const override            { return 0x00;','flags() const override            { return 0x80;'),
 ('return 0x0539;','return 0x0201;'),('serialNumber() const override    { return 16180;','serialNumber() const override    { return 0;'),('return 0x40; }\n    virtual string vendor','return 0; }\n    virtual string vendor'),
 ('public:\n    \n    // Pauses','public:\n    void bridge_sync(); i64 bridge_clock(); void bridge_irq();\n    // Pauses')])
ed('Zorro/DiagBoard.cpp',[
 ('#include "Amiga.h"\n','#include "Amiga.h"\n#include "FloppyDrive.h"\n#include "FloppyDiskImage.h"\n'),
 ('#include <algorithm>','#include <algorithm>\n#include <sys/socket.h>\n#include <sys/un.h>\n#include <unistd.h>\nbool bridge_tas=false;'),
 ('namespace vamiga {','''namespace vamiga {
static bool bridge_hold=false;
i64 DiagBoard::bridge_clock(){ return agnus.clock; }
void DiagBoard::bridge_irq(){ paula.raiseIrq(IrqSource::PORTS); }
u16 bridge_rw(DiagBoard*b,int op,u32 a,u16 d,int be){
    static int fd=-1; if(op==3) bridge_hold=true; if(op==1) bridge_hold=false; static i64 last=0; struct { u32 op,a,d,be; double dt; } q; struct { u32 v,irq; } r;
    if(fd<0){ fd=socket(AF_UNIX,SOCK_STREAM,0); sockaddr_un s{}; s.sun_family=AF_UNIX; strcpy(s.sun_path,getenv("ZSOCK")); if(connect(fd,(sockaddr*)&s,sizeof s)){ perror("ZSOCK"); exit(3); } last=b->bridge_clock(); }
    i64 now=b->bridge_clock(); q={(u32)op,a,d,(u32)be,(now-last)*35.24}; if(q.dt<0) q.dt=0; last=now;
    if(write(fd,&q,sizeof q)!=sizeof q||recv(fd,&r,sizeof r,MSG_WAITALL)!=sizeof r){ printf("the card's simulation has gone\\n"); exit(3); }
    if(r.irq) b->bridge_irq();
    return (u16)r.v; }
void DiagBoard::bridge_sync(){ if(!bridge_hold&&pluggedIn()&&state==BoardState::ACTIVE) bridge_rw(this,2,0,0,0); }'''),
 ('    return config.enabled;\n}','    static bool on=getenv("ZSOCK")!=nullptr; return on;\n}'),
 ('mem.cpuMemSrc[firstPage()] = MemSrc::ZOR2;','for(isize i=firstPage();i<=lastPage();i++) mem.cpuMemSrc[i] = MemSrc::ZOR2;'),
 ('auto result = spypeek8(addr);','bool k=bridge_tas; bridge_tas=false; u16 w=bridge_rw(this,k?3:0,addr,0,(addr&1)?1:2); u8 result=(addr&1)?u8(w):u8(w>>8);'),
 ('auto result = spypeek16(addr);','u16 result = bridge_rw(this,0,addr,0,3);'),
 ('return offset < rom.size ? rom[offset] : 0;','(void)offset; return 0;'),('return offset < rom.size ? HI_LO(rom[offset], rom[offset + 1]) : 0;','(void)offset; return 0;'),
 ('    logmsg(LOG_ZOR, "poke8(%06x,%02x)\\n", addr, value);','    if(addr-baseAddr>=0x60000&&addr-baseAddr<0x70000){ if(value==5){ for(int i=0;i<2;i++) if(df[i]->hasDisk()){ auto x=df[i]->exportDisk(ImageFormat::ADF); x->saveAs("df"+std::to_string(i)+".out.adf"); } if(hd[0]->hasDisk()) hd[0]->writeToFile("hd0.out.hdf"); return; } if(value==4) exit(0); putchar(value); fflush(stdout); return; }\n    bridge_rw(this,1,addr,HI_LO(value,value),(addr&1)?1:2);'),
 ('    logmsg(LOG_ZOR, "poke16(%06x,%04x)\\n", addr, value);','    bridge_rw(this,1,addr,value,3); return;')])
ed('Zorro/ZorroBoard.cpp',[
 ('#include "ZorroBoard.h"','#include "ZorroBoard.h"\n#include "DiagBoard.h"'),
 ('    u8 result = 0xFF;\n    u8 offset = addr & 0xFF;','    u8 result = 0xFF;\n    u8 offset = addr & 0xFF;\n    if(auto*b=dynamic_cast<const DiagBoard*>(this)) return u8(bridge_rw(const_cast<DiagBoard*>(b),0,0xE80000|(addr&0xFFFF),0,(addr&1)?1:2)>>((addr&1)?0:8));'),
 ('    if (zorro3()) {\n\n        if ((addr','    if(auto*b=dynamic_cast<DiagBoard*>(this)) bridge_rw(b,1,0xE80000|(addr&0xFFFF),HI_LO(value,value),(addr&1)?1:2);\n    if (zorro3()) {\n\n        if ((addr')])
ed('Agnus/AgnusEvents.cpp',[('            paula.raiseIrq(IrqSource::VERTB);','            paula.raiseIrq(IrqSource::VERTB); diagBoard.bridge_sync(); /* bridge_rw */')])
# The A3000's SCSI chip moves data by DMA, straight into the card's memory too; vAmiga leaves expansion cards out of that
ed('Motherboard/SuperDMAC/SuperDMAC.cpp',[
 ('#include "SuperDMAC.h"','#include "SuperDMAC.h"\n#include "DiagBoard.h"   // bridge_rw'),
 ('    // DMA reaches RAM only\n','    if (!(addr >> 24) && mem.cpuMemSrc[addr >> 16] == MemSrc::ZOR2 && addr - diagBoard.getBaseAddr() < 0x80000) { diagBoard.poke8(addr, value); return; }\n'),
 ('    auto word = mem.spypeek16 <Accessor::CPU> (addr & ~1);','    if (!(addr >> 24) && mem.cpuMemSrc[addr >> 16] == MemSrc::ZOR2 && addr - diagBoard.getBaseAddr() < 0x80000) return diagBoard.peek8(addr);\n    auto word = mem.spypeek16 <Accessor::CPU> (addr & ~1);')])
# Z2CACHE=1: a 68030 accelerator that caches Zorro II memory space, 200000-9FFFFF, as real ones do unless the MMU says no; vAmiga itself never caches a card
ed('Memory/Memory.cpp',[
 ('    auto src = (addr >> 24) ? getHiMemSrc(addr) : cpuMemSrc[addr >> 16];\n\n    switch (src) {\n\n        case MemSrc::SLOW:','    auto src = (addr >> 24) ? getHiMemSrc(addr) : cpuMemSrc[addr >> 16];\n    static bool z2 = getenv("Z2CACHE") != nullptr; /* bridge_rw */ if (z2 && src == MemSrc::ZOR2 && addr < 0xA00000) return false;\n\n    switch (src) {\n\n        case MemSrc::SLOW:')])
# Z3=1: the card shows up as a Zorro III board, anywhere in 32-bit space; the simulated one is told 200000 behind the scenes. A test of the software, not of a Zorro III bus
def z3(p,l):
    s=open(R+p).read()
    if l[0][1] in s: return
    for a,b in l: assert s.count(a)>=1,(p,a); s=s.replace(a,b,1)
    open(R+p,'w').write(s)
z3('Zorro/DiagBoard.h',[
 ('extern bool bridge_tas;','extern bool bridge_tas; inline bool bridge_z3(){ static bool z=getenv("Z3")!=nullptr; return z; }'),
 ('return ERT_ZORROII;','return bridge_z3() ? ERT_ZORROIII : ERT_ZORROII;')])
z3('Zorro/DiagBoard.cpp',[
 ('    i64 now=b->bridge_clock(); q=','    if(bridge_z3()&&op!=2&&a-b->getBaseAddr()<0x80000&&b->getBaseAddr()) a=0x200000+(a-b->getBaseAddr());\n    i64 now=b->bridge_clock(); q='),
 ('    if (baseAddr == 0) return;\n','    if (baseAddr == 0) return;\n    if (bridge_z3()) { static bool told=false; if(!told){ told=true; printf("[Zorro III card at %08x]\\n",baseAddr); u32 k=baseAddr; baseAddr=0; bridge_rw(this,1,0xE8004A,0,2); bridge_rw(this,1,0xE80048,0x2020,2); baseAddr=k; } return; }\n')])
z3('Zorro/ZorroBoard.cpp',[
 ('if(auto*b=dynamic_cast<const DiagBoard*>(this)) return','if(auto*b=dynamic_cast<const DiagBoard*>(this); b&&!bridge_z3()) return'),
 ('if(auto*b=dynamic_cast<DiagBoard*>(this)) bridge_rw','if(auto*b=dynamic_cast<DiagBoard*>(this); b&&!bridge_z3()) bridge_rw')])
z3('Motherboard/SuperDMAC/SuperDMAC.cpp',[
 ('    if (!(addr >> 24) && mem.cpuMemSrc','    if (bridge_z3() && diagBoard.getBaseAddr() && addr - diagBoard.getBaseAddr() < 0x80000) { diagBoard.poke8(addr, value); return; }\n    if (!(addr >> 24) && mem.cpuMemSrc'),
 ('    if (!(addr >> 24) && mem.cpuMemSrc[addr >> 16] == MemSrc::ZOR2 && addr - diagBoard.getBaseAddr() < 0x80000) return','    if (bridge_z3() && diagBoard.getBaseAddr() && addr - diagBoard.getBaseAddr() < 0x80000) return diagBoard.peek8(addr);\n    if (!(addr >> 24) && mem.cpuMemSrc[addr >> 16] == MemSrc::ZOR2 && addr - diagBoard.getBaseAddr() < 0x80000) return')])
# ZLOG=file: every access with the Amiga's own time (28 MHz clocks), for seeing where the time goes
z3('Zorro/DiagBoard.cpp',[('    if(write(fd,&q,sizeof q)','    { static FILE*lg=getenv("ZLOG")?fopen(getenv("ZLOG"),"wb"):nullptr; /* bridge_z3 log */ if(lg&&op!=2){ struct { i64 t; u32 op,a; } e={now,(u32)op,a}; fwrite(&e,16,1,lg); } }\n    if(write(fd,&q,sizeof q)')])
s=open(R+'CPU/Moira/MoiraExec_cpp.h').read()
if 'bridge_tas' not in s:
    i=s.index('Moira::execTasEa(u16 opcode)'); a='        try { readOp<C, M, Byte, tas>'; j=s.index(a,i); s=s[:j]+'        bridge_tas = true;\n'+s[j:]
    k=s.index('    FINALIZE',j); s=s[:k]+'    bridge_tas = false;\n'+s[k:]; open(R+'CPU/Moira/MoiraExec_cpp.h','w').write(s)
p=R+'CPU/Moira/Moira.h'; s=open(p).read()
if 'bridge_tas' not in s: open(p,'w').write(s.replace('#pragma once','#pragma once\nextern bool bridge_tas;',1))
p=sys.argv[1]+'/Headless.cpp'; s=open(p).read(); open(p,'w').write(s.replace('seconds(500.0)','seconds(36000.0)'))      # scripts may take hours
