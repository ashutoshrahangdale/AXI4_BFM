// Included by axi_vip_pkg.sv.
class axi_seq_item #(`AXI_VIP_PARAMS) extends uvm_sequence_item;
  typedef axi_util #(`AXI_VIP_ARGS) util_t;
  typedef util_t::addr_t addr_t;
  typedef util_t::id_t id_t;
  typedef util_t::data_t data_t;
  typedef util_t::mask_t mask_t;
  typedef util_t::user_t user_t;
  localparam int LANES=DATA_WIDTH/8;

  rand bit is_write;
  rand addr_t addr;
  rand id_t id;
  rand logic [7:0] len;
  rand logic [2:0] size;
  rand axi_burst_e burst;
  rand logic lock;
  rand logic [3:0] cache, qos, region;
  rand logic [2:0] prot;
  rand user_t addr_user;
  data_t data[];
  mask_t strb[];
  user_t data_user[];
  int unsigned w_valid_delay[], aw_valid_delay, ar_valid_delay;
  logic [1:0] resp[];
  user_t resp_user[];
  logic last_seen[];
  longint unsigned beat_cycles[];
  int unsigned beat_stalls[];
  longint unsigned ticket, addr_cycle, first_data_cycle, end_cycle, response_cycle;
  int unsigned addr_wait_cycles, data_wait_cycles, resp_wait_cycles;
  bit aborted, unexpected_resp, wlast_error, rlast_error;

  `uvm_object_param_utils(axi_seq_item #(`AXI_VIP_ARGS))

  constraint c_geometry {
    size <= $clog2(LANES);
    burst inside {AXI_FIXED, AXI_INCR, AXI_WRAP};
    if (burst == AXI_FIXED) len <= 15;
    if (burst == AXI_WRAP) {
      len inside {1,3,7,15};
      ((addr & ((1 << size)-1)) == 0);
    }
    if (burst == AXI_INCR)
      (((int'(addr % 4096) >> size) + int'(len) + 1) << size) <= 4096;
    if (lock) {
      // Constructive form of the AXI4 exclusive rules (A7.2), so legality is
      // provable by inspection instead of needing enumeration: total bytes must
      // be a power of two, at most 128 B (<=16 beats), and the start address
      // must be aligned to that total. `len inside {0,1,3,7,15}` also holds for
      // every solution but only incidentally; the kernel below is the rule.
      len inside {0,1,3,7,15};
      ((int'(len)+1)<<size) inside {1,2,4,8,16,32,64,128};
      (addr & (((int'(len)+1)<<size)-1)) == 0;
      cache inside {0,2};
    }
    cache inside {4'h0,4'h1,4'h2,4'h3,4'h6,4'h7,4'ha,4'hb,4'he,4'hf};
    if (USER_WIDTH == 0) addr_user == 0;
  }
  function new(string name="axi_seq_item");
    super.new(name);
    addr='0; id='0; len=0; size=3'($clog2(LANES)); burst=AXI_INCR;
    lock=0; cache=0; prot=0; qos=0; region=0; addr_user='0;
  endfunction
  // ---- slave response-policy fields (set only by axi_slave_sequencer paths) ----
  // When a descriptor is pulled from the slave sequencer these override the
  // configuration-derived response for the transaction it is applied to.
  //   is_resp        0 = ordinary (default) response path
  //                  1 = force_resp below is the response code
  //                  2 = suppress the response entirely (models a missing B/R)
  //   force_resp     response code used when is_resp==1
  //   extra_latency  added to the configuration latency for this transaction
  int unsigned      resp_policy = 0;
  logic [1:0]       force_resp  = AXI_OKAY;
  int unsigned      extra_latency = 0;

  function int beats(); return int'(len)+1; endfunction
  function bit legal(); return util_t::legal_geometry(addr,len,size,burst,lock) && util_t::legal_cache(cache); endfunction
  function void alloc_write();
    data=new[beats()]; strb=new[beats()]; data_user=new[beats()];
    w_valid_delay=new[beats()]; last_seen=new[beats()];
    beat_cycles=new[beats()]; beat_stalls=new[beats()];
  endfunction
  function void alloc_read();
    data=new[beats()]; resp=new[beats()]; resp_user=new[beats()]; last_seen=new[beats()];
    beat_cycles=new[beats()]; beat_stalls=new[beats()];
  endfunction
  function bit exclusive_match(axi_seq_item #(`AXI_VIP_ARGS) other);
    if (other==null) return 0;
    return {id,addr,len,size,burst,lock,cache,prot,region} ===
           {other.id,other.addr,other.len,other.size,other.burst,other.lock,other.cache,other.prot,other.region};
  endfunction
  function bit same_address_payload(axi_seq_item #(`AXI_VIP_ARGS) other);
    return exclusive_match(other) && {is_write,qos,addr_user} === {other.is_write,other.qos,other.addr_user};
  endfunction
  function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    axi_seq_item #(`AXI_VIP_ARGS) o;
    if (!$cast(o,rhs) || !same_address_payload(o)) return 0;
    if (data.size()!=o.data.size() || strb.size()!=o.strb.size() ||
        data_user.size()!=o.data_user.size() || resp.size()!=o.resp.size() ||
        resp_user.size()!=o.resp_user.size() || last_seen.size()!=o.last_seen.size()) return 0;
    foreach (data[i]) if (data[i] !== o.data[i]) return 0;
    foreach (strb[i]) if (strb[i] !== o.strb[i]) return 0;
    foreach (data_user[i]) if (data_user[i] !== o.data_user[i]) return 0;
    foreach (resp[i]) if (resp[i] !== o.resp[i]) return 0;
    foreach (resp_user[i]) if (resp_user[i] !== o.resp_user[i]) return 0;
    foreach (last_seen[i]) if (last_seen[i] !== o.last_seen[i]) return 0;
    return aborted==o.aborted;
  endfunction
  function void do_copy(uvm_object rhs);
    axi_seq_item #(`AXI_VIP_ARGS) o;
    super.do_copy(rhs);
    if (!$cast(o,rhs)) `uvm_fatal("AXI_COPY","Wrong item specialization")
    is_write=o.is_write; addr=o.addr; id=o.id; len=o.len; size=o.size; burst=o.burst;
    lock=o.lock; cache=o.cache; prot=o.prot; qos=o.qos; region=o.region; addr_user=o.addr_user;
    data=o.data; strb=o.strb; data_user=o.data_user; w_valid_delay=o.w_valid_delay;
    aw_valid_delay=o.aw_valid_delay; ar_valid_delay=o.ar_valid_delay;
    resp=o.resp; resp_user=o.resp_user; last_seen=o.last_seen;
    beat_cycles=o.beat_cycles; beat_stalls=o.beat_stalls;
    ticket=o.ticket; addr_cycle=o.addr_cycle; first_data_cycle=o.first_data_cycle;
    end_cycle=o.end_cycle; response_cycle=o.response_cycle; addr_wait_cycles=o.addr_wait_cycles;
    data_wait_cycles=o.data_wait_cycles; resp_wait_cycles=o.resp_wait_cycles;
    aborted=o.aborted; unexpected_resp=o.unexpected_resp; wlast_error=o.wlast_error; rlast_error=o.rlast_error;
    resp_policy=o.resp_policy; force_resp=o.force_resp; extra_latency=o.extra_latency;
  endfunction
  function string convert2string();
    return $sformatf("%s id=%0h addr=%0h beats=%0d size=%0d burst=%s lock=%b cache=%h prot=%h qos=%h region=%h epoch_tag=%0d ax=%0d end=%0d aborted=%b",
      is_write?"WRITE":"READ",id,addr,beats(),size,burst.name(),lock,cache,prot,qos,region,ticket,addr_cycle,end_cycle,aborted);
  endfunction
endclass
