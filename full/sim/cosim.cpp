// Boots a PC BIOS on the card's Verilog. The instructions run in tiny386; every memory, I/O and
// interrupt cycle goes through a clock-accurate model of the 486's pins and 8 KB cache. Also here: the Amiga
// (Zorro II cycles, as the Janus driver would make them), an IDE disk, a floppy controller using
// DMA, and a DMA test card.
#include "Vboard.h"
#include "Vboard___024root.h"
#include "Vboard_board.h"
#include "verilated.h"
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <functional>
#include <string>
#include <vector>
extern "C" {
#include "i386.h"
u32 bus_rd(u32,int); void bus_wr(u32,int,u32); u32 bus_fetch(u32,int);
int hook_halted(CPUI386*); int hook_if(CPUI386*); void hook_intr(CPUI386*,int); void hook_top(CPUI386*); u32 hook_cs(CPUI386*); u32 hook_ip(CPUI386*); int hook_paging(CPUI386*); u32 hook_reg(CPUI386*,int); int hook_v86(CPUI386*); extern unsigned long long hook_walks;
}
typedef uint64_t u64;
extern "C" {
#include "vga.h"
#include "../../full/pico/vga_core.h"
#include "../../full/pico/hdmi.h"
void *pcmalloc(long n){ return calloc(1,n); } uint32_t get_uticks(){ return 1; }
PCIDevice *pci_register_device(PCIBus*,const char*,int,uint16_t,uint16_t,uint8_t,uint16_t){ return 0; } void pci_register_bar(PCIDevice*,unsigned,uint32_t,int,void*,void(*)(void*,int,uint32_t,bool)){}
}
static Vboard *t; static u64 now=0, cyc[8]; static int errors=0; static bool rst_seen; static CPUI386 *cpu;
#define CHECK(c,...) do{ if(!(c)){ errors++; if(errors<40){printf("FAIL @%llu: ",(unsigned long long)now); printf(__VA_ARGS__); puts("");} } }while(0)
struct Reset{}; static u64 shot_at; static int shot_n;
// ------------------------------------------------------------------ ISA cards
static std::vector<u8> hdd, fdd; static std::string dbg;
struct Ide { int cmds=0; u8 err=1,cnt=1,sec=1,cl=0,ch=0,dh=0xA0,st=0x50,ctl=0; u8 buf[512]; int pos=512,left=0; bool wr=false,irq=false; u32 lba=0; int C=0,H=16,S=63;
  u32 where(){ if(dh&0x40) return ((dh&15)<<24)|(ch<<16)|(cl<<8)|sec; return ((ch<<8|cl)*H+(dh&15))*S+sec-1; }
  void adv(){ lba++; if(dh&0x40){dh=(dh&0xf0)|((lba>>24)&15);ch=lba>>16;cl=lba>>8;sec=lba;} else {u32 c=lba/(H*S);ch=c>>8;cl=c;dh=(dh&0xf0)|((lba/S)%H);sec=lba%S+1;} }
  void load(){ if((u64)(lba+1)*512<=hdd.size()) memcpy(buf,&hdd[(u64)lba*512],512); else memset(buf,0,512); pos=0; st=0x58; irq=true; }
  void cmd(u8 c){ err=0; cmds++; if(getenv("IDELOG")) printf("%.1f ms IDE command %02x dh %02x c %d s %d n %d\n",now/50000.0,c,dh,ch<<8|cl,sec,cnt); if((dh&0x10)||hdd.empty()){st=0x51;err=4;irq=true;return;}
    switch(c){ case 0xEC:{ memset(buf,0,512); u16*w=(u16*)buf; w[0]=0x40; w[1]=C; w[3]=H; w[4]=512*S; w[5]=512; w[6]=S; const char*m="COSIM DISK                              "; for(int i=0;i<20;i++)w[27+i]=(m[2*i]<<8)|m[2*i+1]; w[47]=1; w[49]=0x200; w[53]=1; w[54]=C;w[55]=H;w[56]=S; u32 n=hdd.size()/512; w[57]=n;w[58]=n>>16;w[60]=n;w[61]=n>>16; w[80]=0x1e; left=1; pos=0; wr=false; st=0x58; irq=true; break; }
      case 0x20: case 0x21: left=cnt?cnt:256; wr=false; lba=where(); load(); break;
      case 0x30: case 0x31: left=cnt?cnt:256; wr=true; lba=where(); pos=0; st=0x58; break;
      case 0x91: case 0x10: case 0xC6: case 0xE0: case 0xE1: case 0xE7: case 0xEF: st=0x50; irq=true; break;
      case 0x90: err=1; st=0x50; irq=true; break;
      default: err=4; st=0x51; irq=true; } }
  u8 rd(int r){ switch(r){case 1:return err;case 2:return cnt;case 3:return sec;case 4:return cl;case 5:return ch;case 6:return dh;case 7:irq=false;/*fall*/ case 8:return hdd.empty()?0:(dh&0x10)?0:st;} return 0xff; }
  void wrr(int r,u8 v){ switch(r){case 2:cnt=v;break;case 3:sec=v;break;case 4:cl=v;break;case 5:ch=v;break;case 6:dh=v;break;case 7:irq=false;cmd(v);break;case 8: if((ctl&4)&&!(v&4)){err=1;cnt=1;sec=1;cl=ch=0;dh=0xA0;st=0x50;pos=512;irq=false;} ctl=v;break;} }
  u16 rdata(){ if(pos>=512) return 0xffff; u16 v=buf[pos]|buf[pos+1]<<8; pos+=2; if(pos==512&&!wr){ if(--left>0){adv();load();} else st=0x50; } return v; }
  void wdata(u16 v){ if(pos>=512||!wr) return; buf[pos]=v; buf[pos+1]=v>>8; pos+=2; if(pos==512){ if((u64)(lba+1)*512<=hdd.size()) memcpy(&hdd[(u64)lba*512],buf,512); if(--left>0){adv();pos=0;st=0x58;} else st=0x50; irq=true; } }
} ide;
struct Fdc { u8 dor=0; bool irq=false, drq=false; std::vector<u8> cmd,res; size_t rp=0; u8 cyl=0; bool sense=false; int rstn=0; u8 st0=0x20; bool xfer=false,wr=false,tcs=false; u32 off=0,end=0; int wait=0; int bytes=0; u8 c,h,r;
  u8 msr(){ if(xfer) return 0x10|(wr?0:0x40)|0; if(rp<res.size()) return 0xD0; return 0x80|(cmd.empty()?0:0x10); }
  void result(std::initializer_list<u8> l){ res=l; rp=0; cmd.clear(); }
  int need(u8 c0){ switch(c0&31){case 3:return 3;case 4:return 2;case 7:return 2;case 8:return 1;case 15:return 3;case 6:case 5:return 9;case 10:return 2;case 13:return 6;case 0x10:return 1;case 0x13:return 4;case 0x12:return 2;} return 1; }
  void data(u8 v){ cmd.push_back(v); if((int)cmd.size()<need(cmd[0])) return; u8 k=cmd[0]&31;
    if(k==3||k==0x13||k==0x12) cmd.clear(); else if(k==4) result({(u8)(0x28|(cmd[1]&7)|(cyl==0?0x10:0))});
    else if(k==7||k==15){ u8 d=cmd[1]&3; cyl=(k==7)?0:cmd[2]; st0=0x20|d|((d)?0x50:0); cmd.clear(); irq=true; sense=true; }
    else if(k==8){ if(rstn){ u8 q=0xC0|(4-rstn); rstn--; result({q,cyl}); } else if(sense){ result({st0,cyl}); sense=false;} else result({0x80}); irq=false; }
    else if(k==10) result({0,0,0,cyl,(u8)((cmd[1]>>2)&1),1,2});
    else if(k==6||k==5){ c=cmd[2];h=cmd[3];r=cmd[4]; off=((c*2+h)*18+r-1)*512; end=((c*2+((cmd[0]&0x80)?1:h))*18+cmd[6])*512; wr=(k==5); bool ok=!(cmd[1]&3)&&!fdd.empty()&&off<fdd.size(); cmd.clear(); if(!ok){ result({0x40,1,0,c,h,r,2}); irq=true; } else { xfer=true; tcs=false; wait=600; bytes=0; } }
    else if(k==0x10) result({0x80}); else result({0x80}); }
  void finish(){ xfer=false; drq=false; u32 s=off/512; result({(u8)(h<<2),0,0,(u8)(s/36),(u8)((s/18)&1),(u8)(s%18+1),2}); irq=true; }
  void tick(){ if(xfer&&!drq){ if(wait>0) wait--; else if(tcs||off>=end||off>=fdd.size()) finish(); else drq=true; } }
  void dma(bool ior,u8&v,bool tc){ if(ior) v=fdd[off]; else fdd[off]=v; off++; bytes++; drq=false; wait=200; if(tc) tcs=true; }
} fdc;
struct DmaCard { u8 n=0; int left=0,ch=0; bool in=true; bool drq=false; int gap=0; u16 seq=0x1234; int bad=0,tcs=0,done=0; std::vector<u16> got; } dc;      // ports 330-337
static struct { bool ior=false,iow=false,mr=false,mw=false; u16 d=0; bool drv=false; u64 fall=0,rise=0; u32 a=0; bool aen; } is;
static std::vector<u8> isamem(65536);                                                            // 8-bit RAM card at E0000
static int isa_cycles, dma_cycles, refreshes; static bool e9_line=true;
static void isa_tick(){
  bool ior=!t->i_ior_n, iow=!t->i_iow_n, mr=!t->i_memr_n, mw=!t->i_memw_n, aen=t->i_aen, rf=!t->i_refresh_n; u32 a=t->i_a&0xffffff; u16 p=a&0x3ff; bool cs16=!aen&&p==0x1f0; bool c16=!aen&&(p==0x334);
  t->i_iocs16_n=!((cs16||c16)); t->i_memcs16_n=1; t->i_iochrdy=1;
  u8 dk=~t->i_dack_n; bool any=ior||iow||mr||mw;
  if(any&&!(is.ior||is.iow||is.mr||is.mw)){ is.fall=now; is.a=a; is.drv=false; if(!rf&&!aen) isa_cycles++; if(rf) refreshes++;
    CHECK(!(ior&&iow)&&!(mr&&mw),"two strobes at once"); CHECK(!is.rise||now-is.rise>=5,"strobes too close");
    if(aen){ dma_cycles++; CHECK(__builtin_popcount(dk)==1,"DMA cycle with DACK %02x",dk); } else CHECK(rf||dk==0,"DACK %02x in a normal cycle",dk);
    if(ior&&!aen){ u16 v=0xffff; bool hit=true;
      if(p>=0x1f0&&p<=0x1f7){ v=(p==0x1f0)?ide.rdata():ide.rd(p-0x1f0)*0x101; static int n; if(getenv("IDELOG")&&ide.cmds>=atoi(getenv("IDELOG"))&&n++<40) printf("%.1f us read %x = %04x\n",now/50.0,p,v); } else if(p==0x3f6) v=ide.rd(8)*0x101;
      else if(p==0x3f4) v=fdc.msr()*0x101; else if(p==0x3f5){ v=0xffff; if(fdc.rp<fdc.res.size()){ v=fdc.res[fdc.rp++]*0x101; if(fdc.rp>=fdc.res.size()) fdc.irq=false; } } else if(p==0x3f7) v=0x0000; else if(p==0x3f2) v=fdc.dor*0x101;
      else if(p==0x334) v=0xBEEF; else if(p==0x336) v=0x5A5A; else if(p==0x337) v=dc.done*0x101; else hit=false;
      is.d=v; is.drv=hit; }
    if(ior&&aen){ u16 v=0xffff; is.drv=true; if(dk&4){ u8 b=0; fdc.dma(true,b,t->i_tc); v=b*0x101; } else if(dk==(1<<dc.ch)&&dc.left){ v=dc.seq; dc.seq=dc.seq*5+0x1357; dc.left--; if(t->i_tc) dc.tcs++; dc.drq=false; dc.gap=8; } else CHECK(false,"nobody asked for DMA %02x",dk); is.d=v; }
    if(mr&&!rf){ static bool none=getenv("NOISARAM"); if((a>>16)==0xE&&!none){ is.d=isamem[a&0xffff]*0x101; is.drv=true; } }
  }
  if(!any&&(is.ior||is.iow||is.mr||is.mw)){ is.rise=now; u16 v=is.d; bool w=is.iow||is.mw; if(!rf&&t->i_refresh_n) CHECK(now-is.fall>=8,"strobe only %llu ns",(unsigned long long)(now-is.fall)*20);
    if(is.iow&&!is.aen){ u16 q=is.a&0x3ff; u8 b=v; CHECK(a==is.a,"address moved during a write");
      if(q>=0x1f0&&q<=0x1f7){ if(q==0x1f0) ide.wdata(v); else ide.wrr(q-0x1f0,b);} else if(q==0x3f6) ide.wrr(8,b);
      else if(q==0x3f2){ if(!(fdc.dor&4)&&(b&4)){ fdc.irq=true; fdc.rstn=4; fdc.cmd.clear(); fdc.res.clear(); fdc.rp=0; } if(!(b&4)){fdc.xfer=fdc.drq=fdc.irq=false;} fdc.dor=b; } else if(q==0x3f5) fdc.data(b);
      else if(q==0x330){ dc.n=b; } else if(q==0x331){ dc.ch=b&7; dc.in=!(b&0x80); dc.left=dc.n; dc.drq=false; dc.gap=20; dc.tcs=0; dc.done=0; dc.seq=0x1234; dc.got.clear(); }
      else if((is.a&0xffff)==0xE9&&b>=0x80){ shot_n=b&127; shot_at=now+2200000; } else if((is.a&0xffff)==0xE9){ putchar(b); fflush(stdout); dbg+=b; } else if((is.a&0xffff)==0x402||(is.a&0xffff)==0x403||(is.a&0xffff)==0x401||(is.a&0xffff)==0x400){ if(getenv("BIOSDBG")) putchar(b); } }
    if(is.iow&&is.aen){ if(dk&4){ u8 b=v; fdc.dma(false,b,t->i_tc);} else if(dc.left){ dc.got.push_back(v); dc.left--; if(is.d||1){} dc.drq=false; dc.gap=8; } }
    if(is.mw&&(is.a>>16)==0xE) isamem[is.a&0xffff]=v; (void)w; }
  if(iow||mw) is.d=t->i_dw;                                                     // cards latch at the end of the strobe
  static bool tcd; if(t->i_tc&&!tcd&&aen&&iow&&(dk==(1<<dc.ch))) dc.tcs++; tcd=t->i_tc;
  if(dc.left&&!dc.drq){ if(dc.gap) dc.gap--; else dc.drq=true; } if(!dc.left&&dc.tcs) dc.done=1;
  is.ior=ior;is.iow=iow;is.mr=mr;is.mw=mw;is.aen=aen; fdc.tick();
  t->i_dr=(is.drv&&(ior||mr))?is.d:0xffff;
  t->i_drq=((fdc.drq&&(fdc.dor&8))?4:0)|(dc.drq?(1<<dc.ch):0);
  t->i_irq=1|((fdc.irq&&(fdc.dor&8))?0x40:0)|((ide.irq&&!(ide.ctl&2)&&!hdd.empty())?0x4000:0);
}
// ------------------------------------------------------------------ Amiga: queued Zorro II cycles at 7.09 MHz
struct Z { u32 a; u16 d; int be; bool wr; std::function<void(u16)> done; bool tas=false; }; static std::deque<Z> zq; static int zs=0; static double zt=0; static u16 zv; static int zcount;
// Z3CARD=1: the card sits in a Zorro III slot. It is put at 40000000; what is meant for 200000 goes there as Zorro III cycles, a step of theirs every 20 ns
static bool z3=false; static int z3s=0,z3w=0; static u64 z3cyc;
static bool z3_tick(){ if(!z3||(zq.empty()&&!z3s)) return false; Z&z=zq.front(); if(zs) return false; if(z.a>>19!=4){ if(z.a==0xE80048&&z.wr){ z.a=0xE80044; z.d=0x4000; z.be=3; } return false; }
  u32 a=0x40000000|(z.a&0x7ffff); static bool wr=false; if(z3s==0) wr=z.wr; int ds=z.a&2?z.be:z.be<<2;
  switch(z3s++){ case 0: t->z_ma=1; t->z_mad=a; t->z_a=((a>>2&63)<<1)|!z.tas; t->z_read=!wr; t->z_fc=5; break; case 1: t->z_fcs_n=0; z3w=0; break;
    case 2: t->z_ma=0; CHECK(!t->z_slave_n&&t->z_cinh,"Zorro III: no /SLAVE or /CINH for %08x",a); t->z_doe=1; if(wr){ t->z_md=1; t->z_mad=z.d|z.d<<16; } break;
    case 3: t->z_uds_n=!(ds&8); t->z_lds_n=!(ds&4); t->z_ds1_n=!(ds&2); t->z_ds0_n=!(ds&1); break;
    case 4: if(!t->z_dtack){ z3s=4; if(++z3w>200){ CHECK(false,"Zorro III: no /DTACK: %s %08x be %d tas %d, f_s %d gone %d done %d q %x hit %d t_s %d",wr?"write":"read",a,z.be,z.tas,t->rootp->board->u_z__DOT__f_s,t->rootp->board->u_z__DOT__gone3,t->rootp->board->u_z__DOT__done3,t->rootp->board->u_z__DOT__q,t->rootp->board->u_z__DOT__hit3,t->rootp->board->u_z__DOT__t_s); z3s=5; } } else zv=z.a&2?t->z3_ad:t->z3_ad>>16; break;
    case 5: t->z_fcs_n=t->z_uds_n=t->z_lds_n=t->z_ds1_n=t->z_ds0_n=1; t->z_md=t->z_doe=0; z3cyc++; break;
    case 6: t->z_read=1; z3s=0; zcount++; if(z.tas&&!wr){ auto f=z.done; f(zv); wr=true; z3s=7; break; } { t->z_a=2; auto f=z.done; u16 v=zv; zq.pop_front(); if(f) f(v); } break;
    case 7: z3s=1; t->z_ma=1; t->z_mad=a; t->z_a=((a>>2&63)<<1); t->z_read=0; break; }
  return true; }
