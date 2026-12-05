# The two-stage synchronizers accept asynchronous changes at their first stage.
foreach {source target} {head_gray head_meta request request_meta visible visible_meta} {
    set source_regs [get_registers [format {*|*guitar_0|%s[*]} $source]]
    set target_regs [get_registers [format {*|*guitar_0|%s[*]} $target]]
    if {[get_collection_size $source_regs] && [get_collection_size $target_regs]} {
        set_false_path -from $source_regs -to $target_regs
    }
}
# Keep the Gray counter bits well within one 81 ns audio clock period.
set gray_source [get_registers {*|*guitar_0|head_gray[*]}]
set gray_target [get_registers {*|*guitar_0|head_meta[*]}]
if {[get_collection_size $gray_source] && [get_collection_size $gray_target]} {
    set_max_skew -from $gray_source -to $gray_target 20.000
}
