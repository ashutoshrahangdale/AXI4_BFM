`timescale 1ns/1ps
`include "axi_vip_defs.svh"
package axi_math_unit_pkg;
  `include "axi_math.svh"
endpackage

module axi_geometry_case #(parameter int DW=32)(output bit done=0);
  import axi_math_unit_pkg::*;
  typedef axi_util #(DW,64,4,0) m;
  localparam int L=DW/8, S=$clog2(L);
  typedef logic [L-1:0] mask_t;
  typedef logic [80:0] wide_t;
  initial begin
    int start_addr,step,aligned0,expected_byte,offset,word,lo,hi;
    mask_t expected;
    for(int sz=0;sz<=S;sz++) begin
      step=2**sz;
      for(int offset0=0;offset0<2*L;offset0++) begin
        start_addr='h880+offset0; aligned0=(start_addr/step)*step;
        for(int b=0;b<2;b++) begin
          if(!m::legal_geometry(64'(start_addr),3,3'(sz),2'(b),0)) $fatal(1,"legal burst rejected DW=%0d",DW);
          for(int i=0;i<4;i++) begin
            expected_byte=(i==0 || b==0)?start_addr:aligned0+i*step;
            if(m::beat_address(64'(start_addr),3,3'(sz),2'(b),i)!==wide_t'(expected_byte)) $fatal(1,"FIXED/INCR address DW=%0d",DW);
            word=(expected_byte/L)*L; lo=expected_byte; hi=((expected_byte/step)+1)*step-1;
            expected='0;
            for(int addr=lo;addr<=hi;addr++) expected[addr-word]=1;
            if(m::beat_strobe(64'(start_addr),3,3'(sz),2'(b),i)!==expected) $fatal(1,"FIXED/INCR lane mask DW=%0d",DW);
          end
        end
      end
      for(int len=2;len<=16;len*=2) begin
        for(int slot=0;slot<len;slot++) begin
          start_addr='h2000+slot*step;
          if(!m::legal_geometry(64'(start_addr),8'(len-1),3'(sz),AXI_WRAP,0)) $fatal(1,"legal wrap rejected DW=%0d",DW);
          offset=slot;
          for(int i=0;i<len;i++) begin
            expected_byte='h2000+offset*step;
            if(m::beat_address(64'(start_addr),8'(len-1),3'(sz),AXI_WRAP,i)!==wide_t'(expected_byte)) $fatal(1,"WRAP address DW=%0d",DW);
            expected='0;
            for(int j=0;j<step;j++) expected[(expected_byte+j)%L]=1;
            if(m::beat_strobe(64'(start_addr),8'(len-1),3'(sz),AXI_WRAP,i)!==expected) $fatal(1,"WRAP lane mask DW=%0d",DW);
            offset=(offset+1==len)?0:offset+1;
          end
        end
      end
    end
    if(!m::legal_geometry('hfff,0,3'(S),AXI_INCR,0) || m::beat_strobe('hfff,0,3'(S),AXI_INCR,0)!==(mask_t'(1)<<(L-1))) $fatal(1,"single unaligned page-edge clipping DW=%0d",DW);
    if(m::legal_geometry('hfff,1,3'(S),AXI_INCR,0)) $fatal(1,"4KiB crossing not rejected DW=%0d",DW);
    if(!m::legal_geometry('h1000,255,3'((S>4)?4:S),AXI_INCR,0)) $fatal(1,"legal max INCR rejected DW=%0d",DW);
    if(S>4 && m::legal_geometry('h1000,255,3'(S),AXI_INCR,0)) $fatal(1,"full wide max INCR crosses 4KiB DW=%0d",DW);
    if(m::legal_geometry('h2000,16,0,AXI_FIXED,0) || m::legal_geometry('h2001,3,1,AXI_WRAP,0)) $fatal(1,"invalid FIXED/WRAP accepted DW=%0d",DW);
    if(m::legal_geometry('h2000,2,1,AXI_INCR,1) || m::legal_geometry('h2008,7,1,AXI_INCR,1)) $fatal(1,"invalid exclusive geometry accepted DW=%0d",DW);
    if(!m::legal_geometry(64'hffffffffffffffff,0,0,AXI_INCR,0) || m::legal_geometry(64'hffffffffffffffff,1,0,AXI_INCR,0)) $fatal(1,"64-bit address overflow misclassified DW=%0d",DW);
    $display("AXI_GEOMETRY PASS DATA_WIDTH=%0d",DW); done=1;
  end
endmodule

module axi_geometry_tb;
  wire [3:0] ok;
  axi_geometry_case #(32)  w0(ok[0]);
  axi_geometry_case #(64)  w1(ok[1]);
  axi_geometry_case #(128) w2(ok[2]);
  axi_geometry_case #(256) w3(ok[3]);
  initial begin wait(&ok); $finish; end
  initial begin #1ns; $fatal(1,"Geometry test failed to complete"); end
endmodule