static void amiga_tick(){                                                       // eight 70.5 ns half states per cycle
  if(z3_tick()) return;
  static double next=0; if(now*20.0<next) return; next=(next?next:now*20.0)+70.5; if(zq.empty()&&zs==0) return; Z&z=zq.front();
  switch(zs){ case 0: t->z_a=z.a>>1; t->z_read=!z.wr; break; case 1: break;
    case 2: t->z_as_n=0; if(!z.wr){t->z_uds_n=!(z.be&2);t->z_lds_n=!(z.be&1);} break; case 3: if(z.wr) t->z_do=z.d; t->z_doe=1; break;
    case 4: if(z.wr){t->z_uds_n=!(z.be&2);t->z_lds_n=!(z.be&1);} break; case 5: break; case 6: break;
    case 7: zv=t->z_di; CHECK(!t->z_slave_n,"no /SLAVE for %06x",z.a); if(z.tas){ t->z_uds_n=t->z_lds_n=1; break; } t->z_as_n=t->z_uds_n=t->z_lds_n=1; break; case 8: t->z_doe=0; break;
    // the second half of a TAS, in the same /AS: a tenth and later half states
    case 9: t->z_read=0; break; case 10: t->z_do=z.d; t->z_doe=1; break; case 11: t->z_uds_n=!(z.be&2); t->z_lds_n=!(z.be&1); break; case 12: case 13: break; case 14: t->z_as_n=t->z_uds_n=t->z_lds_n=1; break; case 15: t->z_doe=0; break; }
  if(zs==7&&z.tas){ zcount++; auto f=z.done; u16 v=zv; zs=9; f(v); return; }        // the answer brings the byte to write
  if(zs==15){ zs=8; }
  if(++zs==9){ zs=0; t->z_read=1; auto f=z.done; zcount++; u16 v=zv; zq.pop_front(); if(f) f(v); } }
