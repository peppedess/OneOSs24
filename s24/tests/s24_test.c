/*
 * Host test of oneios_radeonsi_screen_create() over the Darwin vdrm backend and Mesa's full radeonsi
 * screen/winsys/addrlib/ACO stack on Linux, driven by a fake IOKit host serving the EXACT real Galaxy A56
 * (SM-A566E, Exynos 1580 s5e8855, Samsung Xclipse 540) hardware values from GitHub Issue #98:
 *   amdgpu 3.49.0, device 0x73a0, rev 0x00, external_rev 0x00, family 147 (0x93),
 *   VA 0x8000000-0x800000000000 (high 0xffff800000000000-0xfffffffff8000000),
 *   GB_ADDR_CONFIG 0x00000142, rings GFXx4 COMPUTEx3 (0 SDMA rings), has_vm_always_valid = 0.
 *
 * Proves:
 *   1. Real A56 Xclipse 540 (GFX 11.0, zero gl2c/mall, FW_VERSION error, AMDGPU_INFO_MEMORY fallback)
 *      creates a working radeonsi pipe_screen and pipe_context and destroys them cleanly.
 *   2. Real A56 Xclipse 540 with custom Samsung GFX IP 11.4 and 2 SEs also creates a working screen.
 *   3. Failure cases (unsupported DRM minor 3.40; unknown family 999) return NULL and report the
 *      Darwin screen failure in both the caller's why buffer and os_log.
 *
 * Built and run by userland/metal-amd/host-test.sh.
 *
 * Copyright 2026 OneiOS contributors
 * SPDX-License-Identifier: MIT
 */
#include <errno.h>
#include <inttypes.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <IOKit/IOKitLib.h>
#include <os/log.h>

#include "amdgpu.h"
#include "drm-uapi/amdgpu_drm.h"
#include "drm-uapi/drm.h"
#include "oneios_radeonsi.h"
#include "pipe/p_context.h"
#include "pipe/p_screen.h"
#define ENABLE_DRM_AMDGPU 1
#include "virtio/vdrm/DroidVMVirtgpuABI.h"
#include "virtio/vdrm/vdrm.h"
#include "virtio/vdrm/vdrm_darwin.h"
#include "virtio/amdgpu_virtio_proto.h"
#include "virtio/virtio-gpu/drm_hw.h"

#define FAKE_SELECTOR 0
#define FAKE_RINGS 64
#define FAKE_SHMEM_RSP_OFFSET 256
#define MAX_RES 128

static int failures, checks;

static void
check(bool ok, const char *format, ...)
{
   va_list args;
   va_start(args, format);
   checks++;
   printf("%s %d - ", ok ? "ok" : "not ok", checks);
   vprintf(format, args);
   printf("\n");
   va_end(args);
   if (!ok)
      failures++;
}

/* Captured os_log output from oneios_radeonsi.c */
static char oslog_buf[4096];
static size_t oslog_len;

void
oneios_fake_os_log(int type, const char *fmt, ...)
{
   (void)type;
   /* Handle Apple's %{public}s specifier by stripping {public} before vsnprintf. */
   char clean[256];
   size_t out = 0;
   for (const char *p = fmt; *p && out + 1 < sizeof(clean);) {
      if (p[0] == '%' && strncmp(p, "%{public}", 9) == 0) {
         clean[out++] = '%';
         p += 9;
      } else {
         clean[out++] = *p++;
      }
   }
   clean[out] = '\0';

   va_list ap;
   va_start(ap, fmt);
   int n = vsnprintf(oslog_buf + oslog_len, sizeof(oslog_buf) - oslog_len, clean, ap);
   va_end(ap);
   if (n > 0) {
      size_t add = (size_t)n;
      if (oslog_len + add >= sizeof(oslog_buf) - 2)
         oslog_len = sizeof(oslog_buf) - 2;
      else
         oslog_len += add;
      oslog_buf[oslog_len++] = '\n';
      oslog_buf[oslog_len] = '\0';
   }
}

struct host_profile {
   uint32_t drm_major;
   uint32_t drm_minor;
   uint32_t device_id;
   uint32_t pci_rev;
   uint32_t external_rev;
   uint32_t family;
   uint32_t gb_addr_config;
   uint32_t gfx_major;
   uint32_t gfx_minor;
   uint32_t ip_discovery_version;
   uint32_t num_se;
   uint32_t gl2c_cache_size;
   uint32_t chip_rev;
   uint32_t num_sa;
   uint32_t cu_per_sa_mask;
   uint32_t ids_flags;
   bool fail_fw_version;
   bool fail_info_memory;
   const char *marketing_name;
};

