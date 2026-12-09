// String-to-wrapper adapter for +AXI_SEQ. Parameterized factory registries
// are instantiated via type_id; they need not publish a global type name.
class axi_master_sequences #(`AXI_VIP_PARAMS);
  typedef axi_base_sequence #(`AXI_VIP_ARGS) seq_t;
  static function seq_t create_sequence(string name);
    case(name)
`define AXI_SEQ_ENTRY(N) `"N`": return N #(`AXI_VIP_ARGS)::type_id::create(name);
      `AXI_SEQ_ENTRY(axi_single_write_seq)
      `AXI_SEQ_ENTRY(axi_single_read_seq)
      `AXI_SEQ_ENTRY(axi_burst_write_seq)
      `AXI_SEQ_ENTRY(axi_burst_read_seq)
      `AXI_SEQ_ENTRY(axi_fixed_burst_seq)
      `AXI_SEQ_ENTRY(axi_incr_burst_seq)
      `AXI_SEQ_ENTRY(axi_wrap_burst_seq)
      `AXI_SEQ_ENTRY(axi_narrow_transfer_seq)
      `AXI_SEQ_ENTRY(axi_unaligned_access_seq)
      `AXI_SEQ_ENTRY(axi_back_to_back_write_seq)
      `AXI_SEQ_ENTRY(axi_back_to_back_read_seq)
      `AXI_SEQ_ENTRY(axi_partial_write_seq)
      `AXI_SEQ_ENTRY(axi_wstrb_random_seq)
      `AXI_SEQ_ENTRY(axi_multiple_outstanding_read_seq)
      `AXI_SEQ_ENTRY(axi_multiple_outstanding_write_seq)
      `AXI_SEQ_ENTRY(axi_same_id_ordering_seq)
      `AXI_SEQ_ENTRY(axi_different_id_out_of_order_seq)
      `AXI_SEQ_ENTRY(axi_simultaneous_read_write_seq)
      `AXI_SEQ_ENTRY(axi_backpressure_seq)
      `AXI_SEQ_ENTRY(axi_medium_channel_stalls_seq)
      `AXI_SEQ_ENTRY(axi_random_ready_valid_seq)
      `AXI_SEQ_ENTRY(axi_random_traffic_seq)
      `AXI_SEQ_ENTRY(axi_exclusive_access_seq)
      `AXI_SEQ_ENTRY(axi_error_response_seq)
      `AXI_SEQ_ENTRY(axi_completion_edges_seq)
      `AXI_SEQ_ENTRY(axi_address_boundary_seq)
      `AXI_SEQ_ENTRY(axi_attribute_randomization_seq)
      `AXI_SEQ_ENTRY(axi_user_sideband_coverage_seq)
      `AXI_SEQ_ENTRY(axi_reset_during_transaction_seq)
      `AXI_SEQ_ENTRY(axi_reset_coverage_matrix_seq)
      `AXI_SEQ_ENTRY(axi_ingress_backpressure_seq)
      `AXI_SEQ_ENTRY(axi_protocol_stress_seq)
`undef AXI_SEQ_ENTRY
      default:return null;
    endcase
  endfunction
endclass
`undef AXI_SEQUENCE_BEGIN