static const u32 BASE=0x200000;
static void zw(u32 a,u16 d,int be=3){ zq.push_back({a,d,be,true,nullptr}); } static void zr(u32 a,int be,std::function<void(u16)> f){ zq.push_back({a,0,be,false,f}); }
// ZSOCK=path: the Amiga is another program, an emulator that sends every access of its 68000 to the card (amiga/patch_vamiga.py) with the time
// since the last one, but at most ZCAP ms (3) of it, or an idle Amiga would take for ever. This side goes on that long, does the cycle and answers with the data and /INT2, and the emulator waits.
static int zsock=-1; static struct { u32 op,a,d,be; double dt; } zrq; static u64 zdue; static bool zhave=false,zend=false; static u64 z_acc;
static void zanswer(u16 v){ static int an=getenv("ZLOG")?atoi(getenv("ZLOG")):0; if(an&&zrq.op==0){ an--; printf("  -> %04x\n",v); } u32 r[2]={v,(u32)t->z_int2}; if(write(zsock,r,8)!=8) zend=true; }
static void zread(){ if(recv(zsock,&zrq,sizeof zrq,MSG_WAITALL)!=(ssize_t)sizeof zrq){ zend=true; zhave=false; return; } zhave=true; static int lg=getenv("ZLOG")?atoi(getenv("ZLOG")):0; if(lg&&(zrq.op!=2)){ lg--; fflush(stdout); printf("%.3f ms: op %u %06x %04x be %u, %.0f us after the last\n",now/5e4,zrq.op,zrq.a,zrq.d,zrq.be,zrq.dt/1000); }  double d=zrq.dt/20; static double run=getenv("ZCAP")?atof(getenv("ZCAP"))*50000:150000; double cap=t->c_reset?2500:run; zdue=now+(u64)std::min(d,cap); z_acc++; }
static void zserve(){ if(zsock<0||zend||!zhave||now<zdue||!zq.empty()||zs) return; zhave=false;
  if(zrq.op==2){ zanswer(0); zread(); } else if(zrq.op==3) zq.push_back({zrq.a,0,(int)zrq.be,false,[](u16 v){ zanswer(v); zread(); CHECK(zend||(zrq.op==1&&zrq.a==zq.front().a),"TAS without its write"); zq.front().d=zrq.d; zq.front().tas=false; zhave=false; zq.front().done=[](u16){ zanswer(0); zread(); }; },true});
  else zq.push_back({zrq.a,(u16)zrq.d,(int)zrq.be,zrq.op==1,[](u16 v){ zanswer(v); zread(); }}); }
