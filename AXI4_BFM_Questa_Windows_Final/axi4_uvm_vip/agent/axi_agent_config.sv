class axi_agent_config #(`AXI_VIP_PARAMS) extends uvm_object;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::addr_t addr_t;
  typedef util_t::id_t id_t;
  typedef util_t::user_t user_t;
  typedef axi_slave_memory_model #(`AXI_VIP_ARGS) memory_t;
  uvm_active_passive_enum is_active=UVM_ACTIVE;
  bit is_master=1;
  virtual axi_if #(`AXI_VIP_ARGS) vif;
  int unsigned max_outstanding_reads=16, max_outstanding_writes=16;
  // Pending sequencer-ingress descriptors, separate from on-wire credits.
  int unsigned max_pending_reads=16, max_pending_writes=16;
  int unsigned w_buffer_beats=1024;
  bit random_valid_delays, random_ready, random_response_latency;
  int unsigned valid_delay_min=0, valid_delay_max=3;
  int unsigned awready_probability=80, wready_probability=75, arready_probability=80;
  int unsigned bready_probability=80, rready_probability=75;
  bit hold_aw, hold_w, hold_ar, hold_b, hold_r;
  bit bready_after_valid, rready_after_valid;
  bit reorder_enable, r_interleave, use_id_latency;
  // Bounded lifetime for a slave response-policy descriptor that matches no
  // queued transaction. Prevents a mis-specified policy from accumulating.
  int unsigned policy_timeout_cycles = 512;
  int unsigned fixed_b_latency=2, fixed_r_latency=2, min_response_latency=0, max_response_latency=12;
  int unsigned id_latency[id_t];
  addr_t memory_base='0, error_base='0;
  longint unsigned memory_size=65536, error_size=0;
  logic [7:0] initial_byte='0;
  bit clear_memory_on_reset=1, exclusive_enable=1, error_enable;
  bit error_on_reads=1, error_on_writes=1;
  logic [1:0] error_response=AXI_SLVERR;
  user_t buser_pattern='0, ruser_pattern='0;
  axi_inject_e inject=AXI_INJECT_NONE; // isolated checker tests only
  memory_t mem;
  `uvm_object_param_utils(axi_agent_config #(`AXI_VIP_ARGS))
  function new(string name="axi_agent_config");
    super.new(name);
    mem=memory_t::type_id::create("mem");
  endfunction
  function void configure_memory(addr_t base, longint unsigned n, logic [7:0] fill=0);
    memory_base=base; memory_size=n; initial_byte=fill;
    mem.configure(base,n,fill);
  endfunction
  function int unsigned response_latency(id_t id, bit wr);
    if (use_id_latency && id_latency.exists(id)) return id_latency[id];
    if (random_response_latency) return $urandom_range(max_response_latency,min_response_latency);
    return wr ? fixed_b_latency : fixed_r_latency;
  endfunction
  function int unsigned valid_delay(int unsigned fallback=0);
    return random_valid_delays ? $urandom_range(valid_delay_max,valid_delay_min) : fallback;
  endfunction
  function bit ready(bit hold, int unsigned percent);
    return !hold && (!random_ready || percent>=100 || (percent>0 && $urandom_range(99)<percent));
  endfunction
  function void validate();
    if (vif==null || max_outstanding_reads==0 || max_outstanding_writes==0 ||
        max_pending_reads==0 || max_pending_writes==0 || w_buffer_beats<256 ||
        min_response_latency>max_response_latency || valid_delay_min>valid_delay_max ||
        !(error_response inside {AXI_SLVERR,AXI_DECERR}))
      `uvm_fatal("AXI_CFG","Missing VIF or invalid outstanding/pending/buffer/delay/error settings")
  endfunction
endclass
