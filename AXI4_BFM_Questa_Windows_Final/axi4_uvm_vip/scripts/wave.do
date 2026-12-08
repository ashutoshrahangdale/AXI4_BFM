quietly WaveActivateNextPane {} 0
set axiBus /top/tb/bus
add wave -divider {Clock and reset}
add wave $axiBus/ACLK $axiBus/ARESETn
foreach {channel fields} {
    AW {VALID READY ID ADDR LEN SIZE BURST LOCK CACHE PROT QOS REGION USER}
    W  {VALID READY DATA STRB LAST USER}
    B  {VALID READY ID RESP USER}
    AR {VALID READY ID ADDR LEN SIZE BURST LOCK CACHE PROT QOS REGION USER}
    R  {VALID READY ID DATA RESP LAST USER}
} {
    add wave -divider $channel
    foreach field $fields { add wave -radix hexadecimal $axiBus/$channel$field }
}
