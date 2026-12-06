package require -exact qsys 16.1
set_module_property NAME guitar_display
set_module_property VERSION 1.0
set_module_property DISPLAY_NAME "Live guitar effects and HDMI scanout"
set_module_property GROUP "Guitar"
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true

add_fileset QUARTUS_SYNTH QUARTUS_SYNTH "" ""
set_fileset_property QUARTUS_SYNTH TOP_LEVEL guitar_display
add_fileset_file guitar_display.v VERILOG PATH guitar_display.v TOP_LEVEL_FILE
foreach name {guitar_adc tone_i2s stream_fir guitar_effects} {
    add_fileset_file $name.v VERILOG PATH $name.v
}

add_interface clock clock end
set_interface_property clock clockRate 0
add_interface_port clock clk clk Input 1

add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges DEASSERT
add_interface_port reset reset reset Input 1

add_interface csr avalon end
set_interface_property csr addressUnits WORDS
set_interface_property csr associatedClock clock
set_interface_property csr associatedReset reset
set_interface_property csr readLatency 1
set_interface_property csr readWaitTime 0
set_interface_property csr writeWaitTime 0
foreach {role direction width} {
    address Input 18 read Input 1 write Input 1 writedata Input 32 readdata Output 32
} {
    add_interface_port csr avs_$role $role $direction $width
}

add_interface pins conduit end
set_interface_property pins associatedClock ""
set_interface_property pins associatedReset ""
foreach {name direction width} {
    sw Input 4 key_n Input 1 adc_sdo Input 1 adc_convst Output 1 adc_sck Output 1 adc_sdi Output 1
    dac_mclk Output 1 dac_bclk Output 1 dac_lrclk Output 1 dac_data Output 1
    hdmi_clk Output 1 hdmi_de Output 1 hdmi_hs Output 1 hdmi_vs Output 1 hdmi_data Output 24
} {
    add_interface_port pins $name $name $direction $width
}
