class axi_slave_memory_model #(`AXI_VIP_PARAMS) extends uvm_object;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::addr_t addr_t;
  typedef util_t::wide_t wide_t;
  typedef util_t::data_t data_t;
  typedef util_t::mask_t mask_t;
  localparam int LANES=DATA_WIDTH/8;
  addr_t base_address='0;
  longint unsigned size_bytes=65536;
  logic [7:0] default_read_data='0;
  protected logic [7:0] mem[addr_t];
  `uvm_object_param_utils(axi_slave_memory_model #(`AXI_VIP_ARGS))
  function new(string name="axi_slave_memory_model"); super.new(name); endfunction
  function void configure(addr_t base,longint unsigned n,logic [7:0] fill=0);
    base_address=base; size_bytes=n; default_read_data=fill; clear();
  endfunction
  function bit contains(wide_t a);
    return (a>>ADDR_WIDTH)==0 && util_t::in_range(a,base_address,size_bytes);
  endfunction
  function logic [7:0] read_byte(wide_t a);
    addr_t key;
    key=addr_t'(a);
    if (contains(a) && mem.exists(key)) return mem[key];
    return default_read_data;
  endfunction
  function void write_byte(wide_t a,logic [7:0] value);
    if (contains(a)) mem[addr_t'(a)]=value;
  endfunction
  function void write_beat(wide_t a,data_t d,mask_t s);
    wide_t base;
    base=util_t::aligned(a,LANES);
    for (int j=0;j<LANES;j++) if(s[j]) write_byte(base+wide_t'(j),d[8*j+:8]);
  endfunction
  function data_t read_beat(wide_t a,mask_t s);
    data_t d;
    wide_t base;
    base=util_t::aligned(a,LANES); d='0;
    for(int j=0;j<LANES;j++) if(s[j]) d[8*j+:8]=read_byte(base+wide_t'(j));
    return d;
  endfunction
  function void clear(); mem.delete(); endfunction
endclass
