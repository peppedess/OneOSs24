/* host-test compat for an older libdrm: declarations newer Mesa expects */
#pragma once
#ifndef __ASSEMBLER__
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
struct amdgpu_va_manager;
int amdgpu_va_manager_query_sw_info(struct amdgpu_va_manager *va_mgr, int info, void *value);
#define amdgpu_va_manager_sw_info_address_prt_wa_control_bit 2
#define AMDGPU_VA_MGR_RESERVE_HALF_VA_FOR_PRT (1 << 0)
void amdgpu_va_manager_init2(struct amdgpu_va_manager *va_mgr, uint64_t low_va_offset, uint64_t low_va_max,
                             uint64_t high_va_offset, uint64_t high_va_max, uint32_t virtual_address_alignment,
                             uint32_t flags);
#ifdef __cplusplus
}
#endif
#endif
