#!/usr/bin/env python3
# Does the bench notice? Plants one fault at a time in the Verilog and runs tb_full.v until something fails. Needs Icarus Verilog.
# One more needs real delays and is caught by timing.sh at 40 MHz: cw <= lc_hit without wq, the line cache's tag looked at a clock too soon after a quick write.
import subprocess,os,re,shutil,sys,time
R=os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); D=R+'/build/full/fault'+str(os.getpid())
C,B,D8,V,P,H,Z,J='full/rtl/fpga_cpu.v','full/rtl/fpga_bridge.v','full/rtl/dma8237.v','full/rtl/fpga_video.v','full/rtl/pic8259.v','full/rtl/vga_host.v','full/rtl/fpga_zorro.v','full/rtl/janus_port.v'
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
(C,"ps[0] && m_rd != pat","0 && m_rd != pat",'empty memory bank believed'),
(D8,"i_tc <= last","i_tc <= 0",'no TC'),
(D8,"cc[c] <= ccc - 1'b1","cc[c] <= ccc",'count stuck'),
(D8,"cca[0] ? 2'b10 : 2'b01","2'b01",'DMA to odd addresses'),
(D8,"if (cm[2]) begin","if (0) begin",'no auto-initialise'),
(D8,"{cp[7:1], cca, 1'b0}","{cp, cca}",'word channel address'),
(D8,"cm[3] ? cca - 1'b1 : cca + 1'b1","cca + 1'b1",'no counting down'),
(B,"if (m_dma) begin restart <= 1; p_wait <= 1; end","if (0) begin end",'stale DRQ'),
(B,"if (tick == 16'h4000) begin p_irq <= 1; p_drq <= 1; end","",'interrupt lines not repeated'),
(B,"lkr[1] & ~am_busy","lkr[1]",'locked read in the middle of a TAS'),
(B,"pwe <= ~(wlk & clob);","pwe <= 1;",'locked write over a lock given back'),
(B,"pww & (~am_busy | (am_known & (am_at != pa[16:2])))","pww",'486 writes in the middle of a TAS'),
(C,"qlk ? 4'd9 :","0 ? 4'd9 :",'LOCK# not used'),
(C,"if ((owr == 0) & (&oz)) begin","if (1) begin",'copy read before the own write is in it'),
(C,"wire m_mda = jstat[3]","always @(posedge clk) if (~rst) cp_ok <= 1; wire m_mda = jstat[3]",'copy believed before it is complete'),
(C,"& ~qwr & ~qlk & cp_ok;","& ~qwr & cp_ok;",'locked read from the copy'),
(C,"cp_nx <= 1; st <= v_hit","st <= v_hit",'copy read a clock early in a burst'),
(B,"else if (~e_idle) ;","else if (0) ;",'an answer overtakes a write'),
(C,"if (i_req & ~i_ack & ~lk_busy & ~lk_v) begin","if (i_req & ~i_ack & ~lk_busy & ~lk_v & (st != STEP)) begin",'486 and DMA wait for each other'),
(B,"if (am_we & copied(am_a)) begin eh_am <= 1;","if (am_we & copied(am_a) & (eqn == 0)) begin eh_am <= 1;",'a write of the Amiga not said'),
(B,"lka <= ra[16:1]; pps <= 0; end","lka <= ra[16:1]; end",'locked read counted as a write'),
(B,"rsh[1] & ~rdirty & ~eh_am & ~eh_pc & ~(am_we && am_a == rfa)","rsh[1]",'refresh over a fresh write'),
(B,"if (ready & ~rdy_l) begin all <= 1;","if (0) begin all <= 1;",'copy not said again after a reset'),
(P,"win < low(isr)","1'b1",'interrupt priority'),
(P,"casc ? v2 : v1","v1",'cascade vector'),
(V,"wbe <= sr[2][3:0]; end\n            p2_v","wbe <= 4'hF; end\n            p2_v",'plane mask ignored'),
(V,"assign r_now = memr & ~clr & (wn == 0) & ~p1_v & ~p2_v & ~rs;","assign r_now = memr & ~clr & ~rs;",'a read overtakes queued writes'),
(V,"room <= (used < (1 << QB) - 8);","room <= 1;",'video queue overflows'),
(V,"if (~rhold & ~v_sel) dr_ <= 3'b111; end","dr_ <= 3'b111; end",'a held answer goes onto the bus all the same'),
(V,"if (lw == 0) begin lw <= 9; l1st <= 0; end else l1st <= 1;","if (lw == 0) begin lw <= 9; l1st <= 0; end",'first line not told apart'),
(V,"if (mm[0]) macc","if (0) macc",'pitch multiplier') if 0 else (V,"x_lfb ? oa[19:16] : x_bank","x_bank",'linear window ignores its upper address'),
(Z,"(z_d[15:8] == base[31:24])","1'b1",'Zorro III address half decoded'),
(Z,"(quick | (t_s[2] & t_s[1]))","1'b1",'Zorro III write before its strobes'),
(Z,"wire quick = rd3 & (a3[18:17] != 3);","wire quick = 0;",'(harmless: slower reads)') if 0 else (Z,"dt3 <= rd3 ? up3 : done3;","dt3 <= f_s[1];",'/DTACK before the data'),
(Z,"lk3 <= match3 & ~z_al[1];","lk3 <= 0;",'/LOCK ignored'),
(Z,"if (~z_lds_n | s48) pcfg <= 1;","pcfg <= 0;",'Zorro III address never taken'),
(Z,"on3 & rd3 & up3 & z_doe & z_berr_n","hit3 & rd3 & up3 & z_doe & z_berr_n",'(same)') if 0 else (Z,"assign am_oe_n = ~(r3 | (~am_out & ~av & ~turn));","assign am_oe_n = 0;",'address buffers stay on while they turn'),
(J,"am_at = off[16:2]","am_at = 0",'the PC told of the wrong word'),
(J,"be2 <= c1[3:2];","be2 <= 2'b11;",'bytes of the second word'),
(H,"((lanes == 4'hF) | th) ? lanes : 4'h0)","lanes)",'a byte makes a whole word valid in the copy'),
(H,"wire same = (tag == {1'b1, bk});","wire same = tag[3];",'banks mixed up in the copy'),
(H,"(t & tmem & twr & ~flat)","1'b0",'planar write leaves the copy as it was'),
(H,"tb & (pk ? 4'hF : mask)","tb",'plane mask ignored in the copy'),
(C,"if (st == VWAIT) begin v_sel <= 1; vp <= 1; end","if (st == VWAIT) begin vp <= 1; end",'video chip not told that the bus is taken'),
(C,"else if ((bs == B_ACC) & mem_we & m_ok) begin","else if (0) begin",'line cache: DMA does not throw the line out'),
(C,"~at40 | wq) cw <= lc_hit;","~at40 | wq) cw <= 0;",'line cache: a write passes it by'),
(C,"~at40 | wq) cw <= lc_hit;","~at40 | wq) cw <= 1;",'line cache: a write goes into whatever line is there'),
(C,"cwb <= qwr ? pend : 4'b1111;","cwb <= 4'b1111;",'line cache: byte enables ignored'),
(C,"cw <= 1; tw <= (fk == 1); end","cw <= 1; tw <= (fk == 1); tv <= 1; end",'line cache: half a line counts as one'),
(C,"tw <= (fk == 1); end","end",'line cache: the old line stays while the new one comes in'),
(C,"cb <= ~rom_hit;","cb <= 1;",'(harmless: the ROM copy is never read as a line)') if 0 else (C,"cwa <= {qa[13:4], qa[3:2] ^ fk};","cwa <= {qa[13:4], qa[3:2] + fk};",'line cache: words kept in the wrong order'),
(C,"begin sr_oe_n <= 1; wp <= 2; st <= LC; end","begin wp <= 2; st <= LC; end",'line cache: SRAM not switched off'),
(C,"wp <= at40 ? 2 : 3; fh <= 1;","wp <= 3; fh <= 1;",'line cache: words skipped at 40 MHz'),
(C,"~cpu_a31 & ((lh[24:16] < 9'h00A)","~cpu_a31 & ((lh[24:16] < 9'h010)",'quick write at 40 MHz: also into the BIOS copy and shared memory'),
(C,"late & cpu_wr & cpu_mio & ~cpu_a31","late & cpu_wr & ~cpu_a31",'quick write at 40 MHz: ports taken for memory'),
(C,"cb <= 1; fast <= 1; vecph","cb <= 0; fast <= 1; vecph",'quick write at 40 MHz: not put into the line cache'),
('full/rtl/line_cache.v',"(tq == {1'b1, a[24:14]})","(tq[10:0] == a[24:14])",'line cache: empty lines taken for full'),
('full/rtl/line_cache.v',"(tq == {1'b1, a[24:14]})","({tq[11], tq[9:0]} == {1'b1, a[23:14]})",'line cache: one address bit missing from the tag'),
('full/rtl/link.v',"n <= N - 1; end end","n <= N - 2; end end",'link length'),
('isa/rtl/isa_master.v',"aen <= dma;","aen <= 0;",'no AEN'),
('full/rtl/chipset.v',"am3 & ~taken[3]","1'b0",'Amiga interrupt too short')]
S=['full/sim/tb_full.v','full/sim/board.v']+['full/rtl/'+f for f in sorted(os.listdir(R+'/full/rtl')) if not f.endswith('_top.v')]+['isa/rtl/isa_master.v']+['rtl/'+f for f in('janus_regs.v','janus_ram.v')]
SET=[(4,1,2,0,0),(1,0,1,0,1),(1,0,1,0,0),(1,1,1,0,0),(1,1,2,1300000,0)]     # banks, VGA, speed, CPU FPGA late by, Zorro III
missed=0; pick=sys.argv[1:]; part=[int(p[1:]) for p in pick if re.fullmatch(r'\+\d+',p)]; pick=[p for p in pick if p[0]!='+']      # words from the names pick faults; +N starts at the Nth, from 0
for f,a,b,n in M[part[0] if part else 0:]:
    if pick and not any(p in n for p in pick): continue
    shutil.rmtree(D,ignore_errors=True)
    for p in S: os.makedirs(D+'/'+os.path.dirname(p),exist_ok=True); shutil.copy(R+'/'+p,D+'/'+p)
    s=open(D+'/'+f).read()
    if a not in s: print('NOT PLANTED',n); missed+=1; continue
    open(D+'/'+f,'w').write(s.replace(a,b,1)); hit=None
    for bk,vg,sp,late,z3 in ([SET[1]]+SET if f in(Z,J) else SET):
        subprocess.run(['iverilog','-g2012',f'-Ptb.BANKS={bk}',f'-Ptb.VGA={vg}',f'-Ptb.TC={late}',f'-Ptb.Z3={z3}','-o','t']+S,cwd=D,check=True,stderr=subprocess.DEVNULL)
        q=subprocess.Popen(['timeout','400','vvp','t',f'+speed={sp}'],cwd=D,stdout=subprocess.PIPE,text=True); ok=False
        for l in q.stdout:
            if l.startswith('FAIL'): hit=l.strip()[:70]; break
            ok|=l.startswith('PASS')
        q.kill(); q.wait()
        if hit or not ok: hit=hit or 'bench never finished'; break
    print(('caught  ' if hit else 'MISSED  ')+n+(': '+hit if hit else ''),flush=True); missed+=not hit
print('missed',missed)
