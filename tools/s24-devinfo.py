# S24: cosa dice di sé la GPU (AMDGPU_INFO_DEV_INFO e HW_IP_INFO di GFX), come le legge Mesa.
# Da Termux:  su -c "$PREFIX/bin/python $HOME/s24-devinfo.py" > /sdcard/Download/s24-devinfo.txt
import ctypes as C, fcntl, os, sys

u32, u64 = C.c_uint32, C.c_uint64


class Dev(C.Structure):
    _fields_ = [(n, t) for n, t in [
        ("device_id", u32), ("chip_rev", u32), ("external_rev", u32), ("pci_rev", u32), ("family", u32),
        ("num_shader_engines", u32), ("num_shader_arrays_per_engine", u32), ("gpu_counter_freq", u32),
        ("max_engine_clock", u64), ("max_memory_clock", u64), ("cu_active_number", u32), ("cu_ao_mask", u32),
        ("cu_bitmap", (u32 * 4) * 4), ("enabled_rb_pipes_mask", u32), ("num_rb_pipes", u32),
        ("num_hw_gfx_contexts", u32), ("pcie_gen", u32), ("ids_flags", u64), ("virtual_address_offset", u64),
        ("virtual_address_max", u64), ("virtual_address_alignment", u32), ("pte_fragment_size", u32),
        ("gart_page_size", u32), ("ce_ram_size", u32), ("vram_type", u32), ("vram_bit_width", u32),
        ("vce_harvest_config", u32), ("gc_double_offchip_lds_buf", u32), ("prim_buf_gpu_addr", u64),
        ("pos_buf_gpu_addr", u64), ("cntl_sb_buf_gpu_addr", u64), ("param_buf_gpu_addr", u64),
        ("prim_buf_size", u32), ("pos_buf_size", u32), ("cntl_sb_buf_size", u32), ("param_buf_size", u32),
        ("wave_front_size", u32), ("num_shader_visible_vgprs", u32), ("num_cu_per_sh", u32), ("num_tcc_blocks", u32),
        ("gs_vgt_table_depth", u32), ("gs_prim_buffer_depth", u32), ("max_gs_waves_per_vgt", u32),
        ("pcie_num_lanes", u32), ("cu_ao_bitmap", (u32 * 4) * 4), ("high_va_offset", u64), ("high_va_max", u64),
        ("pa_sc_tile_steering_override", u32), ("tcc_disabled_mask", u64), ("min_engine_clock", u64),
        ("min_memory_clock", u64), ("tcp_cache_size", u32), ("num_sqc_per_wgp", u32), ("sqc_data_cache_size", u32),
        ("sqc_inst_cache_size", u32), ("gl1c_cache_size", u32), ("gl2c_cache_size", u32), ("mall_size", u64),
        ("enabled_rb_pipes_mask_hi", u32), ("shadow_size", u32), ("shadow_alignment", u32), ("csa_size", u32),
        ("csa_alignment", u32), ("userq_ip_mask", u32), ("pad", u32)]]


class HwIp(C.Structure):
    _fields_ = [("major", u32), ("minor", u32), ("caps", u64), ("ib_start_alignment", u32),
                ("ib_size_alignment", u32), ("available_rings", u32), ("ip_discovery_version", u32)]


class Info(C.Structure):
    _fields_ = [("ptr", u64), ("size", u32), ("query", u32), ("arg", u32 * 4)]


IOCTL = 0xC0206445  # DRM_IOWR(0x40 + DRM_AMDGPU_INFO, 32 bytes)


def query(fd, q, out, args=(0, 0, 0, 0)):
    i = Info(C.addressof(out), C.sizeof(out), q, (u32 * 4)(*args))
    fcntl.ioctl(fd, IOCTL, i)


node = sys.argv[1] if len(sys.argv) > 1 else "/dev/dri/renderD128"
fd = os.open(node, os.O_RDWR)
d = Dev()
query(fd, 0x16, d)  # AMDGPU_INFO_DEV_INFO (prende la dimensione che diamo: i campi in più restano 0)
for n, _ in Dev._fields_:
    v = getattr(d, n)
    if isinstance(v, C.Array):
        v = [[hex(x) for x in row] for row in v]
    elif isinstance(v, int) and ("mask" in n or "addr" in n or "rev" in n or "flags" in n or n == "device_id"):
        v = hex(v)
    print(f"{n} = {v}")
for ip, name in ((0, "GFX"), (1, "COMPUTE")):
    h = HwIp()
    try:
        query(fd, 0x02, h, (ip, 0, 0, 0))  # AMDGPU_INFO_HW_IP_INFO
        print(f"hw_ip {name}: {h.major}.{h.minor} rings 0x{h.available_rings:x} discovery 0x{h.ip_discovery_version:x}")
    except OSError as e:
        print(f"hw_ip {name}: {e}")