static void zlisten(const char*p){ unlink(p); int l=socket(AF_UNIX,SOCK_STREAM,0); sockaddr_un s{}; s.sun_family=AF_UNIX; strcpy(s.sun_path,p); bind(l,(sockaddr*)&s,sizeof s); listen(l,1); zsock=accept(l,0,0); zread(); }
static void z_reg(int r,u8 v){ zw(BASE+0x60000+0x1E000+r,v,1); }                 // Janus registers: odd bytes of the I/O view
// ------------------------------------------------------------------ the Pico 2, and a second opinion
// The bytes are taken off the wires as the Pico's PIO and DMA do and go into the firmware's own vga_core.c. Every
// access to VGA ports and memory also goes to tiny386's VGA (vga.c, from QEMU); what the 486 reads must be the same,
// and so must the picture. PICOERR=n spoils one byte in n on the wires, which must not show for longer than a second.
// In the VESA modes the lines are asked for in the rhythm of the HDMI output, all the time.
static bool vga_on=false; static VGAState*ref; static std::vector<u8> refram(1<<20), reffb(1024*768*4); static u64 pw_dots,pw_ctl,pw_bad; static int spoil=0; static u64 v_cmp; static std::string pngdir; static int shots,shots_bad;
static u8 vesa_fb[600][VGA_LINE_BYTES]; static u32 fb_at=VGA_FB, fb_bad, line_late; static vga_size vnow; static bool quiet=false;
static void pico_tick(){ static u64 twice=0; if(twice&&now>=twice){ twice=0; t->p_lreq=!t->p_lreq; } u8 pd=t->p_d; static bool c=false,k=false; static int vy=-1,vx=0; static u64 next=0; auto sp=[&](u8 b){ if(spoil&&(pw_dots+pw_ctl)%spoil==0){ pw_bad++; return (u8)(b^1<<((pw_dots+pw_ctl)/spoil%8)); } return b; };
  if(t->p_clk!=c){ c=t->p_clk; pw_dots++; u8 b=sp(pd); if(vnow.vesa){ if(vy>=0&&vx<vnow.bytes) vesa_fb[vy][vx]=b; vx++; } else if(fb_at<VGA_FB) vga_fb[fb_at++]=b; else fb_at++; }
  if(t->p_ctl!=k){ k=t->p_ctl; pw_ctl++; if(vga_ctl(sp(pd))){ if(!vnow.vesa&&!vnow.dark&&!vga_next.dark&&!vga_next.vesa&&vnow.dots==vga_next.dots&&vnow.h==vga_next.h&&fb_at!=vnow.dots*vnow.h) fb_bad++; if(!(vga_next.vesa&&vnow.vesa)){ vy=-1; next=now+3000; } vnow=vga_next; fb_at=0; } }
  if(vnow.vesa&&now>=next){ const hdmi_format*F=hdmi_for(vnow.w); int tot=F->front+F->sync+F->back+F->w, L=hdmi_lines(F); static int beam=0; if(vy>=0&&vx!=vnow.bytes&&quiet&&vnow.dots==(int)t->rootp->board->u_vid__DOT__x_w&&vnow.h==(int)t->rootp->board->u_vid__DOT__x_h*vnow.rep){ line_late++; static int nl=0; if(getenv("LATE")&&nl++<4000) printf("late %.2f ms: line %d of %d, %d of %d bytes, chip %dx%d bpp %d\n",now/50000.0,vy,vnow.h,vx,vnow.bytes,t->rootp->board->u_vid__DOT__x_w,t->rootp->board->u_vid__DOT__x_h,t->rootp->board->u_vid__DOT__x_bpp); } quiet=t->rootp->board->u_vid__DOT__x_en; vy=-1; beam=(beam+1)%L; if(beam<vnow.h&&beam%vnow.rep==0){ vy=beam/vnow.rep; vx=0; t->p_lreq=!t->p_lreq; if(beam==0) twice=now+3; }  next=now+(u64)(tot*500/F->mhz10); } }
static void save_ppm(const std::string&f,const std::vector<u32>&p,int w,int h){ FILE*o=fopen(f.c_str(),"wb"); fprintf(o,"P6 %d %d 255\n",w,h); for(u32 x:p){ u8 c[3]={(u8)(x>>16),(u8)(x>>8),(u8)x}; fwrite(c,1,3,o); } fclose(o); }
// One frame as main.c sends it, through a model of the HSTX command expander, then taken apart as a monitor does
static u8 v_cr[32]; static bool vesa=false; static bool gfx=false;
static void vga_shot(int n){ vga_size S; vga_frame(&S); const hdmi_format&F=*hdmi_for(S.w); int L=hdmi_lines(&F),top=(F.h-S.h)/2; static u32 store[HDMI_PREFIX+VGA_MAX_DOTS]; u32*line=store+HDMI_PREFIX; std::vector<u32> sym; std::vector<u8> de;
  auto send=[&](const u32*w,int k){ for(int i=0;i<k;){ u32 c=w[i++]; int m=c&0xfff; if((c&0xf000)==HSTX_RAW_REPEAT){ for(int j=0;j<m;j++){ sym.push_back(w[i]); de.push_back(0); } i++; } else if((c&0xf000)==HSTX_TMDS){ for(int j=0;j<m;j++){ if(!S.fmt) sym.push_back(w[i++]); else { sym.push_back(j&1?w[i]>>16|w[i]<<16:w[i]); i+=j&1; } de.push_back(1); } } else CHECK(false,"HSTX command %08x",c); } };
  for(int y=0;y<L;y++){ if(y>=F.h){ u32 b[HDMI_BLANK]; hdmi_blank(&F,hdmi_vsync(&F,y),b); send(b,HDMI_BLANK); } else { memset(line,0,VGA_MAX_DOTS*4); if(y>=top&&y<top+S.h) vga_line(&S,S.vesa?vesa_fb[(y-top)/S.rep]:vga_fb+(y-top)*S.bytes,line); hdmi_prefix(&F,line-HDMI_PREFIX); send(line-HDMI_PREFIX,HDMI_PREFIX+(S.fmt?F.w/2:F.w)); } }
  int tot=F.front+F.sync+F.back+F.w; CHECK(sym.size()==(size_t)tot*L&&tot==(F.w==640?800:F.w==720?858:1056),"HDMI frame size"); auto ctl=[](u32 x){ switch(x&1023){ case 0x354: return 0; case 0x0ab: return 1; case 0x154: return 2; case 0x2ab: return 3; } return -1; };
  std::vector<u32> pic; int badsync=0; auto ror=[](u32 x,int k){ return x>>k|x<<(32-k); }; hdmi_colour K=hdmi_colours(S.fmt); auto lane=[&](u32 x,int l){ int n=K.bits[l]; u32 v=ror(x,K.rot[l])&(0xff00>>n)&0xff; return v|v>>n; };
  for(int y=0;y<L;y++) for(int x=0;x<tot;x++){ u32 q=sym[y*tot+x]; bool d=de[y*tot+x], wd=y<F.h&&x>=tot-F.w, hs=(x>=F.front&&x<F.front+F.sync)!=(F.pos!=0), vs=hdmi_vsync(&F,y)!=(F.pos!=0); if(d!=wd) badsync++; else if(!d){ if(ctl(q)!=(hs?0:1)+(vs?0:2)||(q>>10&1023)!=0x354||(q>>20)!=0x354) badsync++; } else { u32 p=lane(q,2)<<16|lane(q,1)<<8|lane(q,0); if(y>=top&&y<top+S.h) pic.push_back(p); else if(p) badsync++; } }
  CHECK(!badsync,"HDMI timing: %d wrong symbols",badsync);
  int W=S.w,H=S.h; memset(reffb.data(),0,reffb.size()); vga_refresh(ref,[](void*,int,int,int,int){},0,1); int bad=-1; int ox=0,oy=0;
  auto rf=[&](int x,int y){ return *(u32*)&reffb[(y*1024+x)*4]&0xffffff; }; int tol=S.fmt?8:4; auto near=[tol](u32 a,u32 b){ for(int i=0;i<24;i+=8) if(abs((int)(a>>i&255)-(int)(b>>i&255))>tol) return false; return true; };
  // the reference puts its picture in the middle, and shows 200-line and 320-dot modes at its own size
  int bx0=1024,by0=768,bx1=-1,by1=-1; for(int y=0;y<768;y++) for(int x=0;x<1024;x++) if(rf(x,y)){ bx0=std::min(bx0,x);by0=std::min(by0,y);bx1=std::max(bx1,x);by1=std::max(by1,y); }
  for(int sx=1;sx<=2&&bad!=0;sx++) for(int sy=1;sy<=2&&bad!=0;sy++){ int px=(1024-W/sx)/2,py=(768-H/sy)/2; for(int dx=-9;dx<=9&&bad!=0;dx++) for(int dy=-1;dy<=1&&bad!=0;dy++){ if(bx1>=0&&(bx0<px+dx||bx1>=px+dx+W/sx||by0<py+dy||by1>=py+dy+H/sy)) continue; /* the window must hold everything the reference shows */ int b=0; for(int y=0;y<H;y+=1) for(int x=0;x<W;x++){ int qx=px+dx+x/sx,qy=py+dy+y/sy; if(!near(pic[y*W+x],rf(qx,qy))) b++; if(bad>=0&&b>=bad) goto next; } bad=b; ox=px+dx; oy=py+dy; next:; } }
  int cu=(v_cr[14]<<8|v_cr[15])-(v_cr[12]<<8|v_cr[13]),co=v_cr[1]+1,ch=(v_cr[9]&31)+1,bl=0;                                       // the cursor blinks, not in step with the reference's
  if(bad>0&&!gfx&&co>1){ int cw=W/co,cx=cu%co*cw,cy=cu/co*ch; for(int y=cy;y<cy+ch&&y<H;y++) for(int x=cx;x<cx+cw&&x<W;x++) if(!near(pic[y*W+x],rf(ox+x,oy+y))) bl++; if(bl==bad){ bad=0; printf("(the cursor is in its other phase) "); } }
  shots++; if(bad) shots_bad++; printf("picture %d: %d x %d%s in HDMI %d x %d, 60 Hz: %s (%d dots differ)\n",n,S.dots*(S.dbl?2:1),H,S.fmt==1?" x 15 bits":S.fmt==2?" x 16 bits":"",F.w,F.h,bad?"differs":"same as the reference",bad); fflush(stdout);
  if(!pngdir.empty()){ save_ppm(pngdir+"/vga"+std::to_string(n)+".ppm",pic,W,H); if(bad){ std::vector<u32> q; for(int y=0;y<768;y++) for(int x=0;x<1024;x++) q.push_back(rf(x,y)); save_ppm(pngdir+"/ref"+std::to_string(n)+".ppm",q,1024,768); } } }
