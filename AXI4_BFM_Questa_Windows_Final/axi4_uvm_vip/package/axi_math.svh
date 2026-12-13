// Geometry and shared types, included inside axi_vip_pkg.
typedef enum logic [1:0] {AXI_FIXED, AXI_INCR, AXI_WRAP, AXI_BURST_RESERVED} axi_burst_e;
typedef enum logic [1:0] {AXI_OKAY, AXI_EXOKAY, AXI_SLVERR, AXI_DECERR} axi_resp_e;

// Fault-injection selector for the isolated checker tests.
//
// Replaces the free-form string that used to be compared literally in twelve
// places (and once inside a case statement). A misspelt scenario name is now a
// compile error rather than a silent no-op that quietly turns a negative test
// into a passing one.
//
// AXI_INJECT_NONE is the "no injection" value and is the default; it is
// deliberately first so '0 and an unassigned variable both mean "none".
typedef enum {
  AXI_INJECT_NONE,
  AXI_INJECT_4K,
  AXI_INJECT_RESERVED,
  AXI_INJECT_WRAP_LEN,
  AXI_INJECT_WRAP_ALIGN,
  AXI_INJECT_OVERSIZE,
  AXI_INJECT_BAD_LEN,
  AXI_INJECT_CACHE,
  AXI_INJECT_STROBE,
  AXI_INJECT_EARLY_WLAST,
  AXI_INJECT_MISSING_WLAST,
  AXI_INJECT_EARLY_RLAST,
  AXI_INJECT_MISSING_RLAST,
  AXI_INJECT_EARLY_B,
  AXI_INJECT_EARLY_R,
  AXI_INJECT_BAD_BID,
  AXI_INJECT_BAD_RID,
  AXI_INJECT_DUPLICATE_B,
  AXI_INJECT_UNEXPECTED_B,
  AXI_INJECT_WUNSTABLE,
  AXI_INJECT_MISSING_B,
  AXI_INJECT_NORMAL_EXOKAY,
  AXI_INJECT_AWUNSTABLE,
  AXI_INJECT_ARUNSTABLE,
  AXI_INJECT_BUNSTABLE,
  AXI_INJECT_RUNSTABLE
} axi_inject_e;

class axi_util #(`AXI_VIP_PARAMS);
  localparam int LANES = DATA_WIDTH/8;
  typedef logic [ADDR_WIDTH-1:0] addr_t;
  // Extra bits prevent address rollover from hiding overflow or a page crossing.
  typedef logic [ADDR_WIDTH+16:0] wide_t;
  typedef logic [LANES-1:0] mask_t;
  typedef logic [ID_WIDTH-1:0] id_t;
  typedef logic [DATA_WIDTH-1:0] data_t;
  typedef logic [((USER_WIDTH == 0) ? 1 : USER_WIDTH)-1:0] user_t;
  typedef struct packed {
    data_t data;
    mask_t strb;
    user_t user_bits;
    logic last;
    int unsigned stalls;
    longint unsigned cycle;
  } w_beat_t;

  static function wide_t aligned(wide_t a, int n);
    return a & ~wide_t'(n-1);
  endfunction
  static function wide_t beat_address(addr_t a, logic [7:0] len,
                                       logic [2:0] size, logic [1:0] burst, int i);
    int n, span;
    wide_t floor;
    n = 1 << size;
    span = (int'(len)+1)*n;
    if (i == 0 || burst == AXI_FIXED) return wide_t'(a);
    if (burst == AXI_WRAP) begin
      floor = aligned(wide_t'(a), span);
      return floor + ((wide_t'(a) - floor + wide_t'(i*n)) % wide_t'(span));
    end
    return aligned(wide_t'(a), n) + wide_t'(i*n);
  endfunction
  static function mask_t beat_strobe(addr_t a, logic [7:0] len,
                                     logic [2:0] size, logic [1:0] burst, int i);
    wide_t b;
    int lower, upper, n;
    mask_t mask;
    b = beat_address(a,len,size,burst,i);
    n = 1 << size;
    lower = int'(b % LANES);
    upper = (lower/n)*n + n-1;
    mask = '0;
    for (int j=0; j<LANES; j++) if (j>=lower && j<=upper) mask[j] = 1;
    return mask;
  endfunction
  static function wide_t lower_addr(addr_t a, logic [7:0] len,
                                     logic [2:0] size, logic [1:0] burst);
    if (burst == AXI_WRAP) return aligned(wide_t'(a), (int'(len)+1)<<size);
    return wide_t'(a);
  endfunction
  static function wide_t upper_addr(addr_t a, logic [7:0] len,
                                     logic [2:0] size, logic [1:0] burst);
    if (burst == AXI_WRAP)
      return lower_addr(a,len,size,burst) + wide_t'(((int'(len)+1)<<size)-1);
    return aligned(wide_t'(a), 1<<size) +
           wide_t'((((burst == AXI_FIXED) ? 1 : (int'(len)+1))<<size)-1);
  endfunction
  static function bit legal_geometry(addr_t a, logic [7:0] len, logic [2:0] size,
                                      logic [1:0] burst, logic exclusive_access);
    int span;
    wide_t lo, hi;
    if ($isunknown({a,len,size,burst,exclusive_access}) || size > $clog2(LANES)) return 0;
    if (burst == AXI_BURST_RESERVED || (burst == AXI_FIXED && len>15)) return 0;
    if (burst == AXI_WRAP && (!(len inside {1,3,7,15}) || (a % (1<<size))!=0)) return 0;
    span = (int'(len)+1)<<size;
    if (exclusive_access && (len>15 || (span & (span-1))!=0 || span>128 ||
                             (wide_t'(a) % wide_t'(span))!=0)) return 0;
    lo = lower_addr(a,len,size,burst);
    hi = upper_addr(a,len,size,burst);
    return ((hi >> ADDR_WIDTH)==0 && (lo>>12)==(hi>>12));
  endfunction
  // Single decision point for "does USER carry meaning?"  USER_WIDTH==0 is
  // emulated with one physical bit that every consumER must ignore; without a
  // shared predicate the 12 call sites each re-derive the rule, and one that
  // forgets it silently compares against a constant zero and can never fail.
  static function bit user_matters();
    return (USER_WIDTH != 0);
  endfunction
  static function bit legal_cache(logic [3:0] c);
    if ($isunknown(c)) return 0;
    return c inside {4'h0,4'h1,4'h2,4'h3,4'h6,4'h7,4'ha,4'hb,4'he,4'hf};
  endfunction
  static function bit in_range(wide_t a, addr_t base, longint unsigned count);
    // Unsigned, subtraction only after the lower-bound check; no base+size wrap.
    return a >= wide_t'(base) && (a-wide_t'(base)) < count;
  endfunction
endclass

