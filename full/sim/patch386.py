# Turns tiny386's CPU core into one that does all its memory traffic through bus_rd/bus_wr/bus_fetch.
import sys,re
s=open(sys.argv[1]).read()
hook='''
extern u32 bus_rd(u32 a,int n); extern void bus_wr(u32 a,int n,u32 v); extern u32 bus_fetch(u32 a,int n);
#define pload8(c,a)  ((u8)bus_rd(a,1))
#define pload16(c,a) ((u16)bus_rd(a,2))
#define pload32(c,a) ((u32)bus_rd(a,4))
#define pstore8(c,a,v)  bus_wr(a,1,v)
#define pstore16(c,a,v) bus_wr(a,2,v)
#define pstore32(c,a,v) bus_wr(a,4,v)
'''
i=s.index('static inline void pstore32(CPUI386 *cpu, uword addr, u32 val)',s.index('u8 *mem = (u8 *) cpu->phys_mem;')); 
i=s.index('#endif',i)+len('#endif\n'); s=s[:i]+hook+s[i:]
a=s.index('static bool IRAM_ATTR peek8(CPUI386'); b=s.index('/* insts decode && execute */')
f=s[a:b]
for n in (8,16,32): f=f.replace('pload%d(cpu, '%n,'(u%d)bus_fetch('%n).replace(')bus_fetch(',')bus_fetch(')
f=re.sub(r'\(u(\d+)\)bus_fetch\((.*?)\);',lambda m:'(u%s)bus_fetch(%s, %d);'%(m[1],m[2],int(m[1])//8),f)
s=s[:a]+f+s[b:]
# paging: the page tables are read and marked over the bus too; a page is marked dirty once per TLB entry; 32 entries, as in a 486
def r(a,b):
    global s; assert s.count(a)==1,(s.count(a),a); s=s.replace(a,b)
i=s.index('#define tlb_size 256'); i=s.rindex('#if',0,i); j=s.index('#endif',i)+6; s=s[:i]+'#define tlb_size 32'+s[j:]
r('u8 *ppte;','u8 *ppte; u32 pa; bool dirty;')
r('mem[base_addr + i * 4] |= 1 << 5; // accessed','if (!(pde & 32)) pstore32(cpu, base_addr + i * 4, pde | 32);')
r('mem[base_addr2 + j * 4] |= 1 << 5; // accessed','if (!(pte & 32)) pstore32(cpu, base_addr2 + j * 4, pte | 32);')
r('ent->ppte = &(mem[base_addr2 + j * 4]);','ent->pa = base_addr2 + j * 4; ent->dirty = pte >> 6 & 1; hook_walks++;')
r('*(ent->ppte) |= 1 << 6; // dirty','if (!ent->dirty) { pstore8(cpu, ent->pa, pload8(cpu, ent->pa) | 64); ent->dirty = true; }')
r('static unsigned tlb_gen;','unsigned long long hook_walks; static unsigned tlb_gen;')
s=s.replace('usleep(1);','')
# XCHG with memory: LOCK# from the read to the write
r('uword tmp = lb(b); \\\n\tsb(b, la(a)); \\','extern int bus_lock; bus_lock = 1; uword tmp = lb(b); \\\n\tsb(b, la(a)); \\'); r('\tsa(a, tmp);\n#define XCHGb','\tsa(a, tmp); bus_lock = 0;\n#define XCHGb')
s+='''
int  hook_halted(CPUI386 *c){return c->halt;} int hook_if(CPUI386 *c){return (c->flags&IF)!=0;}
void hook_intr(CPUI386 *c,int v){c->intr=v;}  void hook_top(CPUI386 *c){c->seg[SEG_CS].base=0xffff0000;}
u32 hook_cs(CPUI386 *c){return c->seg[SEG_CS].sel;} u32 hook_ip(CPUI386 *c){return c->ip;} int hook_paging(CPUI386 *c){return c->cr0>>31;}
int hook_v86(CPUI386 *c){return (c->flags&VM)!=0;}
u32 hook_reg(CPUI386 *c,int i){return c->gprx[i].r32;}
'''
open(sys.argv[2],'w').write(s)