static bool vport(u32 p){ return p==0x1ce||p==0x1cf||(p>=0x3c0&&p<=0x3cf&&p!=0x3c3)||(p>=0x3d4&&p<=0x3da)||(p>=0x3b4&&p<=0x3ba); }
// The reference lays the 256-colour mode out in one piece, a real VGA (and the card) uses every fourth address of each plane. So when a program goes
// over to mode X, what was there before differs, until it has been written: such cells are not compared, only counted (n_old).
static u8 fresh[65536], v_sr[8], v_gr[16]; static bool moved=false; static u64 n_old;
static u64 n_vmem;                                          // graphics mode; accesses to video memory
static void mirror(bool io,bool wr,u32 a,int n,u32 v){                          // v: what was written, or what the card answered
  if(!vga_on) return;
  static FILE*lg=getenv("VGALOG")?fopen(getenv("VGALOG"),"w"):0;                  // VGALOG=file: port writes, and memory accesses gathered into runs
  if(lg&&gfx&&(io?(vport(a)&&a!=0x3c8&&a!=0x3c9&&a!=0x3da):(a>=0xA0000&&a<0xC0000))){ static u32 ra=0,rl=0,rv=0; static int rn=0; static bool rw=false; static int st=0; static u64 rc=0;
    int step=(int)(a-rl); if(!io&&rc&&rw==wr&&rn==n&&(rc==1||step==st)){ if(rc==1) st=step; rl=a; rc++; }
    else { if(rc) fprintf(lg,"%s %05x..%05x step %d x%d, %llu times, first %x\n",rw?"write":"read",ra,rl,rc>1?st:0,rn,(unsigned long long)rc,rv); rc=0; if(io) fprintf(lg,"%s %x %0*x\n",wr?"out":"in",a,n*2,v); else { ra=rl=a; rn=n; rw=wr; rv=v; rc=1; } } if(io||errors) fflush(lg); }
  if(io&&(a==0x1ce||a==0x1cf)){ CHECK(n==2,"the display interface takes words"); static u32 ix,caps; if(wr){ vbe_write(ref,a-0x1ce,v); if(a==0x1ce) ix=v; else if(ix==4){ caps=v&2; if((v&1)&&!vesa&&!(v&0x80)) std::fill(refram.begin(),refram.end(),0); vesa=v&1; } } else { u32 x=vbe_read(ref,a-0x1ce); v_cmp++; if(a==0x1cf&&((caps&&ix>=1&&ix<=3)||ix==10||ix==7)) return; /* the limits are the card's own */ CHECK(x==(v&0xffff),"port %x: card %04x, reference %04x",a,v,x); } return; }
  if(io){ for(int i=0;i<n;i++) if(vport(a+i)){ u8 b=v>>(8*i); if(wr){ static u8 gi,si,ci; if(a+i==0x3d4) ci=b&31; if(a+i==0x3d5) v_cr[ci]=b; if(a+i==0x3ce) gi=b&15; if(a+i==0x3cf){ v_gr[gi]=b; if(gi==6) gfx=b&1; } if(a+i==0x3c4) si=b&7; if(a+i==0x3c5){ if(si==4&&((b^v_sr[4])&8)){ moved=true; memset(fresh,0,sizeof fresh); } v_sr[si]=b; } vga_ioport_write(ref,a+i,b); } else { u8 x=vga_ioport_read(ref,a+i); if(vesa) continue; /* there the reference changes registers of its own accord */ if(a+i!=0x3da&&a+i!=0x3ba&&a+i!=0x3c2){ v_cmp++; CHECK(x==b,"port %x: card %02x, reference %02x",a+i,b,x); } } } return; }
  if(vesa&&a>=0xE0000000&&a<0xE0100000){ n_vmem++; for(int i=0;i<n;i++){ u8 b=v>>(8*i),&x=refram[a+i-0xE0000000]; if(wr) x=b; else { v_cmp++; CHECK(x==b,"video memory %08x: card %02x, reference %02x",a+i,b,x); } } return; }
  if(a>=0xA0000&&a<0xC0000) n_vmem++; if(a>=0xA0000&&a<0xC0000) for(int i=0;i<n;i++){ u8 b=v>>(8*i); bool x4=v_sr[4]&8; u32 o=(a+i)&0xffff; if(wr){ if(!x4) fresh[o]|=v_sr[2]&15; vga_mem_write(ref,a+i-0xA0000,b); } else { u8 x=vga_mem_read(ref,a+i-0xA0000); if(moved&&gfx&&!x4&&!(fresh[o]>>(v_gr[4]&3)&1)){ n_old++; continue; } v_cmp++; CHECK(x==b,"video memory %05x: card %02x, reference %02x",a+i,b,x); } } }
// ------------------------------------------------------------------ one clock
static void tick(){
  isa_tick(); zserve(); amiga_tick(); t->clk=0; t->eval(); t->clk=1; t->eval(); now++; if(vga_on) pico_tick(); if(shot_at&&now>shot_at){ shot_at=0; vga_shot(shot_n); }
  static u8 fl=0; if(t->fights&~fl){ CHECK(false,"two drivers on one wire, group %02x",t->fights&~fl); fl|=t->fights; }
}
// ------------------------------------------------------------------ 486 pins and cache
// 8 KB, four ways of 128 sets, write-through, as in the DX2-66 and the DX4-120. EADS# drops a line. NOSNOOP=1 ignores EADS#, to
// prove that the tests would notice.
static struct { u32 tag[128][4]; u32 d[128][4][4]; u8 v[128][4]; u8 nx[128]; } ca; static u64 c_hit,c_fill,c_inv,c_eads; static bool nosnoop=false, nocache=false;
// BUSLOG=file: every memory cycle on the bus, 8 bytes each, for tools/l2study.cpp: address, and instructions since the last (12 bits), clocks (16), kind (4: line filled with
// code 0, with data 1, other read 2, write 3, EADS# 4)
static u64 insn=0; static void note(u32 a,u64 clocks,int kind){ static FILE*f=getenv("BUSLOG")?fopen(getenv("BUSLOG"),"wb"):0; static u64 li=0; if(!f) return; u32 c=clocks>65535?65535:clocks, d=insn-li>4095?4095:insn-li; li=insn; u32 q[2]={a,d<<20|c<<4|(u32)kind}; fwrite(q,8,1,f); }
static int look(u32 a){ int s=a>>4&127; for(int w=0;w<4;w++) if(ca.v[s][w]&&ca.tag[s][w]==a>>4) return w; return -1; }
static u32 pfa[4]={1,1,1,1}, pfd[4]; static int pfn;                              // the prefetch queue: not kept up to date, as in the real one
static void edge(){ bool e=!t->c_eads_n&&!t->c_reset; u32 a=t->c_ia<<4; tick();
  if(e){ CHECK(t->c_float,"EADS# while the 486 has the bus"); c_eads++; note(a,0,4); int w=look(a); if(w>=0&&!nosnoop){ ca.v[a>>4&127][w]=0; c_inv++; } } }
