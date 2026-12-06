"""Insert the live display into the Quartus 22.1 DE10-Nano GHRD."""

import sys
from pathlib import Path
from xml.etree import ElementTree as ET


root, ghrd, build = map(Path, sys.argv[1:])
qsys = ET.parse(build / "soc_system.qsys").getroot()
for child in list(qsys):
    if child.get("name") == "array_sum_0" or any(
        child.get(name, "").startswith("array_sum_0.") for name in ("start", "end")
    ):
        qsys.remove(child)
for child in qsys.findall("parameter"):
    if child.get("name") == "bonusData":
        qsys.remove(child)

qsys.insert(list(qsys).index(qsys.find("module")), ET.Element("interface", name="guitar_pins",
            internal="guitar_0.pins", type="conduit", dir="end"))
qsys.insert(list(qsys).index(qsys.find("connection")), ET.Element("module", name="guitar_0",
            kind="guitar_display", version="1.0", enabled="1"))
for kind, start, end in (("clock", "clk_0.clk", "guitar_0.clock"),
                         ("reset", "clk_0.clk_reset", "guitar_0.reset"),
                         ("avalon", "hps_0.h2f_lw_axi_master", "guitar_0.csr")):
    link = ET.Element("connection", dict(kind=kind, version="22.1", start=start, end=end))
    qsys.insert(list(qsys).index(qsys.find("interconnectRequirement")), link)
    if kind == "avalon":
        for name, value in (("arbitrationPriority", "1"), ("baseAddress", "0x00100000"),
                            ("defaultConnection", "false")):
            ET.SubElement(link, "parameter", name=name, value=value)
ET.ElementTree(qsys).write(build / "soc_system.qsys", encoding="UTF-8", xml_declaration=True)

project = "DE10_NANO_SoC_GHRD"
top = (ghrd / (project + ".v")).read_text()
mapping = {
    "adc_sdo": "adc_sdo", "adc_convst": "adc_convst", "adc_sck": "adc_sck", "adc_sdi": "adc_sdi",
    "dac_mclk": "dac_mclk", "dac_bclk": "dac_bclk", "dac_lrclk": "dac_lrclk", "dac_data": "dac_data",
    "sw": "SW", "key_n": "KEY[0]", "hdmi_clk": "HDMI_TX_CLK", "hdmi_de": "HDMI_TX_DE",
    "hdmi_hs": "HDMI_TX_HS", "hdmi_vs": "HDMI_TX_VS", "hdmi_data": "HDMI_TX_D",
}
add_ports = "    input adc_sdo,\n    output adc_convst, adc_sck, adc_sdi,\n"
add_ports += "    output dac_mclk, dac_bclk, dac_lrclk, dac_data,\n\n"
assert top.count("    //////////// CLOCK //////////") == 1
top = top.replace("    //////////// CLOCK //////////", add_ports + "    //////////// CLOCK //////////")
insertion = """reg [15:0] hdmi_startup = 0;
always @(posedge FPGA_CLK1_50)
    if (!(&hdmi_startup)) hdmi_startup <= hdmi_startup + 1'b1;
I2C_HDMI_Config hdmi_config (
    .iCLK(FPGA_CLK1_50), .iRST_N(&hdmi_startup),
    .I2C_SCLK(HDMI_I2C_SCL), .I2C_SDAT(HDMI_I2C_SDA), .HDMI_TX_INT(HDMI_TX_INT)
);
soc_system u0(
"""
insertion += "".join(f"    .guitar_pins_{port}({pin}),\n" for port, pin in mapping.items())
assert top.count("soc_system u0(") == 1
(build / (project + ".v")).write_text(top.replace("soc_system u0(", insertion.rstrip()))

pins = {name for name, signal in mapping.items() if name == signal}
qsf = (ghrd / (project + ".qsf")).read_text().replace(
    'LAST_QUARTUS_VERSION 16.0.2', 'LAST_QUARTUS_VERSION "22.1std.0 Lite Edition"'
)
audio = (root / "audio-tone/audio_tone.qsf").read_text()
assignments = [line for line in audio.splitlines() if line.split() and line.split()[-1] in pins]
assert len(assignments) == len(pins) * 2
assignments.extend(f"set_global_assignment -name VERILOG_FILE {name}.v"
                   for name in ("I2C_HDMI_Config", "I2C_Controller", "I2C_WRITE_WDATA"))
# Keep the audio PLL at the site used by the verified speaker-only image.
audio_pll = (
    "soc_system:u0|guitar_display:guitar_0|guitar_display_pll:audio_pll|"
    "altpll:pll|altpll_h031:auto_generated|generic_pll1~FRACTIONAL_PLL"
)
assignments.append(f'set_location_assignment FRACTIONALPLL_X0_Y15_N0 -to "{audio_pll}"')
# Use low drive strength and slow edges on the jumper wires to the DAC.
for pin in ("dac_bclk", "dac_lrclk", "dac_data", "dac_mclk"):
    assignments.append(f"set_instance_assignment -name CURRENT_STRENGTH_NEW 4MA -to {pin}")
    assignments.append(f"set_instance_assignment -name SLEW_RATE 0 -to {pin}")
for pin in ("dac_bclk", "dac_lrclk", "dac_data"):
    assignments.append(f"set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to {pin}")
(build / (project + ".qsf")).write_text(qsf + "\n" + "\n".join(assignments) + "\n")
