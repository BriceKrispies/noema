/*
 * noema_fx_vk_more.c: the Vulkan commands the device family's machine calls that the shim `noema_fx_vk.c`
 * does not forward yet (WG-6397). The shim is another task's trusted-base file and is left as it is; these
 * seventeen follow its conventions (a dispatchable handle is `void *`, a non-dispatchable one `uint64_t`, a
 * structure `const void *`, the answer is the command's VkResult or 0, `NOEMA_VK_NOT_PRESENT` when the loader
 * lacks the command). Mechanism only: each resolves its name in the loader module the shim already loaded,
 * and forwards. Appended after `noema_fx_vk.c` in the unity text. When the shim gains them, this file goes.
 */

static void *noema_vk_more_proc(const char *name)
{
  HMODULE module = GetModuleHandleA(NOEMA_VK_MODULE);
  return (module == NULL) ? NULL : (void *)GetProcAddress(module, name);
}

int32_t noema_vkCmdClearDepthStencilImage(noema_vk_cache *cache, void *commandBuffer, uint64_t image, uint32_t layout, const void *value, uint32_t rangeCount, const void *ranges)
{
  void (*fn)(void *, uint64_t, uint32_t, const void *, uint32_t, const void *) = (void (*)(void *, uint64_t, uint32_t, const void *, uint32_t, const void *))noema_vk_more_proc("vkCmdClearDepthStencilImage");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, image, layout, value, rangeCount, ranges);
  return 0;
}

int32_t noema_vkCmdCopyImage(noema_vk_cache *cache, void *commandBuffer, uint64_t source, uint32_t sourceLayout, uint64_t destination, uint32_t destinationLayout, uint32_t regionCount, const void *regions)
{
  void (*fn)(void *, uint64_t, uint32_t, uint64_t, uint32_t, uint32_t, const void *) = (void (*)(void *, uint64_t, uint32_t, uint64_t, uint32_t, uint32_t, const void *))noema_vk_more_proc("vkCmdCopyImage");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, source, sourceLayout, destination, destinationLayout, regionCount, regions);
  return 0;
}

int32_t noema_vkCmdDispatch(noema_vk_cache *cache, void *commandBuffer, uint32_t x, uint32_t y, uint32_t z)
{
  void (*fn)(void *, uint32_t, uint32_t, uint32_t) = (void (*)(void *, uint32_t, uint32_t, uint32_t))noema_vk_more_proc("vkCmdDispatch");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, x, y, z);
  return 0;
}

int32_t noema_vkCmdDispatchIndirect(noema_vk_cache *cache, void *commandBuffer, uint64_t buffer, uint64_t offset)
{
  void (*fn)(void *, uint64_t, uint64_t) = (void (*)(void *, uint64_t, uint64_t))noema_vk_more_proc("vkCmdDispatchIndirect");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, buffer, offset);
  return 0;
}

int32_t noema_vkCmdDrawIndirect(noema_vk_cache *cache, void *commandBuffer, uint64_t buffer, uint64_t offset, uint32_t drawCount, uint32_t stride)
{
  void (*fn)(void *, uint64_t, uint64_t, uint32_t, uint32_t) = (void (*)(void *, uint64_t, uint64_t, uint32_t, uint32_t))noema_vk_more_proc("vkCmdDrawIndirect");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, buffer, offset, drawCount, stride);
  return 0;
}

int32_t noema_vkCmdFillBuffer(noema_vk_cache *cache, void *commandBuffer, uint64_t buffer, uint64_t offset, uint64_t size, uint32_t data)
{
  void (*fn)(void *, uint64_t, uint64_t, uint64_t, uint32_t) = (void (*)(void *, uint64_t, uint64_t, uint64_t, uint32_t))noema_vk_more_proc("vkCmdFillBuffer");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, buffer, offset, size, data);
  return 0;
}

int32_t noema_vkCmdPushConstants(noema_vk_cache *cache, void *commandBuffer, uint64_t layout, uint32_t stages, uint32_t offset, uint32_t size, const void *values)
{
  void (*fn)(void *, uint64_t, uint32_t, uint32_t, uint32_t, const void *) = (void (*)(void *, uint64_t, uint32_t, uint32_t, uint32_t, const void *))noema_vk_more_proc("vkCmdPushConstants");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, layout, stages, offset, size, values);
  return 0;
}

int32_t noema_vkCmdSetBlendConstants(noema_vk_cache *cache, void *commandBuffer, const float *constants)
{
  void (*fn)(void *, const float *) = (void (*)(void *, const float *))noema_vk_more_proc("vkCmdSetBlendConstants");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, constants);
  return 0;
}

int32_t noema_vkCmdSetStencilReference(noema_vk_cache *cache, void *commandBuffer, uint32_t face, uint32_t reference)
{
  void (*fn)(void *, uint32_t, uint32_t) = (void (*)(void *, uint32_t, uint32_t))noema_vk_more_proc("vkCmdSetStencilReference");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, face, reference);
  return 0;
}

int32_t noema_vkDestroyDescriptorPool(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_more_proc("vkDestroyDescriptorPool");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkDestroyDescriptorSetLayout(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_more_proc("vkDestroyDescriptorSetLayout");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkDestroyImageView(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_more_proc("vkDestroyImageView");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkDestroyQueryPool(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_more_proc("vkDestroyQueryPool");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkDestroySampler(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_more_proc("vkDestroySampler");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkEnumerateDeviceExtensionProperties(noema_vk_cache *cache, void *physicalDevice, const char *layer, uint32_t *count, void *properties)
{
  int32_t (*fn)(void *, const char *, uint32_t *, void *) = (int32_t (*)(void *, const char *, uint32_t *, void *))noema_vk_more_proc("vkEnumerateDeviceExtensionProperties");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(physicalDevice, layer, count, properties);
}

int32_t noema_vkGetPhysicalDeviceFeatures2(noema_vk_cache *cache, void *physicalDevice, void *features)
{
  void (*fn)(void *, void *) = (void (*)(void *, void *))noema_vk_more_proc("vkGetPhysicalDeviceFeatures2");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(physicalDevice, features);
  return 0;
}

int32_t noema_vkResetFences(noema_vk_cache *cache, void *device, uint32_t count, const uint64_t *fences)
{
  int32_t (*fn)(void *, uint32_t, const uint64_t *) = (int32_t (*)(void *, uint32_t, const uint64_t *))noema_vk_more_proc("vkResetFences");

  (void)cache;
  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, count, fences);
}