// BOFF#: off the bus in the next clock, whatever is going on; the caller starts its cycle again
static u64 c_boff,c_again; static void floated(){ c_boff++; t->c_float=1; t->c_ads_n=1; t->c_doe=0; t->c_blast_n=1; bool h; do{ h=!t->c_boff_n; edge(); if(t->c_reset) throw Reset(); }while(h); t->c_float=0; }
static void idle(int n){ while(n-->0){ if(t->c_reset) throw Reset(); bool h=!t->c_boff_n; edge(); if(h) floated(); } }
static bool filled; static u32 ln[4];
static u64 jw_n[4],jw_t[4];                                                // the 486 in the Janus window: how long its cycles take
extern "C" { int bus_lock=0; }                                              // set by the 486 core during XCHG
static u32 bus(bool mio,bool dc_,bool wr,u32 a,int be,u32 d,bool lock=false,bool want=false){ static bool nl=getenv("NOLOCK"); t->c_lock_n=nl||!(lock||bus_lock);
  again: if(t->c_reset) throw Reset(); bool h;
  static u64 t0; t0=now;
  t->c_a=a>>2; t->c_be_n=~be&15; t->c_mio=mio; t->c_dc=dc_; t->c_wr=wr; t->c_ads_n=0; t->c_blast_n=1; bool ken=!t->c_ken_n; h=!t->c_boff_n; edge(); if(h){ floated(); c_again++; goto again; }     // T1
  t->c_ads_n=1; if(wr){ t->c_do=d; t->c_doe=1; }
  u32 v; int w=0; filled=false; for(;;){ t->c_blast_n=!(want&&ken)?0:1; t->eval(); bool r=!t->c_brdy_n; v=t->c_di; bool k2=!t->c_ken_n; h=!t->c_boff_n; if(h){ edge(); floated(); c_again++; goto again; } if(r){ filled=want&&ken; ln[a>>2&3]=v; edge(); break; } ken=k2; edge(); if(++w>(vga_on?900000:40000)){ CHECK(false,"no BRDY#: a=%08x mio=%d dc=%d wr=%d",a,mio,dc_,wr); exit(1);} if(t->c_reset) throw Reset(); }
  if(mio&&a>=0xD0000&&a<0xE0000){ int k=(wr?2:0)|(be==15); jw_n[k]++; jw_t[k]+=now-t0; }
  if(filled) for(int k=1;k<4;k++){ int i=(a>>2&3)^k; t->c_a=(a>>4<<2)|i; t->c_blast_n=k!=3; w=0; for(;;){ t->eval(); bool r=!t->c_brdy_n; ln[i]=t->c_di; edge(); if(r) break; if(++w>9){ CHECK(false,"burst stopped"); exit(1);} } }
  t->c_blast_n=1; if(wr) t->c_doe=0;
  cyc[(mio<<2)|(dc_<<1)|wr]++;
  return v; }
static u32 rd32(u32 a,int be,bool code){                                           // a memory read as the 486 makes it: cache, then bus
  if(!t->c_a20m_n) a&=~0x100000u; int s=a>>4&127, w=look(a); if(w>=0){ c_hit++; return ca.d[s][w][a>>2&3]; }
  u64 t1=now; u32 v=bus(true,!code,false,a,be,0,false,!nocache); note(a,now-t1,filled?(code?0:1):2);
  if(filled){ c_fill++; for(w=0;w<4&&ca.v[s][w];w++); if(w==4) w=ca.nx[s]++&3; ca.v[s][w]=1; ca.tag[s][w]=a>>4; memcpy(ca.d[s][w],ln,16); }
  return v; }
static void wr32(u32 a,int be,u32 d){ if(!t->c_a20m_n) a&=~0x100000u; int w=look(a); if(w>=0) for(int i=0;i<4;i++) if(be>>i&1) ((u8*)&ca.d[a>>4&127][w][a>>2&3])[i]=d>>(8*i); u64 t1=now; bus(true,true,true,a,be,d); note(a,now-t1,3); }
static void mem_n(bool wr,u32 a,int n,u32&v,bool io=false){ u32 r=0; int got=0; while(got<n){ u32 x=a+got; int o=x&3, k=std::min(4-o,n-got); int be=((1<<k)-1)<<o; u32 m=(k==4)?~0u:((1u<<(8*k))-1);
    if(wr){ u32 d=((v>>(8*got))&m)<<(8*o); if(!io) for(auto&p:pfa) if(p==(x&~3)) p=1; if(io) bus(false,true,true,x&~3,be,d); else wr32(x&~3,be,d); } else r|=(((io?bus(false,true,false,x&~3,be,0):rd32(x&~3,be,false))>>(8*o))&m)<<(8*got); got+=k; } if(!wr) v=r; mirror(io,wr,a,n,v); }