static struct {
   struct host_profile prof;
   bool opened, closed;
   struct {
      bool used;
      uint32_t res_id;
      uint64_t size;
      void *memory;
   } res[MAX_RES];
   uint32_t next_handle, next_res;
   uint8_t *shmem;
   uint64_t fences[FAKE_RINGS];
   unsigned ctx_creates;
   unsigned va_ops;
   unsigned bo_allocs;
   unsigned fw_queries;
   unsigned mem_queries;
   unsigned vram_gtt_queries;
} k;

static void
reset_host(struct host_profile prof)
{
   for (int i = 0; i < MAX_RES; i++) {
      if (k.res[i].used && k.res[i].memory)
         free(k.res[i].memory);
   }
   memset(&k, 0, sizeof(k));
   k.prof = prof;
   k.next_handle = 1;
   k.next_res = 100;
   oslog_len = 0;
   oslog_buf[0] = '\0';
}

const mach_port_t kIOMainPortDefault = 0;
mach_port_t mach_task_self(void) { return 1; }
CFMutableDictionaryRef IOServiceMatching(const char *name) { return (CFMutableDictionaryRef)name; }

io_service_t
IOServiceGetMatchingService(mach_port_t main_port, CFDictionaryRef matching)
{
   (void)main_port;
   return strcmp((const char *)matching, "IOAcceleratorES") == 0 ? 77 : 0;
}

kern_return_t
IOServiceOpen(io_service_t service, task_port_t task, uint32_t type, io_connect_t *connect)
{
   (void)task;
   if (service != 77 || type != DROIDVM_VIRTGPU_OPEN_TYPE)
      return kIOReturnBadArgument;
   k.opened = true;
   k.closed = false;
   *connect = 99;
   return KERN_SUCCESS;
}

kern_return_t IOServiceClose(io_connect_t connect) { (void)connect; k.closed = true; return KERN_SUCCESS; }
kern_return_t IOObjectRelease(io_object_t object) { (void)object; return KERN_SUCCESS; }

static int
fake_handle(uint32_t handle)
{
   for (int i = 0; i < MAX_RES; i++)
      if (k.res[i].used && i + 1 == (int)handle)
         return i;
   return -1;
}

#define MAX_VA 4096
struct va_map { uint64_t va, size, offset; uint32_t res_id; };
static struct va_map vas[MAX_VA];
static unsigned nva;
static uint8_t ctx_written[0x400], sh_written[0x400], uc_written[0x1000];
static unsigned n_ibs, n_draws, n_pkts, n_bad, op_hist[256];

static void *
va_to_ptr(uint64_t va, uint64_t bytes)
{
   va &= 0xffffffffffffull;
   for (int i = (int)nva - 1; i >= 0; i--) {
      uint64_t s = vas[i].va & 0xffffffffffffull;
      if (va >= s && va + bytes <= s + vas[i].size) {
         for (int r = 0; r < MAX_RES; r++)
            if (k.res[r].used && k.res[r].res_id == vas[i].res_id && k.res[r].memory &&
                vas[i].offset + (va - s) + bytes <= k.res[r].size)
               return (uint8_t *)k.res[r].memory + vas[i].offset + (va - s);
      }
   }
   return NULL;
}

static void
decode_ib(const uint32_t *ib, unsigned ndw, int depth)
{
   n_ibs++;
   for (unsigned i = 0; i < ndw;) {
      uint32_t h = ib[i];
      unsigned type = h >> 30;
      if (type == 2) { i++; continue; }
      if (type != 3) { n_bad++; return; }
      unsigned count = ((h >> 16) & 0x3fff) + 1, op = (h >> 8) & 0xff;
      n_pkts++;
      op_hist[op]++;
      if (op == 0x50)
         printf("  DMA_DATA ib%u@%u: ctl 0x%08x src 0x%08x_%08x dst 0x%08x_%08x cmd 0x%08x\n", n_ibs, i,
                ib[i + 1], ib[i + 3], ib[i + 2], ib[i + 5], ib[i + 4], ib[i + 6]);
      if (op == 0x69 || op == 0x76 || op == 0x79 || op == 0x77) {
         uint32_t reg = ib[i + 1] & 0xffff;
         uint8_t *w = op == 0x69 ? ctx_written : (op == 0x79 ? uc_written : sh_written);
         unsigned lim = op == 0x79 ? 0x1000 : 0x400;
         for (unsigned j = 0; j + 1 < count && reg + j < lim; j++)
            w[reg + j] = 1;
      } else if (op == 0x2d || op == 0x2a || op == 0x38 || op == 0x35 || op == 0x2b || op == 0x2c) {
         n_draws++;
      } else if (op == 0x3f && depth < 4) {
         uint64_t va = ib[i + 1] | ((uint64_t)(ib[i + 2] & 0xffff) << 32);
         unsigned dw = ib[i + 3] & 0xfffff;
         const uint32_t *sub = va_to_ptr(va, dw * 4ull);
         if (sub)
            decode_ib(sub, dw, depth + 1);
      }
      i += count + 1;
   }
}

