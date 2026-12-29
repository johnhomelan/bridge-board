#!/usr/bin/env python3
# Does the bench notice? Plants one fault at a time in the Verilog and runs tb_full.v until something fails. Needs Icarus Verilog.
import subprocess,os,shutil,sys,time
R=os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); D=R+'/build/full/fault'
C,B,D8,V,P='full/rtl/fpga_cpu.v','full/rtl/fpga_bridge.v','full/rtl/dma8237.v','full/rtl/vga.v','full/rtl/pic8259.v'
M=[(C,"BURST: if (at40 & ~bwait) bwait <= 1; else","BURST:",'no extra clock in a burst at 40 MHz'),
(C,"cpu_eads_n <= cpu_reset;","cpu_eads_n <= 1;",'cache not told of DMA writes'),
(C,"if (hw == 13) bs <= B_OFF;","if (hw == 3) bs <= B_OFF;",'EADS# too early after BOFF#'),
(C,"hit & (~rom_hit | qwr)","hit",'KEN# late for the ROM copy'),
(C,"if (qwr & ~rom_hit) we_p","if (qwr) we_p",'ROM copy writable'),
(C,"cpu_a20m_n <= a20 | vecph","cpu_a20m_n <= 1",'no A20 gate'),
(C,"(stepodd | aio_hit) ? resp_d[15:8] : resp_d[7:0]","resp_d[7:0]",'odd byte lane'),
(C,"if (hw == 1) abuf_to_cpu <= 1;","if (hw == 0) abuf_to_cpu <= 1;",'address buffers turned too early'),
(C,"ilock <= qa[2];","ilock <= 0;",'bus taken inside an interrupt acknowledge'),
(C,"want_rst | swr) &","want_rst) &",'keyboard reset ignored'),
(C,"cold <= want_rst;","cold <= 0;",'chipset not reset with the 486'),
(C,"assign lbe_n = own ? ~obe : 4'bz;","assign lbe_n = own ? 4'b0000 : 4'bz;",'DMA writes whole words'),
(C,"else qd[15:0] <= resp_d; end","else qd[15:0] <= {resp_d[7:0], resp_d[15:8]}; end",'bytes swapped from ISA'),
(C,"wire v_room = (shadow[11:8] == 0);","wire v_room = 1;",'VGA on over a BIOS at E0000'),
(C,"if (~cpu_blast_n) vrd <= 0;","",'video read flag stuck'),
(C,"ps[0] && m_rd != pat","0 && m_rd != pat",'empty memory bank believed'),
(D8,"i_tc <= last","i_tc <= 0",'no TC'),
(D8,"cc[c] <= ccc - 1'b1","cc[c] <= ccc",'count stuck'),
(D8,"cca[0] ? 2'b10 : 2'b01","2'b01",'DMA to odd addresses'),
(D8,"if (cm[2]) begin","if (0) begin",'no auto-initialise'),
(D8,"{cp[7:1], cca, 1'b0}","{cp, cca}",'word channel address'),
(D8,"cm[3] ? cca - 1'b1 : cca + 1'b1","cca + 1'b1",'no counting down'),
(B,"if (m_dma) begin restart <= 1; p_wait <= 1; end","if (0) begin end",'stale DRQ'),
(B,"wire wait_w = ~z_read & ~dph;","wire wait_w = 0;",'Zorro write before its data'),
(B,"dph  <= aoff & as_s[1];","dph  <= as_s[1];",'Zorro buffers overlap'),
(B,"if (tick == 16'h4000) begin p_irq <= 1; p_drq <= 1; end","",'interrupt lines not repeated'),
(B,"lkr[1] & ~as_s[0]","lkr[1]",'locked read in the middle of a TAS'),
(B,"pwe <= ~(wlk & clob);","pwe <= 1;",'locked write over a lock given back'),
(B,"pww & (~as_s[0] | (dph & am_a != pa))","pww",'486 writes in the middle of a TAS'),
(C,"qlk ? 4'd9 :","0 ? 4'd9 :",'LOCK# not used'),
(C,"if ((owr == 0) & (&oz)) begin","if (1) begin",'copy read before the own write is in it'),
(C,"wire m_mda = jstat[3]","always @(posedge clk) if (~rst) cp_ok <= 1; wire m_mda = jstat[3]",'copy believed before it is complete'),
(C,"& ~qwr & ~qlk & cp_ok;","& ~qwr & cp_ok;",'locked read from the copy'),
(C,"cp_nx <= 1; st <= CAPT;","st <= CAPT;",'copy read a clock early in a burst'),
(B,"else if (~e_idle) ;","else if (0) ;",'an answer overtakes a write'),
(B,"if (am_we & copied(am_a)) begin eh_am <= 1;","if (am_we & copied(am_a) & ~eh_pc) begin eh_am <= 1;",'a write of the Amiga not said'),
(B,"lka <= ra[16:1]; pps <= 0; end","lka <= ra[16:1]; end",'locked read counted as a write'),
(B,"rsh[1] & ~rdirty & ~eh_am & ~eh_pc & ~(am_we && am_a == rfa)","rsh[1]",'refresh over a fresh write'),
(B,"if (ready & ~rdy_l) begin all <= 1;","if (0) begin all <= 1;",'copy not said again after a reset'),
(P,"win < low(isr)","1'b1",'interrupt priority'),
(P,"casc ? v2 : v1","v1",'cascade vector'),
(V,"if (qpop) qr <= qr + 1'b1;","if (qpop & (qr[4:0] != 31)) qr <= qr + 1'b1;",'write queue wraps wrongly'),
(V,"wbe <= sr[2][3:0]; end","wbe <= 4'hF; end",'plane mask ignored'),
(V,"if (rh) rf[rh_r] <= rh_d;","",'registers not sent again to the Pico'),
(V,"(qn != 0) ? E_SET : work;","work;",'a read overtakes queued writes'),
('full/rtl/link.v',"n <= N - 1; end end","n <= N - 2; end end",'link length'),
('isa/rtl/isa_master.v',"aen <= dma;","aen <= 0;",'no AEN'),
('full/rtl/chipset.v',"am3 & ~taken[3]","1'b0",'Amiga interrupt too short')]
S=['full/sim/tb_full.v','full/sim/board.v']+['full/rtl/'+f for f in sorted(os.listdir(R+'/full/rtl'))]+['isa/rtl/isa_master.v']+['rtl/'+f for f in('z2_janus.v','z2_autoconfig.v','janus_regs.v','janus_ram.v')]
SET=[(4,1,2,0),(1,0,1,0),(1,1,2,1300000),(1,2,1,0)]     # banks, VGA, speed, CPU FPGA late by
missed=0; pick=sys.argv[1:]
for f,a,b,n in M:
    if pick and not any(p in n for p in pick): continue
    shutil.rmtree(D,ignore_errors=True)
    for p in S: os.makedirs(D+'/'+os.path.dirname(p),exist_ok=True); shutil.copy(R+'/'+p,D+'/'+p)
    s=open(D+'/'+f).read()
    if a not in s: print('NOT PLANTED',n); missed+=1; continue
    open(D+'/'+f,'w').write(s.replace(a,b,1)); hit=None
    for bk,vg,sp,late in SET:
        subprocess.run(['iverilog','-g2012',f'-Ptb.BANKS={bk}',f'-Ptb.VGA={vg}',f'-Ptb.TC={late}','-o','t']+S,cwd=D,check=True,stderr=subprocess.DEVNULL)
        q=subprocess.Popen(['timeout','200','vvp','t',f'+speed={sp}'],cwd=D,stdout=subprocess.PIPE,text=True); ok=False
        for l in q.stdout:
            if l.startswith('FAIL'): hit=l.strip()[:70]; break
            ok|=l.startswith('PASS')
        q.kill(); q.wait()
        if hit or not ok: hit=hit or 'bench never finished'; break
    print(('caught  ' if hit else 'MISSED  ')+n+(': '+hit if hit else ''),flush=True); missed+=not hit
print('missed',missed)
