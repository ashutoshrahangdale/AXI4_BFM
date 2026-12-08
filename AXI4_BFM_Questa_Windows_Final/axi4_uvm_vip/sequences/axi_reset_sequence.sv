`AXI_SEQUENCE_BEGIN(axi_reset_during_transaction_seq,axi_base_sequence)
  task body();
    item_t t,rsp;
    int n,accepted;
    after_reset(); tick(3); pulse_reset(); round_trip(make_item(1,addr_t'('h1100)));
    for(int mode=0;mode<6;mode++) begin
      n=1;
      case(mode)
        0: cfg.slave_cfg.hold_aw=1;
        2: cfg.master_cfg.hold_b=1;
        3: cfg.slave_cfg.hold_ar=1;
        5: begin cfg.master_cfg.hold_b=1; cfg.master_cfg.hold_r=1; end
        default: ;
      endcase
      tick(3);
      case(mode)
        0,2: submit(make_item(1,addr_t'('h1200)));
        1: begin t=make_item(1,addr_t'('h1300),0,12); t.w_valid_delay[1]=12; submit(t); end
        3: submit(make_item(0,addr_t'('h1400)));
        4: submit(make_item(0,addr_t'('h1400),0,12));
        5: begin
          for(int i=0;i<DEMO_ID_COUNT;i++) begin
            submit(make_item(1,addr_t'('h1500+LANES*i),id_t'(i)));
            submit(make_item(0,addr_t'('h1600+LANES*i),id_t'(i),4));
          end
          n=2*DEMO_ID_COUNT;
        end
        default: ;
      endcase
      for(int k=0;k<120;k++) begin
        tick();
        case(mode)
          0: if(vif.mon_cb.AWVALID && !vif.mon_cb.AWREADY) break;
          1: if(vif.mon_cb.WVALID && vif.mon_cb.WREADY && !vif.mon_cb.WLAST) break;
          2: if(vif.mon_cb.BVALID && !vif.mon_cb.BREADY) break;
          3: if(vif.mon_cb.ARVALID && !vif.mon_cb.ARREADY) break;
          4: if(vif.mon_cb.RVALID && vif.mon_cb.RREADY && !vif.mon_cb.RLAST) break;
          5: if(k>=24 && vif.mon_cb.BVALID && vif.mon_cb.RVALID) break;
          default: ;
        endcase
        if(k==119) `uvm_fatal("AXI_RESET_CASE","Reset trigger condition did not occur")
      end
      pulse_reset();
      cfg.slave_cfg.hold_aw=0; cfg.slave_cfg.hold_ar=0;
      cfg.master_cfg.hold_b=0; cfg.master_cfg.hold_r=0;
      accepted=0;
      repeat(n) begin
        take(rsp);
        if(rsp.aborted && rsp.resp.size()==0) accepted++;
        else `uvm_error("AXI_RESET_ABORT","Expected an explicit abort with no protocol response")
      end
      if(accepted!=n) `uvm_error("AXI_RESET_ABORT","Incorrect number of aborted requests")
      // Same numeric ID and address immediately after reset release.
      round_trip(make_item(1,addr_t'('h1200),0,1,FULL_SIZE,AXI_INCR,byte'(mode+8'hb0)));
    end
  endtask
endclass