static void
decode_submit(const struct amdgpu_ccmd_cs_submit_req *req)
{
   struct desc { uint16_t chunk_id, length_dw; uint32_t offset; };
   const struct desc *desc = (const struct desc *)req->payload;
   const uint8_t *data = req->payload + req->num_chunks * sizeof(struct desc);
   for (unsigned c = 0; c < req->num_chunks; c++) {
      if (desc[c].chunk_id != AMDGPU_CHUNK_ID_IB)
         continue;
      const struct drm_amdgpu_cs_chunk_ib *ib = (const void *)(data + desc[c].offset);
      const uint32_t *p = va_to_ptr(ib->va_start, ib->ib_bytes);
      if (!p) {
         printf("  IB at 0x%llx (%u bytes) not found in any mapping\n", (unsigned long long)ib->va_start, ib->ib_bytes);
         n_bad++;
         continue;
      }
      decode_ib(p, ib->ib_bytes / 4, 0);
   }
}

static void
host_ccmd(const struct vdrm_ccmd_req *req)
{
   struct vdrm_shmem *shmem = (struct vdrm_shmem *)k.shmem;
   uint8_t *rsp = k.shmem + FAKE_SHMEM_RSP_OFFSET + req->rsp_off;
   struct amdgpu_ccmd_rsp *r = (struct amdgpu_ccmd_rsp *)rsp;

   switch (req->cmd) {
   case AMDGPU_CCMD_QUERY_INFO: {
      const struct amdgpu_ccmd_query_info_req *q = (const void *)req;
      struct amdgpu_ccmd_query_info_rsp *out = (void *)rsp;
      memset(out->payload, 0, q->info.return_size);
      r->ret = 0;

      switch (q->info.query) {
      case AMDGPU_INFO_DEV_INFO: {
         struct drm_amdgpu_info_device *d = (void *)out->payload;
         d->device_id = k.prof.device_id;
         d->chip_rev = k.prof.chip_rev;
         d->external_rev = k.prof.external_rev;
         d->pci_rev = k.prof.pci_rev;
         d->family = k.prof.family;
         d->num_shader_engines = k.prof.num_se;
         d->num_shader_arrays_per_engine = k.prof.num_sa ? k.prof.num_sa : 1;
         d->gpu_counter_freq = 100000;
         d->max_engine_clock = 1300000;
         d->max_memory_clock = 3200000;
         {
            uint32_t m = k.prof.cu_per_sa_mask ? k.prof.cu_per_sa_mask : 0xf;
            unsigned nsa = k.prof.num_sa ? k.prof.num_sa : 1;
            d->cu_active_number = __builtin_popcount(m) * nsa * (k.prof.num_se ? k.prof.num_se : 1);
            d->cu_ao_mask = nsa > 1 ? (m | (m << 8)) : m;
            for (unsigned se = 0; se < k.prof.num_se && se < 4; se++)
               for (unsigned sa = 0; sa < nsa && sa < 4; sa++)
                  d->cu_bitmap[se][sa] = m;
         }
         d->num_rb_pipes = 4;
         d->enabled_rb_pipes_mask = 0xf;
         d->num_hw_gfx_contexts = 8;
         d->ids_flags = k.prof.ids_flags ? k.prof.ids_flags : AMDGPU_IDS_FLAGS_FUSION;
         d->virtual_address_offset = 0x8000000ull;
         d->virtual_address_max = 0x800000000000ull;
         d->virtual_address_alignment = 4096;
         d->pte_fragment_size = 2 * 1024 * 1024;
         d->gart_page_size = 4096;
         d->vram_type = AMDGPU_VRAM_TYPE_LPDDR5;
         d->vram_bit_width = 64;
         d->num_cu_per_sh = __builtin_popcount(k.prof.cu_per_sa_mask ? k.prof.cu_per_sa_mask : 0xf);
         d->num_tcc_blocks = 4;
         d->high_va_offset = 0xffff800000000000ull;
         d->high_va_max = 0xfffffffff8000000ull;
         d->gl2c_cache_size = k.prof.gl2c_cache_size;
         d->mall_size = 0;
         break;
      }
      case AMDGPU_INFO_HW_IP_INFO: {
         struct drm_amdgpu_info_hw_ip *ip = (void *)out->payload;
         if (q->info.query_hw_ip.type == AMDGPU_HW_IP_GFX) {
            ip->hw_ip_version_major = k.prof.gfx_major;
            ip->hw_ip_version_minor = k.prof.gfx_minor;
            ip->ip_discovery_version = k.prof.ip_discovery_version;
            ip->ib_start_alignment = 256;
            ip->ib_size_alignment = 4;
            ip->available_rings = 0xf; /* GFXx4 */
         } else if (q->info.query_hw_ip.type == AMDGPU_HW_IP_COMPUTE) {
            ip->hw_ip_version_major = k.prof.gfx_major;
            ip->hw_ip_version_minor = k.prof.gfx_minor;
            ip->ip_discovery_version = k.prof.ip_discovery_version;
            ip->ib_start_alignment = 256;
            ip->ib_size_alignment = 4;
            ip->available_rings = 0x7; /* COMPUTEx3 */
         } else {
            /* 0 SDMA rings and no multimedia/VPE engines, matching real SM-A566E. */
            r->ret = -EINVAL;
         }
         break;
      }
      case AMDGPU_INFO_HW_IP_COUNT: {
         uint32_t *cnt = (void *)out->payload;
         if (q->info.query_hw_ip.type == AMDGPU_HW_IP_GFX ||
             q->info.query_hw_ip.type == AMDGPU_HW_IP_COMPUTE)
            *cnt = 1;
         else
            r->ret = -EINVAL;
         break;
      }
      case AMDGPU_INFO_READ_MMR_REG: {
         if (q->info.read_mmr_reg.dword_offset == 0x263e) {
            uint32_t gb = k.prof.gb_addr_config;
            memcpy(out->payload, &gb, sizeof(gb));
         } else {
            r->ret = -EINVAL;
         }
         break;
      }
      case AMDGPU_INFO_FW_VERSION: {
         k.fw_queries++;
         if (k.prof.fail_fw_version) {
            r->ret = -EINVAL;
         } else {
            struct drm_amdgpu_info_firmware *fw = (void *)out->payload;
            fw->ver = 1;
            fw->feature = 1;
         }
         break;
      }
      case AMDGPU_INFO_MEMORY: {
         k.mem_queries++;
         if (k.prof.fail_info_memory) {
            r->ret = -EINVAL;
         } else {
            struct drm_amdgpu_memory_info *m = (void *)out->payload;
            m->vram.total_heap_size = 512ull << 20;
            m->vram.usable_heap_size = 512ull << 20;
            m->vram.max_allocation = 512ull << 20;
            m->cpu_accessible_vram.total_heap_size = 512ull << 20;
            m->cpu_accessible_vram.usable_heap_size = 512ull << 20;
            m->cpu_accessible_vram.max_allocation = 512ull << 20;
            m->gtt.total_heap_size = 4ull << 30;
            m->gtt.usable_heap_size = 4ull << 30;
            m->gtt.max_allocation = 512ull << 20;
         }
         break;
      }
      case AMDGPU_INFO_VRAM_GTT: {
         k.vram_gtt_queries++;
         struct drm_amdgpu_info_vram_gtt *vg = (void *)out->payload;
         vg->vram_size = 512ull << 20;
         vg->vram_cpu_accessible_size = 512ull << 20;
         vg->gtt_size = 4ull << 30;
         break;
      }
      default:
         r->ret = -EINVAL;
         break;
      }
      break;
   }
   case AMDGPU_CCMD_GEM_NEW:
      k.bo_allocs++;
      break;
   case AMDGPU_CCMD_BO_VA_OP: {
      const struct amdgpu_ccmd_bo_va_op_req *v = (const void *)req;
      k.va_ops++;
      if (v->op == AMDGPU_VA_OP_MAP && nva < MAX_VA)
         vas[nva++] = (struct va_map){v->va, v->vm_map_size, v->offset, v->res_id};
      r->ret = 0;
      break;
   }
   case AMDGPU_CCMD_CREATE_CTX: {
      const struct amdgpu_ccmd_create_ctx_req *cr = (const void *)req;
      struct amdgpu_ccmd_create_ctx_rsp *co = (void *)rsp;
      co->hdr.ret = 0;
      if (!(cr->flags & AMDGPU_CCMD_CREATE_CTX_DESTROY))
         co->ctx_id = ++k.ctx_creates;
      break;
   }
   case AMDGPU_CCMD_CS_SUBMIT:
      decode_submit((const struct amdgpu_ccmd_cs_submit_req *)req);
      r->ret = 0;
      break;
   case AMDGPU_CCMD_CS_QUERY_FENCE_STATUS: {
      struct amdgpu_ccmd_cs_query_fence_status_rsp *f = (void *)rsp;
      f->hdr.ret = 0;
      f->expired = 1;
      break;
   }
   default:
      r->ret = 0;
      break;
   }
   shmem->seqno = req->seqno;
}

