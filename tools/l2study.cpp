// What would a cache behind the 486's own be worth? Replays a log of its memory cycles (BUSLOG=file full/sim/obj/cosim ...) through caches of several sizes, at 40 MHz.
// g++ -O2 -o l2study tools/l2study.cpp; l2study LOG [part of the log to leave out at the start, 0-1]
#include <cstdio>
#include <cstdint>
#include <vector>
#include <cstdlib>
typedef uint32_t u32; typedef uint64_t u64;
struct C{ int kb,ways,line; std::vector<u32> tag; std::vector<u32> age; u64 hit=0,miss=0,inv=0; int sets; u32 t=0;
 C(int k,int w,int l=16):kb(k),ways(w),line(l){ sets=k*1024/16/w; tag.assign(sets*w,~0u); age.assign(sets*w,0);} 
 int f(u32 l){ u32 s=l%sets; for(int i=0;i<ways;i++) if(tag[s*ways+i]==l) return s*ways+i; return -1; }
 void rd(u32 l){ int i=f(l); t++; if(i>=0){hit++; age[i]=t; return;} miss++; u32 s=l%sets; int b=0; for(int k=1;k<ways;k++) if(age[s*ways+k]<age[s*ways+b]) b=k; tag[s*ways+b]=l; age[s*ways+b]=t; }
 void dma(u32 l){ int i=f(l); if(i>=0){tag[i]=~0u; age[i]=0; inv++;} } };
int main(int c,char**v){ FILE*f=fopen(v[1],"rb"); double skip=c>2?atof(v[2]):0; fseek(f,0,SEEK_END); u64 n=ftell(f)/8; rewind(f); u64 start=n*skip;
 std::vector<C> cs; for(int k:{4,8,16,24*0+32,64,128,256}) for(int w:{1,2,4}) cs.emplace_back(k,w);
 u64 cnt[5]={},clk[5]={},ins=0,ram_w=0,ram_wc=0,vid_w=0,vid_wc=0,hist[40]={}; static u32 b[1<<17]; u64 i=0; size_t g;
 while((g=fread(b,8,1<<16,f))) for(size_t j=0;j<g;j++,i++){ u32 a=b[2*j],q=b[2*j+1]; int k=q&15; u32 ck=q>>4&65535;
  if(i==start) for(auto&x:cs) x.hit=x.miss=x.inv=0;
  bool on=i>=start; if(on){ cnt[k]++; clk[k]+=ck; ins+=q>>20; }
  if(k<2) for(auto&x:cs) x.rd(a>>4); else if(k==4) for(auto&x:cs) x.dma(a>>4);
  else if(k==3&&on){ bool vid=(a>=0xA0000&&a<0x100000)||a>=0xE0000000; if(vid){vid_w++;vid_wc+=ck;} else {ram_w++;ram_wc+=ck; hist[ck<39?ck:39]++;} } }
 const char*nm[]={"code fills","data fills","other reads","writes","EADS"}; printf("%llu records, %llu instructions\n",(unsigned long long)(n-start),(unsigned long long)ins);
 for(int k=0;k<5;k++) printf("  %-12s %10llu, %.2f clocks each (first word for fills)\n",nm[k],(unsigned long long)cnt[k],cnt[k]?(double)clk[k]/cnt[k]:0);
 printf("  writes to SRAM %llu (%.2f clocks), to video/window %llu (%.2f)\n",(unsigned long long)ram_w,(double)ram_wc/ram_w,(unsigned long long)vid_w,(double)vid_wc/(vid_w?vid_w:1));
 double fills=cnt[0]+cnt[1]; double bus=clk[2]+clk[3]+clk[0]+clk[1];
 for(auto&x:cs){ double h=x.hit/(double)(x.hit+x.miss); double s=2*x.hit; printf("%4d KB %d-way: hit %5.1f %%  saves %.2f %% of bus time, whole machine: %.2f %% (DX2-66 about), %.2f %% (bus-bound limit)\n",x.kb,x.ways,100*h,100*s/bus,100*s/(ins*0.9+bus),100*s/(ins*.45+bus)); } }