u32 bus_rd(u32 a,int n){ u32 v=0; mem_n(false,a,n,v); return v; }
void bus_wr(u32 a,int n,u32 v){ mem_n(true,a,n,v); }
u32 bus_fetch(u32 a,int n){ u32 r=0; for(int i=0;i<n;i++){ u32 x=a+i,l=x&~3; int k; for(k=0;k<4;k++) if(pfa[k]==l) break; if(k==4){ k=pfn++&3; pfa[k]=1; pfd[k]=rd32(l,15,true); pfa[k]=l; } r|=((pfd[k]>>(8*(x&3)))&0xff)<<(8*i); } return r; }
static u8 ior8(void*,int p){u32 v=0;mem_n(false,p,1,v,true);return v;} static u16 ior16(void*,int p){u32 v=0;mem_n(false,p,2,v,true);return v;} static u32 ior32(void*,int p){u32 v=0;mem_n(false,p,4,v,true);return v;}
static void iow8(void*,int p,u8 d){u32 v=d;mem_n(true,p,1,v,true);} static void iow16(void*,int p,u16 d){u32 v=d;mem_n(true,p,2,v,true);} static void iow32(void*,int p,u32 d){u32 v=d;mem_n(true,p,4,v,true);}
static int ios_r(void*,int,uint8_t*,int,int){return 0;} static int ios_w(void*,int,uint8_t*,int,int){return 0;}
static int inta(void*){ bus(false,false,false,4,1,0,true); for(int i=0;i<8;i++){ CHECK(t->c_boff_n||i==0,"BOFF# inside an interrupt acknowledge"); edge(); } u32 v=bus(false,false,false,0,1,0,true); if(getenv("IRQLOG")) printf("%.1f us vector %02x\n",now/50.0,v&0xff); return v&0xff; }
// ------------------------------------------------------------------ Amiga's view of the screen
static bool shot_busy=false; static u8 shot[4000];
static void take_shot(std::function<void()> f){ if(vga_on){ for(int i=0;i<2000;i++){ u32 v=t->rootp->board->vram[(i*4)&0x1ffff]; shot[2*i]=v; shot[2*i+1]=v>>8; } f(); return; } shot_busy=true; for(int i=0;i<4000;i+=2) zr(BASE+0x10000+i,3,[i,f](u16 v){ shot[i]=v>>8; shot[i+1]=v; if(i==3998){ shot_busy=false; f(); } }); }
static std::string row(int y){ std::string s; for(int x=0;x<80;x++){ u8 c=shot[(y*80+x)*2]; s+=(c>=32&&c<127)?c:' '; } while(!s.empty()&&s.back()==' ') s.pop_back(); return s; }
static void print_shot(){ int last=24; while(last>0&&row(last).empty()) last--; puts(vga_on?"+--- the PC screen, as the Pico has it ---":"+--- the PC screen, read by the Amiga over Zorro ---"); for(int y=0;y<=last;y++) printf("| %s\n",row(y).c_str()); puts("+---"); }
static bool on_screen(const std::string&w){ for(int y=0;y<25;y++) if(row(y).find(w)!=std::string::npos) return true; return false; }
static std::vector<u8> slurp(const char*f){ std::vector<u8> v; FILE*h=fopen(f,"rb"); if(!h){ printf("cannot open %s\n",f); exit(2);} fseek(h,0,SEEK_END); v.resize(ftell(h)); rewind(h); if(fread(v.data(),1,v.size(),h)!=v.size()) exit(2); fclose(h); return v; }
// usage: cosim image.bin [-fd floppy] [-hd disk] [-ms simulated] [-wait text] [-keys scancodes -then text] [-wfd out] [-whd out]
int main(int argc,char**argv){
  Verilated::commandArgs(argc,argv); t=new Vboard; std::string want,keys,wfd,whd,then; u64 key_t=0; double ms=2000; int key_at=0;
  auto img=slurp(argv[1]); for(int i=2;i<argc-1;i+=2){ std::string o=argv[i]; if(o=="-fd") fdd=slurp(argv[i+1]); else if(o=="-hd") hdd=slurp(argv[i+1]); else if(o=="-ms") ms=atof(argv[i+1]); else if(o=="-wait") want=argv[i+1]; else if(o=="-keys") keys=argv[i+1]; else if(o=="-whd") whd=argv[i+1]; else if(o=="-then") then=argv[i+1]; else if(o=="-wfd") wfd=argv[i+1]; }
  ide.C=hdd.size()/512/16/63; auto*r=t->rootp; CHECK(img.size()==262148,"image size %zu",img.size()); for(size_t i=0;i<img.size();i++) r->board->flash[i]=img[i];
  for(u32 i=0;i<2097152u*NBANKS;i++) r->board->ram[i]=0xA5A5A5A5u^i;
  t->c_ads_n=1; t->jp_vga_n=getenv("VGA")!=0; vga_on=t->jp_vga_n; if(getenv("PICOERR")) spoil=atoi(getenv("PICOERR")); if(getenv("SHOTS")) pngdir=getenv("SHOTS"); vga_reset(); ref=vga_init((char*)refram.data(),1<<20,reffb.data(),1024,768); std::fill(refram.begin(),refram.end(),0); t->z_as_n=t->z_uds_n=t->z_lds_n=1; t->z_read=1; t->z_cfgin_n=0; t->z_rst_n=0; t->i_iochrdy=1; t->i_iocs16_n=t->i_memcs16_n=1; t->i_irq=1;
  z3=getenv("Z3CARD")!=nullptr; t->z3_bus=z3; t->jp_z2_n=t->z_fcs_n=t->z_ds1_n=t->z_ds0_n=t->z_berr_n=1; t->z_ma=t->z_md=0; t->jp_n=1; t->jp_io_n=!getenv("JP2"); t->c_blast_n=1; t->c_ferr_n=1; t->c_lock_n=1; nosnoop=getenv("NOSNOOP"); nocache=getenv("NOCACHE"); t->clk=1; t->eval();
  if(getenv("FAST")) r->board->u_cpu__DOT__u_c__DOT__u_r__DOT__mem[0x3f]=1;   // Bochs BIOS: no boot menu pause
  for(int i=0;i<600;i++) tick(); t->z_rst_n=1;
  // the Amiga: autoconfig, colour display and keyboard on, buffer at D0000, then release the PC
  if(getenv("ZSOCK")){ for(int i=0;i<140000;i++) tick(); zlisten(getenv("ZSOCK")); while(t->c_reset&&!zend){ tick(); } } else {
  zr(0xE80000,3,[](u16 v){ CHECK((v>>12)==(z3?0x8:0xC),"autoconfig type nibble %x",v>>12); }); zw(0xE8004A,(BASE>>16&15)<<12); zw(0xE80048,(BASE>>20)<<12);
  for(int i=0;i<4;i++) tick();
  while(!zq.empty()) tick(); CHECK(!t->z_cfgout_n,"not configured"); for(int i=0;i<140000;i++) tick();   // shared RAM clears itself
  z_reg(0x1ff7,(vga_on?0:0x10)|0x40); z_reg(0x1ff9,0x00); z_reg(0x1ffd,0xff-1); zr(BASE+0x60000+0x1E000+0x1ff5,1,nullptr); while(!zq.empty()) tick(); }
  CPU_CB*cb; cpu=cpui386_new(4,(char*)0x1000,1ll<<32,&cb); cb->io=0; cb->pic=0; cb->pic_read_irq=inta; cb->io_read8=ior8; cb->io_write8=iow8; cb->io_read16=ior16; cb->io_write16=iow16; cb->io_read32=ior32; cb->io_write32=iow32; cb->io_read_string=ios_r; cb->io_write_string=ios_w;
  u64 end=(u64)(ms*50000), next_shot=0; bool found=false; int resets=0; u64 n_pg=0,n_v86=0; double release=0;
  bool stop=false; if(zsock>=0&&!vga_on) next_shot=~0ull;
  while(!stop&&now<end&&errors<40){
    t->c_ads_n=1; t->c_doe=0; t->c_float=0; for(auto&p:pfa) p=1;
    u64 t0=now; while(t->c_reset){ tick(); if(zend) break; if(zsock<0&&now-t0>20000000){ printf("the 486 never came out of reset\n"); return 1; } }
    tick(); resets++; memset(&ca,0,sizeof ca); if(!release) release=now/50000.0; try{ idle(20); }catch(Reset&){ continue; } cpui386_reset(cpu); hook_top(cpu); bool halted=false;
    try { while(!stop&&now<end&&errors<40){ if(zend){ stop=true; break; }
      hook_intr(cpu,t->c_intr);
      if(hook_halted(cpu)&&!(t->c_intr&&hook_if(cpu))){ if(!halted){ bus(false,false,true,0,4,0); halted=true; } if(!hook_if(cpu)&&zsock<0){ printf("halted for good at %04x:%04x\n",hook_cs(cpu),hook_ip(cpu)); stop=true; } idle(50); }
      else { halted=false;
        // TRAP=1: the last steps before the program counter first leaves the places where programs live, for finding out why something crashed
        static bool trap=getenv("TRAP"); if(trap){ static u32 ring[4096][6]; static u32 rn=0; u32 c=hook_cs(cpu),i=hook_ip(cpu),l=c*16+(i&0xffff); u32*r=ring[rn++&4095]; r[0]=c;r[1]=i;r[2]=hook_reg(cpu,0);r[3]=hook_reg(cpu,3);r[4]=hook_reg(cpu,2);r[5]=hook_reg(cpu,4);
          u32 v6=t->rootp->board->ram[6]; if((l>=0xA0000&&l<0xC0000)||(l<0x400&&l>0)||(v6>>16<0x9f00&&l==(v6>>16)*16+(v6&0xffff))){ trap=false; printf("TRAP at %04x:%04x, %.3f ms; cs:ip ax bx dx sp before it\n",c,i,now/5e4); for(u32 k=rn>1500?rn-1500:0;k<rn;k++){ u32*q=ring[k&4095]; printf("T %04x:%04x %04x %04x %04x %04x\n",q[0],q[1]&0xffff,q[2]&0xffff,q[3]&0xffff,q[4]&0xffff,q[5]&0xffff); } fflush(stdout); } }
        cpui386_step(cpu,1); insn++; if((insn&3)==0) idle(1); if(hook_paging(cpu)){ n_pg++; if(hook_v86(cpu)) n_v86++; } }
      // SHOTEVERY=ms: while a graphics mode is on, stop the 486 now and then until the Pico has caught up, and compare the pictures
      static const double every=getenv("SHOTEVERY")?atof(getenv("SHOTEVERY")):0; static u64 nx=0,sec=0; static int k=0;
      if(every&&vga_on&&gfx&&now>nx){ idle(3000000); printf("%.0f ms, %llu video memory accesses: ",now/50000.0,(unsigned long long)n_vmem); vga_shot(++k); nx=now+(u64)(every*50000); }
      // GKEYS=ms:scancode,...: keys typed by the Amiga that long after the graphics mode came on
      { static std::vector<std::pair<u64,int>> gk; static bool rd=false; static u64 g0=0; static size_t gi=0; if(!rd){ rd=true; if(const char*e=getenv("GKEYS")) for(const char*c=e;*c;){ char*q; double m=strtod(c,&q); if(*q!=':') break; int sc=strtol(q+1,&q,16); gk.push_back({(u64)(m*50000),sc}); c=*q==','?q+1:q; } }
        if(gfx&&!g0) g0=now; if(g0&&gi<gk.size()&&now>g0+gk[gi].first){ printf("%.0f ms: the Amiga sends key %02x\n",now/50000.0,gk[gi].second); z_reg(0x1fff,gk[gi++].second); } }
      if(every&&now>sec){ sec=now+25000000; printf("%.1f s: cs:ip %04x:%08x, %d disk commands, %llu million instructions, text mode %d\n",now/5e7,hook_cs(cpu),hook_ip(cpu),ide.cmds,(unsigned long long)insn/1000000,!gfx); fflush(stdout); }
      if(getenv("TRACE")&&insn%atoi(getenv("TRACE"))==0) printf("%.2f ms %04x:%04x\n",now/50000.0,hook_cs(cpu),hook_ip(cpu));
      // keys: scan codes in hex, typed by the Amiga 5 ms apart once the first text has been seen
      if(key_t&&key_at<(int)keys.size()&&now>key_t+250000){ key_t=now; z_reg(0x1fff,strtol(keys.substr(key_at,2).c_str(),0,16)); key_at+=2; }
      if(now>next_shot&&!shot_busy&&zq.empty()){ next_shot=now+(want.empty()?5000000:1000000); take_shot([&]{ static u64 lp=0; if(getenv("SHOW")&&now-lp>25000000){ lp=now; printf("--- %.0f ms, cs:ip %04x:%04x, POST %02x, DMA %d, fdc dor %02x irq %d\n",now/50000.0,hook_cs(cpu),hook_ip(cpu),t->post,dma_cycles,fdc.dor,fdc.irq); print_shot(); if(zsock>=0){ auto*b=t->rootp->board; auto jb=[&](int i){ return (i&1?b->u_br__DOT__u_j__DOT__u_ram__DOT__lane__BRA__1__KET____DOT__u__DOT__mem:b->u_br__DOT__u_j__DOT__u_ram__DOT__lane__BRA__0__KET____DOT__u__DOT__mem)[(i&0xffff)>>1]; };
          auto line=[&](const char*n,int o,int k){ printf("%s %04x:",n,o); for(int i=0;i<k;i++) printf(" %02x",jb(o+i)); puts(""); }; line("table",0,0x46); line("requests",0x46,64); line("params",0x86,64); int sv=jb(0x86+28)|jb(0x87+28)<<8; if(sv<0x4000) line("services",sv,40); for(int k=0;k<4;k++){ int q=jb(sv+0x22)|jb(sv+0x23)<<8; for(int j=0;j<=k&&q<0x4000;j++){ if(j==k) line("service",q,52); q=jb(q+0x1c)|jb(q+0x1d)<<8; } }
          printf("last from the Amiga: op %u %06x %04x\n",zrq.op,zrq.a,zrq.d); }  fflush(stdout); } if(!want.empty()&&!shot_at&&on_screen(want)){ if(then.empty()){ found=true; stop=true; } else { want=then; then=""; key_t=now; } } }); }
    } } catch(Reset&){ printf("[%.1f ms: the PC was reset]\n",now/50000.0); if(resets>20) break; } }
  zq.clear(); if(zs){ while(zs) { zq.push_back({BASE,0,3,false,nullptr}); while(!zq.empty()) amiga_tick(),tick(); } }
  take_shot([]{}); while(shot_busy) tick(); if(getenv("DUMP")){ u32 d=strtoul(getenv("DUMP"),0,16)>>2; for(int i=0;i<64;i++) printf("%s%08x",i%8?" ":"\n  ",r->board->ram[d+i*(i<32?1:1)+(i<32?0:96)]); puts(""); printf("ide st %02x err %02x left %d pos %d\n",ide.st,ide.err,ide.left,ide.pos); }
  if(vga_on&&spoil){ spoil=0; shots_bad=0; try{ idle(60000000); }catch(Reset&){} puts("1.2 s after the last spoiled word:"); vga_shot(98); }
  for(int k=0;k<4;k++) if(jw_n[k]>100) printf("Janus window, 486 %s %s: %llu cycles, %.0f ns each\n",k&2?"writes":"reads",k&1?"longs":"bytes and words",(unsigned long long)jw_n[k],jw_t[k]*20.0/jw_n[k]);
  { try{ idle(3000); }catch(Reset&){} auto*b=t->rootp->board; int n=0; if(b->u_cpu__DOT__cp_ok) for(int w=0x2000;w<0xF000;w++){   // the CPU FPGA's copy of the shared memory against the real one
      int m=b->u_br__DOT__u_j__DOT__u_ram__DOT__lane__BRA__0__KET____DOT__u__DOT__mem[w]|b->u_br__DOT__u_j__DOT__u_ram__DOT__lane__BRA__1__KET____DOT__u__DOT__mem[w]<<8, c=w&1?b->u_cpu__DOT__u_cp__DOT__lane__BRA__2__KET____DOT__m[w>>1]|b->u_cpu__DOT__u_cp__DOT__lane__BRA__3__KET____DOT__m[w>>1]<<8:b->u_cpu__DOT__u_cp__DOT__lane__BRA__0__KET____DOT__m[w>>1]|b->u_cpu__DOT__u_cp__DOT__lane__BRA__1__KET____DOT__m[w>>1]<<8; if(m!=c&&++n<4) printf("word %04x: %04x, the copy has %04x\n",w,m,c); }
    CHECK(b->u_cpu__DOT__cp_ok&&n==0,"the copy of the shared memory: in use %d, %d words differ",b->u_cpu__DOT__cp_ok,n); if(!n) puts("the copy of the shared memory is right"); }
  if(getenv("LAST")) vga_shot(99); print_shot(); if(then.empty()&&!want.empty()&&on_screen(want)) found=true; CHECK(t->fights==0,"fights %02x",t->fights); if(!wfd.empty()){ FILE*f=fopen(wfd.c_str(),"wb"); fwrite(fdd.data(),1,fdd.size(),f); fclose(f); }
  if(!whd.empty()){ FILE*f=fopen(whd.c_str(),"wb"); fwrite(hdd.data(),1,hdd.size(),f); fclose(f); }
  printf("%.1f ms simulated, 486 released at %.1f ms, %llu instructions\n",now/50000.0,release,(unsigned long long)insn);
  if(zsock>=0) printf("%llu accesses by the emulated Amiga\n",(unsigned long long)z_acc); if(z3) printf("%llu Zorro III cycles\n",(unsigned long long)z3cyc);
  printf("cycles: %llu code, %llu memory read, %llu memory write, %llu I/O read, %llu I/O write, %llu interrupt acknowledge\n",(unsigned long long)cyc[4],(unsigned long long)cyc[6],(unsigned long long)cyc[7],(unsigned long long)cyc[2],(unsigned long long)cyc[3],(unsigned long long)cyc[0]);
  printf("cache: %llu hits, %llu lines filled, %llu EADS#, %llu lines dropped\n",(unsigned long long)c_hit,(unsigned long long)c_fill,(unsigned long long)c_eads,(unsigned long long)c_inv);
  if(n_pg) printf("paging: %llu instructions with it on, %llu of them in virtual 8086 mode; %llu page table walks\n",(unsigned long long)n_pg,(unsigned long long)n_v86,(unsigned long long)hook_walks);
  if(n_old) printf("%llu reads of cells not written since the 256-colour mode were not compared\n",(unsigned long long)n_old);
  if(vga_on){ printf("VGA: %llu reads agree with the reference, %llu dots and %llu other bytes to the Pico, %llu spoiled; pictures of the wrong length %u, lines late %u; bus taken back %llu times, %llu cycles restarted\n",(unsigned long long)v_cmp,(unsigned long long)pw_dots,(unsigned long long)pw_ctl,(unsigned long long)pw_bad,fb_bad,line_late,(unsigned long long)c_boff,(unsigned long long)c_again); CHECK(!shots_bad,"%d pictures differ",shots_bad); }
  printf("ISA: %d cycles, %d DMA transfers, %d refreshes; Zorro: %d cycles; POST code %02x; %d PC reset(s)\n",isa_cycles,dma_cycles,refreshes,zcount,t->post,resets);
  if(!want.empty()&&!found) { printf("FAIL: never saw \"%s\"\n",want.c_str()); errors++; }
  printf(errors?"FAILED: %d errors\n":"PASS\n",errors); return errors!=0; }