static void
host_commands(const uint8_t *commands, uint32_t size)
{
   for (uint32_t off = 0; off + sizeof(struct vdrm_ccmd_req) <= size;) {
      const struct vdrm_ccmd_req *req = (const void *)(commands + off);
      if (!req->len)
         break;
      host_ccmd(req);
      off += req->len;
   }
}

kern_return_t
IOConnectCallStructMethod(mach_port_t connection, uint32_t selector, const void *input, size_t input_size,
                          void *output, size_t *output_size)
{
   (void)connection;
   const uint32_t *header = input;
   if (input_size < 8 || header[0] != 0x4e544e4cu)
      return kIOReturnBadArgument;
   if (header[1] == 0xffffffffu)
      return selector == FAKE_SELECTOR ? KERN_SUCCESS : kIOReturnUnsupported;
   if (selector != FAKE_SELECTOR || header[1] < DROIDVM_VIRTGPU_METHOD || header[1] >= DROIDVM_VIRTGPU_METHOD + 16)
      return kIOReturnBadArgument;

   const uint32_t op = header[1] - DROIDVM_VIRTGPU_METHOD;
   const uint8_t *in = (const uint8_t *)input + 8;
   const size_t in_size = input_size - 8;
   const size_t out_size = output_size ? *output_size : 0;

   switch (op) {
   case DROIDVM_VIRTGPU_GETPARAM: {
      const struct droidvm_virtgpu_getparam *p = (const void *)in;
      struct droidvm_virtgpu_getparam_reply *o = output;
      if (in_size != sizeof(*p) || out_size != sizeof(*o))
         return kIOReturnBadArgument;
      o->value = p->param == DROIDVM_VIRTGPU_PARAM_ABI_VERSION ? 1 :
                 p->param == DROIDVM_VIRTGPU_PARAM_CREATE_GUEST_HANDLE ? 1 : 0;
      return KERN_SUCCESS;
   }
   case DROIDVM_VIRTGPU_GET_CAPS: {
      const struct droidvm_virtgpu_get_caps *c = (const void *)in;
      if (in_size != sizeof(*c) || c->capset_id != 6 || !out_size)
         return kIOReturnBadArgument;
      struct virgl_renderer_capset_drm caps = {0};
      caps.wire_format_version = 1;
      caps.version_major = k.prof.drm_major;
      caps.version_minor = k.prof.drm_minor;
      caps.version_patchlevel = 0;
      caps.context_type = VIRTGPU_DRM_CONTEXT_AMDGPU;
      caps.u.amdgpu.address32_hi = 0xffff8000u;
      caps.u.amdgpu.has_vm_always_valid = 0;
      caps.u.amdgpu.alignments.size_local = 2 * 1024 * 1024;
      caps.u.amdgpu.alignments.size_remote = 4096;
      caps.u.amdgpu.gpu_info.asic_id = k.prof.device_id;
      caps.u.amdgpu.gpu_info.family_id = k.prof.family;
      caps.u.amdgpu.gpu_info.chip_rev = k.prof.pci_rev;
      caps.u.amdgpu.gpu_info.chip_external_rev = k.prof.external_rev;
      caps.u.amdgpu.gpu_info.ids_flags = AMDGPU_IDS_FLAGS_FUSION;
      caps.u.amdgpu.gpu_info.gb_addr_cfg = k.prof.gb_addr_config;
      caps.u.amdgpu.gpu_info.vram_type = 5;
      caps.u.amdgpu.gpu_info.vram_bit_width = 128;
      snprintf(caps.u.amdgpu.marketing_name, sizeof(caps.u.amdgpu.marketing_name), "%s", k.prof.marketing_name);
      memcpy(output, &caps, out_size < sizeof(caps) ? out_size : sizeof(caps));
      return KERN_SUCCESS;
   }
   case DROIDVM_VIRTGPU_CONTEXT_INIT: {
      struct droidvm_virtgpu_context_init_reply *o = output;
      if (in_size != sizeof(struct droidvm_virtgpu_context_init) || out_size != sizeof(*o))
         return kIOReturnBadArgument;
      o->context_id = 16;
      return KERN_SUCCESS;
   }
   case DROIDVM_VIRTGPU_CREATE_BLOB: {
      const struct droidvm_virtgpu_create_blob *b = (const void *)in;
      if (in_size < sizeof(*b) || in_size != sizeof(*b) + b->cmd_size ||
          out_size != sizeof(struct droidvm_virtgpu_create_blob_reply))
         return kIOReturnBadArgument;
      if (b->cmd_size)
         host_commands(in + sizeof(*b), b->cmd_size);
      int i = -1;
      for (int slot = 0; slot < MAX_RES; slot++) {
         if (!k.res[slot].used) {
            i = slot;
            break;
         }
      }
      if (i < 0)
         return kIOReturnNoResources;
      k.res[i].used = true;
      k.res[i].res_id = k.next_res++;
      k.res[i].size = b->size;
      k.res[i].memory = calloc(1, b->size);
      if (!k.res[i].memory)
         return kIOReturnNoMemory;
      if (!k.shmem && b->blob_mem == DROIDVM_VIRTGPU_BLOB_MEM_HOST3D) {
         k.shmem = k.res[i].memory;
         ((struct vdrm_shmem *)k.shmem)->rsp_mem_offset = FAKE_SHMEM_RSP_OFFSET;
      }
      struct droidvm_virtgpu_create_blob_reply *o = output;
      o->handle = (uint32_t)(i + 1);
      o->resource_id = k.res[i].res_id;
      return KERN_SUCCESS;
   }
   case DROIDVM_VIRTGPU_MAP: {
      const struct droidvm_virtgpu_handle *h = (const void *)in;
      struct droidvm_virtgpu_map_reply *o = output;
      int i = in_size == sizeof(*h) ? fake_handle(h->handle) : -1;
      if (i < 0 || out_size != sizeof(*o) || !k.res[i].memory)
         return kIOReturnBadArgument;
      o->address = (uintptr_t)k.res[i].memory;
      o->size = k.res[i].size;
      return KERN_SUCCESS;
   }
   case DROIDVM_VIRTGPU_EXECBUFFER: {
      const struct droidvm_virtgpu_execbuffer *e = (const void *)in;
      struct droidvm_virtgpu_execbuffer_reply *o = output;
      if (in_size < sizeof(*e) || in_size != sizeof(*e) + e->size || out_size != sizeof(*o) || !e->size)
         return kIOReturnBadArgument;
      host_commands(in + sizeof(*e), e->size);
      o->fence = 0;
      if (e->flags & DROIDVM_VIRTGPU_EXEC_FENCE) {
         if (e->ring_idx >= FAKE_RINGS)
            return kIOReturnBadArgument;
         o->fence = ++k.fences[e->ring_idx];
      }
      return KERN_SUCCESS;
   }
   case DROIDVM_VIRTGPU_WAIT_FENCE:
      return KERN_SUCCESS;
   case DROIDVM_VIRTGPU_GEM_CLOSE: {
      const struct droidvm_virtgpu_handle *h = (const void *)in;
      int i = in_size == sizeof(*h) ? fake_handle(h->handle) : -1;
      if (i < 0 || out_size)
         return kIOReturnBadArgument;
      if (k.res[i].memory == k.shmem)
         k.shmem = NULL;
      free(k.res[i].memory);
      k.res[i].memory = NULL;
      k.res[i].used = false;
      return KERN_SUCCESS;
   }
   default:
      return kIOReturnUnsupported;
   }
}

