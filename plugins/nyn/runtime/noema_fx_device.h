/*
 * noema_fx_device.h: the interface of the device family's C machine (WG-6397).
 *
 * `noema_fx_device.c` executes a flat word array, a plan, op by op against Vulkan. It is mechanism only:
 * every decision (validation, the state machine of passes, barriers, every refusal that does not depend
 * on the GPU) is Noema's and is made before a plan is built. The plan encoding and the op table are
 * section 12 of `docs/design/p8-runtime-port.md`.
 *
 * Include order: `noema_vk_cache` (codegen/runtime/noema_fx_vk.c) must be declared before this header, as
 * in the unity build the executor part is compiled from. Compile the machine with
 * `-I plugins/nyn/runtime` so that it finds this header.
 */
#ifndef NOEMA_FX_DEVICE_H
#define NOEMA_FX_DEVICE_H

#include <stdint.h>

/*
 * The result of one plan.
 *   ok      1 when every op ran, 0 when one failed (the first failing op stops the plan)
 *   phase   the failing op's `phase` field (0 on success); the machine never changes it
 *   reason  nyn's NYN_DV_R_* number (NynPlugin.FxDev.r*), 0 on success
 *   index   the failing op's `index` field, or what the op overrides it with (a resource, pipeline or
 *           layout id, exactly as nyn names it)
 *   native  the failing Vulkan call's VkResult (0 when the failure is not a Vulkan result)
 *   gpu_ns  the GPU time of the plan's submit windows (the sum of each window's first-to-last stamp span)
 */
typedef struct {
  uint32_t ok;
  uint32_t phase;
  uint32_t reason;
  uint32_t index;
  int32_t native;
  uint64_t gpu_ns;
} noema_dev_result;

/* Runs one plan, `plan[0..n)`: [sid, op, op, ...]. Stops at the first failing op. A failing plan leaves its
 * session usable for the next plan; a plan [sid, CLOSE_SESSION] destroys whatever the session holds,
 * also when its creation failed halfway. */
void noema_dev_exec(noema_vk_cache *cache, const uint64_t *plan, uint64_t n, noema_dev_result *out);

/* The bytes produced by the last READ_BACK op of the last plan; valid until the next noema_dev_exec. */
const uint8_t *noema_dev_bytes(uint64_t *n);

/* The op log (see `noema_fx_device.c`): `printf`-style with four numeric arguments, appended and flushed. */
void noema_dv_log(const char *format, uint64_t a, uint64_t b, uint64_t c, uint64_t d);
int noema_dv_verbose(void);

/* shim additions needed: Vulkan commands this machine calls that `codegen/runtime/noema_fx_vk.c` does not
 * yet forward. Each follows the shim's conventions (dispatchable handles `void *`, non-dispatchable
 * `uint64_t`, structures `const void *`, every function answers the command's VkResult or 0). */
int32_t noema_vkCmdClearDepthStencilImage(noema_vk_cache *cache, void *commandBuffer, uint64_t image, uint32_t layout, const void *value, uint32_t rangeCount, const void *ranges);
int32_t noema_vkCmdCopyImage(noema_vk_cache *cache, void *commandBuffer, uint64_t source, uint32_t sourceLayout, uint64_t destination, uint32_t destinationLayout, uint32_t regionCount, const void *regions);
int32_t noema_vkCmdDispatch(noema_vk_cache *cache, void *commandBuffer, uint32_t x, uint32_t y, uint32_t z);
int32_t noema_vkCmdDispatchIndirect(noema_vk_cache *cache, void *commandBuffer, uint64_t buffer, uint64_t offset);
int32_t noema_vkCmdDrawIndirect(noema_vk_cache *cache, void *commandBuffer, uint64_t buffer, uint64_t offset, uint32_t drawCount, uint32_t stride);
int32_t noema_vkCmdFillBuffer(noema_vk_cache *cache, void *commandBuffer, uint64_t buffer, uint64_t offset, uint64_t size, uint32_t data);
int32_t noema_vkCmdPushConstants(noema_vk_cache *cache, void *commandBuffer, uint64_t layout, uint32_t stages, uint32_t offset, uint32_t size, const void *values);
int32_t noema_vkCmdSetBlendConstants(noema_vk_cache *cache, void *commandBuffer, const float *constants);
int32_t noema_vkCmdSetStencilReference(noema_vk_cache *cache, void *commandBuffer, uint32_t face, uint32_t reference);
int32_t noema_vkDestroyDescriptorPool(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkDestroyDescriptorSetLayout(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkDestroyImageView(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkDestroyQueryPool(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkDestroySampler(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkEnumerateDeviceExtensionProperties(noema_vk_cache *cache, void *physicalDevice, const char *layer, uint32_t *count, void *properties);
int32_t noema_vkResetFences(noema_vk_cache *cache, void *device, uint32_t count, const uint64_t *fences);
/* end of shim additions needed */

#endif /* NOEMA_FX_DEVICE_H */
