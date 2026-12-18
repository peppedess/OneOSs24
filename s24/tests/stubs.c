#include <stdint.h>
#include <amdgpu.h>
void amdgpu_va_manager_init2(struct amdgpu_va_manager *va_mgr, uint64_t low_va_offset, uint64_t low_va_max,
                             uint64_t high_va_offset, uint64_t high_va_max, uint32_t align, uint32_t flags)
{
   (void)flags;
   amdgpu_va_manager_init(va_mgr, low_va_offset, low_va_max, high_va_offset, high_va_max, align);
}
int amdgpu_va_manager_query_sw_info(struct amdgpu_va_manager *va_mgr, int info, void *value)
{
   (void)va_mgr; (void)info; *(uint32_t *)value = 0; return 0;
}
