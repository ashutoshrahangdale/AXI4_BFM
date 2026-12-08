// Independent address oracle: calculate transfer slots by division and count
// byte addresses, not by the driver's bit-mask alignment or lane formula.
class axi_reference_model #(`AXI_VIP_PARAMS) extends uvm_object;
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t;
  typedef axi_env_config #(`AXI_VIP_ARGS) cfg_t;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::addr_t addr_t;
  typedef util_t::wide_t wide_t;
  typedef util_t::id_t id_t;
  localparam int LANES=DATA_WIDTH/8;
  typedef struct packed { bit known; logic [7:0] value; } cell_t;
  typedef struct packed { wide_t first_byte,last_byte; } span_t;
  protected cell_t cells[addr_t];
  protected item_t exclusive_reservation[id_t];
  cfg_t cfg;
  `uvm_object_param_utils(axi_reference_model #(`AXI_VIP_ARGS))
  function new(string name="axi_reference_model"); super.new(name); endfunction
  function span_t transfer(item_t t,int beat);
    wide_t slot, first_slot, wrap_slots, wrap_slot0, n;
    span_t s;
    n=wide_t'(2**int'(t.size)); first_slot=wide_t'(t.addr)/n; slot=first_slot;
    case(t.burst)
      AXI_INCR: slot=first_slot+wide_t'(beat);
      AXI_WRAP: begin
        wrap_slots=wide_t'(t.beats()); wrap_slot0=(first_slot/wrap_slots)*wrap_slots;
        slot=wrap_slot0+(first_slot-wrap_slot0+wide_t'(beat)) % wrap_slots;
      end
      default: ;
    endcase
    s.first_byte=slot*n; s.last_byte=(slot+1)*n-1;
    if(beat==0 || t.burst==AXI_FIXED) s.first_byte=wide_t'(t.addr);
    return s;
  endfunction
  function span_t footprint(item_t t);
    span_t s, beat_span;
    s=transfer(t,0);
    if(t.burst==AXI_INCR) begin beat_span=transfer(t,t.beats()-1); s.last_byte=beat_span.last_byte; end
    if(t.burst==AXI_WRAP) begin
      for(int i=1;i<t.beats();i++) begin
        beat_span=transfer(t,i);
        if(beat_span.first_byte<s.first_byte) s.first_byte=beat_span.first_byte;
        if(beat_span.last_byte>s.last_byte) s.last_byte=beat_span.last_byte;
      end
    end
    return s;
  endfunction
  function bit intersects(span_t a,span_t b);
    return a.first_byte<=b.last_byte && b.first_byte<=a.last_byte;
  endfunction
  function bit contains(span_t s,wide_t a);
    return a>=s.first_byte && a<=s.last_byte;
  endfunction
  virtual function logic [1:0] map_resp(span_t s,bit wr);
    wide_t range_first,range_end;
    range_first=wide_t'(cfg.reference_base); range_end=range_first+wide_t'(cfg.reference_size);
    if(cfg.reference_size==0 || s.first_byte<range_first || s.last_byte>=range_end) return AXI_DECERR;
    range_first=wide_t'(cfg.slave_cfg.error_base);
    range_end=range_first+wide_t'(cfg.slave_cfg.error_size);
    if(cfg.slave_cfg.error_enable && cfg.slave_cfg.error_size!=0 &&
       (wr?cfg.slave_cfg.error_on_writes:cfg.slave_cfg.error_on_reads) &&
       s.last_byte>=range_first && s.first_byte<range_end) return cfg.slave_cfg.error_response;
    return AXI_OKAY;
  endfunction
  virtual function wide_t canonical_address(wide_t a); return a; endfunction
  function cell_t read_cell(wide_t a);
    cell_t c;
    a=canonical_address(a);
    c.known=cfg.reference_default_known; c.value=cfg.reference_default_byte;
    if(!util_t::in_range(a,cfg.reference_base,cfg.reference_size) || (a>>ADDR_WIDTH)!=0) c.known=0;
    else if(cells.exists(addr_t'(a))) c=cells[addr_t'(a)];
    return c;
  endfunction
  function void invalidate_reservation(wide_t a);
    id_t clear_ids[$];
    item_t t;
    span_t reserved_bytes;
    foreach(exclusive_reservation[id]) begin
      t=exclusive_reservation[id]; reserved_bytes.first_byte=wide_t'(t.addr);
      reserved_bytes.last_byte=reserved_bytes.first_byte+wide_t'(t.beats()*(2**int'(t.size))-1);
      if(contains(reserved_bytes,a)) clear_ids.push_back(id);
    end
    foreach(clear_ids[i]) exclusive_reservation.delete(clear_ids[i]);
  endfunction
  function void write_bytes(item_t t,bit know_data);
    span_t s;
    cell_t c;
    wide_t bus_base,a;
    for(int i=0;i<t.data.size();i++) begin
      s=transfer(t,i); bus_base=(s.first_byte/LANES)*LANES;
      for(int j=0;j<LANES;j++) if (t.strb[i][j]===1 && contains(s,bus_base+wide_t'(j))) begin
        a=canonical_address(bus_base+wide_t'(j));
        if((a>>ADDR_WIDTH)!=0 || !util_t::in_range(a,cfg.reference_base,cfg.reference_size)) continue;
        c.known=know_data; c.value=t.data[i][j*8+:8]; cells[addr_t'(a)]=c;
        if(cfg.ram_profile) invalidate_reservation(bus_base+wide_t'(j));
      end
    end
  endfunction
  function logic [1:0] execute_write(item_t t);
    logic [1:0] code;
    bit matched;
    code=map_resp(footprint(t),1);
    if(code!=AXI_OKAY) return code;
    if(t.lock && cfg.slave_cfg.exclusive_enable) begin
      matched=exclusive_reservation.exists(t.id) && t.exclusive_match(exclusive_reservation[t.id]);
      if(!matched) return AXI_OKAY;
      exclusive_reservation.delete(t.id);
      code=AXI_EXOKAY;
    end
    write_bytes(t,1); return code;
  endfunction
  function bit reserve_read(item_t t);
    if(t.lock && cfg.slave_cfg.exclusive_enable && map_resp(footprint(t),0)==AXI_OKAY) begin
      exclusive_reservation[t.id]=t; return 1;
    end
    return 0;
  endfunction
  function void forget_span(span_t s);
    cell_t unknown_cell;
    wide_t canonical;
    unknown_cell='0;
    for(wide_t a=s.first_byte; a<=s.last_byte; a++) begin
      canonical=canonical_address(a);
      if((canonical>>ADDR_WIDTH)==0 && util_t::in_range(canonical,cfg.reference_base,cfg.reference_size)) cells[addr_t'(canonical)]=unknown_cell;
    end
  endfunction
  function void reset(bit clear_data);
    exclusive_reservation.delete(); if(clear_data) cells.delete();
  endfunction
endclass