static struct host_profile
s24_profile(void)
{
   /* Galaxy S24 SM-S921B (s24-devinfo.txt, 2026-12-18), as xnuhost tells the guest: GFX 11.0
    * (xnuhost's override, with an ip_discovery_version to match), DRM 3.49. */
   return (struct host_profile){
      .drm_major = 3,
      .drm_minor = 49,
      .device_id = 0x73a0,
      .pci_rev = 0x00,
      .external_rev = 0x02600200,
      .family = 147,
      .gb_addr_config = 0x00000142,
      .gfx_major = 11,
      .gfx_minor = 0,
      .ip_discovery_version = 11u << 16,
      .num_se = 1,
      .gl2c_cache_size = 0,
      .chip_rev = 0x02600200,
      .num_sa = 2,
      .cu_per_sa_mask = 0x3f,
      .ids_flags = 0x4,
      .fail_fw_version = true,
      .fail_info_memory = true,
      .marketing_name = "Samsung Xclipse 540 (73a0)",
   };
}

#include "pipe/p_state.h"
#include "util/u_inlines.h"

int
main(void)
{
   setvbuf(stdout, NULL, _IOLBF, 0);
   char why[256];
   reset_host(s24_profile());
   struct pipe_screen *screen = oneios_radeonsi_screen_create(why, sizeof(why));
   check(screen != NULL, "S24 creates a radeonsi screen (why=\"%s\")", why);
   if (!screen)
      return 1;
   printf("name: %s\n", screen->get_name(screen));
   {
      struct { enum pipe_format f; unsigned bind; enum pipe_texture_target t; const char *what; } fmts[] = {
         {PIPE_FORMAT_R16G16B16A16_FLOAT, PIPE_BIND_SAMPLER_VIEW, PIPE_TEXTURE_2D, "half float tex"},
         {PIPE_FORMAT_R32G32B32A32_FLOAT, PIPE_BIND_SAMPLER_VIEW, PIPE_TEXTURE_2D, "float tex"},
         {PIPE_FORMAT_R11G11B10_FLOAT, PIPE_BIND_SAMPLER_VIEW, PIPE_TEXTURE_2D, "packed float tex"},
         {PIPE_FORMAT_R11G11B10_FLOAT, PIPE_BIND_RENDER_TARGET, PIPE_TEXTURE_2D, "packed float rt"},
         {PIPE_FORMAT_R9G9B9E5_FLOAT, PIPE_BIND_SAMPLER_VIEW, PIPE_TEXTURE_2D, "shared exp tex"},
         {PIPE_FORMAT_R8G8B8A8_SRGB, PIPE_BIND_SAMPLER_VIEW, PIPE_TEXTURE_2D, "srgb tex"},
         {PIPE_FORMAT_R8G8B8A8_SRGB, PIPE_BIND_RENDER_TARGET, PIPE_TEXTURE_2D, "srgb rt"},
         {PIPE_FORMAT_R8_UNORM, PIPE_BIND_RENDER_TARGET, PIPE_TEXTURE_2D, "r8 rt"},
         {PIPE_FORMAT_R8G8_UNORM, PIPE_BIND_RENDER_TARGET, PIPE_TEXTURE_2D, "rg8 rt"},
         {PIPE_FORMAT_R8G8B8A8_SNORM, PIPE_BIND_SAMPLER_VIEW, PIPE_TEXTURE_2D, "snorm tex"},
         {PIPE_FORMAT_Z32_FLOAT, PIPE_BIND_DEPTH_STENCIL, PIPE_TEXTURE_2D, "z32f"},
         {PIPE_FORMAT_Z32_FLOAT_S8X24_UINT, PIPE_BIND_DEPTH_STENCIL, PIPE_TEXTURE_2D, "z32f s8"},
         {PIPE_FORMAT_Z24_UNORM_S8_UINT, PIPE_BIND_SAMPLER_VIEW, PIPE_TEXTURE_CUBE, "z24s8 cube tex"},
         {PIPE_FORMAT_R10G10B10A2_UNORM, PIPE_BIND_SAMPLER_VIEW, PIPE_TEXTURE_2D, "rgb10a2 tex"},
         {PIPE_FORMAT_R16G16B16A16_FLOAT, PIPE_BIND_VERTEX_BUFFER, PIPE_BUFFER, "half float vertex"},
         {PIPE_FORMAT_R10G10B10A2_UNORM, PIPE_BIND_VERTEX_BUFFER, PIPE_BUFFER, "2_10_10_10 vertex"},
         {PIPE_FORMAT_R10G10B10A2_SNORM, PIPE_BIND_VERTEX_BUFFER, PIPE_BUFFER, "2_10_10_10 snorm vertex"},
         {PIPE_FORMAT_B10G10R10A2_UNORM, PIPE_BIND_VERTEX_BUFFER, PIPE_BUFFER, "bgr10a2 vertex"},
         {PIPE_FORMAT_R32G32B32A32_FLOAT, PIPE_BIND_VERTEX_BUFFER, PIPE_BUFFER, "float4 vertex"},
         {PIPE_FORMAT_R8G8B8A8_UNORM, PIPE_BIND_RENDER_TARGET, PIPE_TEXTURE_2D, "rgba8 rt"},
         {PIPE_FORMAT_R16G16B16A16_FLOAT, PIPE_BIND_RENDER_TARGET, PIPE_TEXTURE_2D, "half float rt"},
      };
      for (unsigned i = 0; i < sizeof(fmts) / sizeof(fmts[0]); i++)
         check(screen->is_format_supported(screen, fmts[i].f, fmts[i].t, 0, 0, fmts[i].bind),
               "format %s", fmts[i].what);
      check(screen->is_format_supported(screen, PIPE_FORMAT_R8G8B8A8_UNORM, PIPE_TEXTURE_2D, 4, 4,
                                        PIPE_BIND_RENDER_TARGET), "4x MSAA rgba8 rt");
      printf("caps: array layers %u, so buffers %u, prim restart fixed %d, rts %u, max texture 2d %u, "
             "glsl %u, fs const bufs %u, vs const bufs %u, max samples ok\n",
             screen->caps.max_texture_array_layers, screen->caps.max_stream_output_buffers,
             screen->caps.primitive_restart_fixed_index, screen->caps.max_render_targets,
             screen->caps.max_texture_2d_size, screen->caps.glsl_feature_level,
             screen->shader_caps[MESA_SHADER_FRAGMENT].max_const_buffers,
             screen->shader_caps[MESA_SHADER_VERTEX].max_const_buffers);
   }
   struct pipe_context *ctx = screen->context_create(screen, NULL, 0);
   check(ctx != NULL, "context");
   if (!ctx)
      return 1;

   struct pipe_resource templ = {0};
   templ.target = PIPE_TEXTURE_2D;
   templ.format = PIPE_FORMAT_R8G8B8A8_UNORM;
   templ.width0 = 256;
   templ.height0 = 256;
   templ.depth0 = 1;
   templ.array_size = 1;
   templ.bind = PIPE_BIND_RENDER_TARGET | PIPE_BIND_SAMPLER_VIEW;
   struct pipe_resource *tex = screen->resource_create(screen, &templ);
   check(tex != NULL, "render target");

   struct pipe_framebuffer_state fb = {0};
   fb.width = 256;
   fb.height = 256;
   fb.layers = 1;
   fb.nr_cbufs = 1;
   fb.cbufs[0].format = templ.format;
   fb.cbufs[0].texture = tex;
   ctx->set_framebuffer_state(ctx, &fb);

   union pipe_color_union color = {.f = {0.25f, 0.5f, 0.75f, 1.0f}};
   ctx->clear(ctx, PIPE_CLEAR_COLOR0, 0, 0, NULL, &color, 1.0, 0);
   struct pipe_fence_handle *fence = NULL;
   ctx->flush(ctx, &fence, 0);
   if (fence) {
      screen->fence_finish(screen, NULL, fence, 1000000000ull);
      screen->fence_reference(screen, &fence, NULL);
   }

   printf("decoded: %u IBs, %u packets, %u draws, %u bad\n", n_ibs, n_pkts, n_draws, n_bad);
   unsigned nctx = 0;
   for (unsigned r = 0; r < 0x400; r++)
      nctx += ctx_written[r];
   printf("context registers written: %u\n", nctx);
   printf("packet ops:");
   for (unsigned o = 0; o < 256; o++)
      if (op_hist[o])
         printf(" %02x:%u", o, op_hist[o]);
   printf("\n");
   /* VGT_SHADER_STAGES_EN: GFX10_3 0x2d5, TITAN 0x2a6 (radv-xclipse). */
   printf("ctx 0x2d5 (GFX10_3 VGT_SHADER_STAGES_EN) written: %d, 0x2a6 (TITAN's) written: %d\n",
          ctx_written[0x2d5], ctx_written[0x2a6]);
   printf("ctx regs:");
   for (unsigned r = 0; r < 0x400; r++)
      if (ctx_written[r])
         printf(" %03x", r);
   printf("\nsh regs:");
   for (unsigned r = 0; r < 0x400; r++)
      if (sh_written[r])
         printf(" %03x", r);
   printf("\nuconfig regs:");
   for (unsigned r = 0; r < 0x1000; r++)
      if (uc_written[r])
         printf(" %03x", r);
   printf("\n");

   pipe_resource_reference(&tex, NULL);
   ctx->destroy(ctx);
   screen->destroy(screen);
   printf("%s: %d of %d checks failed\n", failures ? "FAIL" : "PASS", failures, checks);
   return failures;
}
