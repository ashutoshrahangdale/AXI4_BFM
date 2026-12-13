`ifndef AXI_SLAVE_SEQUENCER_SV
`define AXI_SLAVE_SEQUENCER_SV

`include "axi_vip_defs.svh"

// Response sequencer for the reactive slave agent.
//
// WHY THIS IS NOT uvm_sequencer #(axi_seq_item):
//
//   The slave is a responder.  Its five channel FSMs run off one sampled tick
//   and must never block on a sequence handshake -- blocking would violate the
//   VALID/READY contract the moment a test forgot to pre-queue a response.  A
//   normal uvm_sequencer can only deliver an item through an active
//   get_next_item()/item_done() handshake, which a purely reactive driver
//   cannot serve.
//
//   So this class is a response mailbox with sequence semantics:
//
//     * a *policy* sequence (started on this sequencer) may call push() any
//       number of times to pre-load queued overrides;
//     * the driver calls try_pop() and NEVER blocks: an empty queue means
//       "use the configuration-derived default policy",
//     * the queue is bounded so a runaway sequence cannot grow it without limit,
//     * reset clears it, so a stale policy cannot leak across reset epochs.
//
//   That gives slave-side stimulus sequencing (per-transaction RESP, latency,
//   ID mangling, suppression) without weakening the reactive contract.  The
//   default policy path is unchanged, so an environment that never pushes a
//   descriptor behaves exactly as before.
class axi_slave_sequencer #(`AXI_VIP_PARAMS) extends uvm_sequencer #(uvm_sequence_item);
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t;
  typedef uvm_sequencer #(axi_seq_item #(`AXI_VIP_ARGS)) item_sequencer_t;

  int unsigned max_queue_depth = 64;

  protected item_t queue[$];
  int unsigned pushed, popped, dropped_overflow;

  `uvm_component_param_utils(axi_slave_sequencer #(`AXI_VIP_ARGS))

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // ---- producer side (called from a sequence running on this sequencer) ----
  virtual function bit push(item_t t, bit block_if_full = 0);
    if (t == null) return 0;
    if (queue.size() >= max_queue_depth) begin
      if (!block_if_full) begin
        dropped_overflow++;
        `uvm_error("AXI_SLV_SEQ",
          $sformatf("Response queue full (%0d); descriptor refused. A slave policy sequence must not outrun the DUT.",
                    max_queue_depth))
        return 0;
      end
      return 0;
    end
    queue.push_back(t);
    pushed++;
    return 1;
  endfunction

  // ---- consumer side (called from axi_slave_driver's sampled tick) --------
  // Never blocks. Returns null when no policy descriptor is queued.
  virtual function item_t try_pop();
    item_t t;
    if (queue.size() == 0) return null;
    t = queue.pop_front();
    popped++;
    return t;
  endfunction

  virtual function int unsigned pending();
    return queue.size();
  endfunction

  // Reset epoch: the DUT and drivers are being reset, so any queued policy
  // refers to transactions that will never complete.
  virtual function void flush();
    queue.delete();
  endfunction

  function string stats();
    return $sformatf("pushed=%0d popped=%0d dropped_overflow=%0d pending=%0d",
                     pushed, popped, dropped_overflow, queue.size());
  endfunction
endclass

// ---------------------------------------------------------------------------
// Policy sequences
// ---------------------------------------------------------------------------

// Push one descriptor. Convenience base: set the fields, call body().
class axi_slave_response_seq #(`AXI_VIP_PARAMS) extends uvm_sequence #(uvm_sequence_item);
  typedef axi_seq_item #(`AXI_VIP_ARGS) item_t;
  typedef axi_slave_sequencer #(`AXI_VIP_ARGS) sqr_t;
  `uvm_object_param_utils(axi_slave_response_seq #(`AXI_VIP_ARGS))
  `uvm_declare_p_sequencer(sqr_t)

  // Descriptor to deliver. When null, body() pushes nothing.
  item_t descriptor;
  int unsigned repeat_count = 1;

  function new(string name = "axi_slave_response_seq");
    super.new(name);
  endfunction

  task body();
    if (descriptor == null) return;
    repeat (repeat_count) begin
      if (!p_sequencer.push(descriptor)) return;
    end
  endtask
endclass

// Declarative profile: identical knobs to axi_slave_profile_seq, but applied
// through the sequencer so it is a real sequence with a real p_sequencer.
class axi_slave_policy_seq #(`AXI_VIP_PARAMS) extends uvm_sequence #(uvm_sequence_item);
  typedef axi_agent_config #(`AXI_VIP_ARGS) cfg_t;
  typedef axi_slave_sequencer #(`AXI_VIP_ARGS) sqr_t;
  `uvm_object_param_utils(axi_slave_policy_seq #(`AXI_VIP_ARGS))
  `uvm_declare_p_sequencer(sqr_t)

  cfg_t cfg;
  bit enable_fault = 0, enable_reorder = 0, enable_interleave = 0;
  bit clear_queue_on_start = 0;
  longint unsigned fault_base = '0, fault_size = 0;
  logic [1:0] fault_code = AXI_SLVERR;

  function new(string name = "axi_slave_policy_seq");
    super.new(name);
  endfunction

  task body();
    if (cfg == null || cfg.is_master || !(fault_code inside {AXI_SLVERR, AXI_DECERR}))
      `uvm_fatal("AXI_PROFILE", "A valid slave config and fault code are required")
    if (clear_queue_on_start) p_sequencer.flush();
    cfg.error_enable   = enable_fault;
    cfg.error_base     = fault_base;
    cfg.error_size     = fault_size;
    cfg.error_response = fault_code;
    cfg.reorder_enable = enable_reorder;
    cfg.r_interleave   = enable_interleave;
  endtask
endclass

`endif
