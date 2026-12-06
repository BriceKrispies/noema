/*
 * noema_fx_vk.c: the Vulkan shim of the Noema GPU executor (WG-6309, G3). TRUSTED BASE.
 *
 * Mechanism only. It names the Vulkan commands the nyn GPU executor uses (the 89 `vk*` entry points of
 * `executors/effect/nyn_effect_vulkan.h`, `nyn_effect_blit.h` and `nyn_effect_timing.h`), finds them in
 * the loader module, and forwards a call. It makes no decision: it validates no argument, keeps no
 * handle table, orders no call, and counts nothing. Whether a request may reach it is decided before,
 * by `Noema.Authority.authorize` for the `host.gpu.*` kinds (codes 40 to 47 of `noema_rt.c`); what a
 * request means is Noema definitions' business (`plugins/nyn/NynPlugin/FxGpu*.lean`).
 *
 * The trust it adds: the Vulkan loader (`vulkan-1.dll`, named by a constant, never by a program) and
 * the driver behind it run in this process. The shim loads exactly that one module name from the
 * system directory, so a program cannot choose a library. Nothing here calls a Vulkan command at load
 * time; `noema_vk_proc` resolves a name only when a caller asks for its slot.
 *
 * A command is reached through a `noema_vk_cache`, one per batch, as nyn's `nyn_vk_proc_cache` is: a
 * slot is looked up at most once, and its answer (a pointer or NULL) is remembered. A command the
 * loader does not export is answered `NOEMA_VK_NOT_PRESENT`; every forwarding function returns the
 * command's `VkResult` as an `int32_t`, or 0 for a command that returns nothing.
 *
 * Handles are opaque: a dispatchable handle is `void *`, a non-dispatchable one is `uint64_t` (the ABI
 * of 64-bit Vulkan), and every structure is `const void *` or `void *`, so no Vulkan header is needed.
 * The structures' layout is the caller's, exactly as it is nyn's.
 *
 * Compiled with the pinned MinGW gcc without warnings (`-Wall -Wextra`). It is never run on the host
 * except through the sandbox, and a GPU round goes through the coordinator's GPU lock.
 */
#include <stddef.h>
#include <stdint.h>
#include <windows.h>

#define NOEMA_VK_MODULE "vulkan-1.dll"
#define NOEMA_VK_NAME_BYTES 48
/* what a forwarding function answers for a command the loader does not export (not a VkResult value) */
#define NOEMA_VK_NOT_PRESENT ((int32_t)-1000000007)

#include <string.h>

/* Slots: one per command name, in the order of the table below. */
enum {
  NOEMA_VK_SLOT_ACQUIRENEXTIMAGEKHR = 0,
  NOEMA_VK_SLOT_ALLOCATECOMMANDBUFFERS = 1,
  NOEMA_VK_SLOT_ALLOCATEDESCRIPTORSETS = 2,
  NOEMA_VK_SLOT_ALLOCATEMEMORY = 3,
  NOEMA_VK_SLOT_BEGINCOMMANDBUFFER = 4,
  NOEMA_VK_SLOT_BINDBUFFERMEMORY = 5,
  NOEMA_VK_SLOT_BINDIMAGEMEMORY = 6,
  NOEMA_VK_SLOT_CMDBEGINQUERY = 7,
  NOEMA_VK_SLOT_CMDBEGINRENDERING = 8,
  NOEMA_VK_SLOT_CMDBEGINRENDERINGKHR = 9,
  NOEMA_VK_SLOT_CMDBINDDESCRIPTORSETS = 10,
  NOEMA_VK_SLOT_CMDBINDINDEXBUFFER = 11,
  NOEMA_VK_SLOT_CMDBINDPIPELINE = 12,
  NOEMA_VK_SLOT_CMDBINDVERTEXBUFFERS = 13,
  NOEMA_VK_SLOT_CMDBLITIMAGE = 14,
  NOEMA_VK_SLOT_CMDCLEARCOLORIMAGE = 15,
  NOEMA_VK_SLOT_CMDCOPYBUFFER = 16,
  NOEMA_VK_SLOT_CMDCOPYBUFFERTOIMAGE = 17,
  NOEMA_VK_SLOT_CMDCOPYIMAGETOBUFFER = 18,
  NOEMA_VK_SLOT_CMDDRAW = 19,
  NOEMA_VK_SLOT_CMDDRAWINDEXED = 20,
  NOEMA_VK_SLOT_CMDDRAWINDEXEDINDIRECT = 21,
  NOEMA_VK_SLOT_CMDENDQUERY = 22,
  NOEMA_VK_SLOT_CMDENDRENDERING = 23,
  NOEMA_VK_SLOT_CMDENDRENDERINGKHR = 24,
  NOEMA_VK_SLOT_CMDPIPELINEBARRIER = 25,
  NOEMA_VK_SLOT_CMDRESETQUERYPOOL = 26,
  NOEMA_VK_SLOT_CMDSETSCISSOR = 27,
  NOEMA_VK_SLOT_CMDSETVIEWPORT = 28,
  NOEMA_VK_SLOT_CMDWRITETIMESTAMP = 29,
  NOEMA_VK_SLOT_CREATEBUFFER = 30,
  NOEMA_VK_SLOT_CREATECOMMANDPOOL = 31,
  NOEMA_VK_SLOT_CREATECOMPUTEPIPELINES = 32,
  NOEMA_VK_SLOT_CREATEDEBUGUTILSMESSENGEREXT = 33,
  NOEMA_VK_SLOT_CREATEDESCRIPTORPOOL = 34,
  NOEMA_VK_SLOT_CREATEDESCRIPTORSETLAYOUT = 35,
  NOEMA_VK_SLOT_CREATEDEVICE = 36,
  NOEMA_VK_SLOT_CREATEFENCE = 37,
  NOEMA_VK_SLOT_CREATEGRAPHICSPIPELINES = 38,
  NOEMA_VK_SLOT_CREATEIMAGE = 39,
  NOEMA_VK_SLOT_CREATEIMAGEVIEW = 40,
  NOEMA_VK_SLOT_CREATEINSTANCE = 41,
  NOEMA_VK_SLOT_CREATEPIPELINECACHE = 42,
  NOEMA_VK_SLOT_CREATEPIPELINELAYOUT = 43,
  NOEMA_VK_SLOT_CREATEQUERYPOOL = 44,
  NOEMA_VK_SLOT_CREATESAMPLER = 45,
  NOEMA_VK_SLOT_CREATESHADERMODULE = 46,
  NOEMA_VK_SLOT_CREATESWAPCHAINKHR = 47,
  NOEMA_VK_SLOT_CREATEWIN32SURFACEKHR = 48,
  NOEMA_VK_SLOT_DESTROYBUFFER = 49,
  NOEMA_VK_SLOT_DESTROYCOMMANDPOOL = 50,
  NOEMA_VK_SLOT_DESTROYDEBUGUTILSMESSENGEREXT = 51,
  NOEMA_VK_SLOT_DESTROYDEVICE = 52,
  NOEMA_VK_SLOT_DESTROYFENCE = 53,
  NOEMA_VK_SLOT_DESTROYIMAGE = 54,
  NOEMA_VK_SLOT_DESTROYINSTANCE = 55,
  NOEMA_VK_SLOT_DESTROYPIPELINE = 56,
  NOEMA_VK_SLOT_DESTROYPIPELINELAYOUT = 57,
  NOEMA_VK_SLOT_DESTROYSHADERMODULE = 58,
  NOEMA_VK_SLOT_DESTROYSURFACEKHR = 59,
  NOEMA_VK_SLOT_DESTROYSWAPCHAINKHR = 60,
  NOEMA_VK_SLOT_DEVICEWAITIDLE = 61,
  NOEMA_VK_SLOT_ENDCOMMANDBUFFER = 62,
  NOEMA_VK_SLOT_ENUMERATEPHYSICALDEVICES = 63,
  NOEMA_VK_SLOT_FLUSHMAPPEDMEMORYRANGES = 64,
  NOEMA_VK_SLOT_FREEMEMORY = 65,
  NOEMA_VK_SLOT_GETBUFFERMEMORYREQUIREMENTS = 66,
  NOEMA_VK_SLOT_GETDEVICEQUEUE = 67,
  NOEMA_VK_SLOT_GETIMAGEMEMORYREQUIREMENTS = 68,
  NOEMA_VK_SLOT_GETINSTANCEPROCADDR = 69,
  NOEMA_VK_SLOT_GETPHYSICALDEVICEFEATURES = 70,
  NOEMA_VK_SLOT_GETPHYSICALDEVICEIMAGEFORMATPROPERTIES = 71,
  NOEMA_VK_SLOT_GETPHYSICALDEVICEMEMORYPROPERTIES = 72,
  NOEMA_VK_SLOT_GETPHYSICALDEVICEPROPERTIES = 73,
  NOEMA_VK_SLOT_GETPHYSICALDEVICEQUEUEFAMILYPROPERTIES = 74,
  NOEMA_VK_SLOT_GETPHYSICALDEVICESURFACECAPABILITIESKHR = 75,
  NOEMA_VK_SLOT_GETPHYSICALDEVICESURFACEFORMATSKHR = 76,
  NOEMA_VK_SLOT_GETPHYSICALDEVICESURFACEPRESENTMODESKHR = 77,
  NOEMA_VK_SLOT_GETPHYSICALDEVICESURFACESUPPORTKHR = 78,
  NOEMA_VK_SLOT_GETPIPELINECACHEDATA = 79,
  NOEMA_VK_SLOT_GETQUERYPOOLRESULTS = 80,
  NOEMA_VK_SLOT_GETSWAPCHAINIMAGESKHR = 81,
  NOEMA_VK_SLOT_INVALIDATEMAPPEDMEMORYRANGES = 82,
  NOEMA_VK_SLOT_MAPMEMORY = 83,
  NOEMA_VK_SLOT_QUEUEPRESENTKHR = 84,
  NOEMA_VK_SLOT_QUEUESUBMIT = 85,
  NOEMA_VK_SLOT_UNMAPMEMORY = 86,
  NOEMA_VK_SLOT_UPDATEDESCRIPTORSETS = 87,
  NOEMA_VK_SLOT_WAITFORFENCES = 88,
  NOEMA_VK_SLOT_COUNT = 89
};

static const char noema_vk_names[NOEMA_VK_SLOT_COUNT][NOEMA_VK_NAME_BYTES] = {
  "vkAcquireNextImageKHR",
  "vkAllocateCommandBuffers",
  "vkAllocateDescriptorSets",
  "vkAllocateMemory",
  "vkBeginCommandBuffer",
  "vkBindBufferMemory",
  "vkBindImageMemory",
  "vkCmdBeginQuery",
  "vkCmdBeginRendering",
  "vkCmdBeginRenderingKHR",
  "vkCmdBindDescriptorSets",
  "vkCmdBindIndexBuffer",
  "vkCmdBindPipeline",
  "vkCmdBindVertexBuffers",
  "vkCmdBlitImage",
  "vkCmdClearColorImage",
  "vkCmdCopyBuffer",
  "vkCmdCopyBufferToImage",
  "vkCmdCopyImageToBuffer",
  "vkCmdDraw",
  "vkCmdDrawIndexed",
  "vkCmdDrawIndexedIndirect",
  "vkCmdEndQuery",
  "vkCmdEndRendering",
  "vkCmdEndRenderingKHR",
  "vkCmdPipelineBarrier",
  "vkCmdResetQueryPool",
  "vkCmdSetScissor",
  "vkCmdSetViewport",
  "vkCmdWriteTimestamp",
  "vkCreateBuffer",
  "vkCreateCommandPool",
  "vkCreateComputePipelines",
  "vkCreateDebugUtilsMessengerEXT",
  "vkCreateDescriptorPool",
  "vkCreateDescriptorSetLayout",
  "vkCreateDevice",
  "vkCreateFence",
  "vkCreateGraphicsPipelines",
  "vkCreateImage",
  "vkCreateImageView",
  "vkCreateInstance",
  "vkCreatePipelineCache",
  "vkCreatePipelineLayout",
  "vkCreateQueryPool",
  "vkCreateSampler",
  "vkCreateShaderModule",
  "vkCreateSwapchainKHR",
  "vkCreateWin32SurfaceKHR",
  "vkDestroyBuffer",
  "vkDestroyCommandPool",
  "vkDestroyDebugUtilsMessengerEXT",
  "vkDestroyDevice",
  "vkDestroyFence",
  "vkDestroyImage",
  "vkDestroyInstance",
  "vkDestroyPipeline",
  "vkDestroyPipelineLayout",
  "vkDestroyShaderModule",
  "vkDestroySurfaceKHR",
  "vkDestroySwapchainKHR",
  "vkDeviceWaitIdle",
  "vkEndCommandBuffer",
  "vkEnumeratePhysicalDevices",
  "vkFlushMappedMemoryRanges",
  "vkFreeMemory",
  "vkGetBufferMemoryRequirements",
  "vkGetDeviceQueue",
  "vkGetImageMemoryRequirements",
  "vkGetInstanceProcAddr",
  "vkGetPhysicalDeviceFeatures",
  "vkGetPhysicalDeviceImageFormatProperties",
  "vkGetPhysicalDeviceMemoryProperties",
  "vkGetPhysicalDeviceProperties",
  "vkGetPhysicalDeviceQueueFamilyProperties",
  "vkGetPhysicalDeviceSurfaceCapabilitiesKHR",
  "vkGetPhysicalDeviceSurfaceFormatsKHR",
  "vkGetPhysicalDeviceSurfacePresentModesKHR",
  "vkGetPhysicalDeviceSurfaceSupportKHR",
  "vkGetPipelineCacheData",
  "vkGetQueryPoolResults",
  "vkGetSwapchainImagesKHR",
  "vkInvalidateMappedMemoryRanges",
  "vkMapMemory",
  "vkQueuePresentKHR",
  "vkQueueSubmit",
  "vkUnmapMemory",
  "vkUpdateDescriptorSets",
  "vkWaitForFences",
};


typedef struct {
  void *module;                          /* the loader module, once found */
  uint8_t module_tried;                  /* 1 once the module has been asked for */
  uint8_t tried[NOEMA_VK_SLOT_COUNT];    /* 1 once the slot has been resolved */
  void *procs[NOEMA_VK_SLOT_COUNT];      /* the command, or NULL when the loader lacks it */
} noema_vk_cache;

/* the interface, for a translation unit that appends this file to its own */
void noema_vk_cache_clear(noema_vk_cache *cache);
const char *noema_vk_name(int32_t slot);
void *noema_vk_module(noema_vk_cache *cache);
void *noema_vk_proc(noema_vk_cache *cache, int32_t slot);
void *noema_vk_proc_either(noema_vk_cache *cache, int32_t first, int32_t second);
void *noema_vk_get_instance_proc(noema_vk_cache *cache, void *instance, const char *name);
int32_t noema_vkAcquireNextImageKHR(noema_vk_cache *cache, void *device, uint64_t swapchain, uint64_t timeout, uint64_t semaphore, uint64_t fence, uint32_t *index);
int32_t noema_vkAllocateCommandBuffers(noema_vk_cache *cache, void *device, const void *allocateInfo, void **out);
int32_t noema_vkAllocateDescriptorSets(noema_vk_cache *cache, void *device, const void *allocateInfo, uint64_t *sets);
int32_t noema_vkAllocateMemory(noema_vk_cache *cache, void *device, const void *allocateInfo, const void *allocator, uint64_t *out);
int32_t noema_vkBeginCommandBuffer(noema_vk_cache *cache, void *commandBuffer, const void *beginInfo);
int32_t noema_vkBindBufferMemory(noema_vk_cache *cache, void *device, uint64_t buffer, uint64_t memory, uint64_t offset);
int32_t noema_vkBindImageMemory(noema_vk_cache *cache, void *device, uint64_t image, uint64_t memory, uint64_t offset);
int32_t noema_vkCmdBeginQuery(noema_vk_cache *cache, void *commandBuffer, uint64_t pool, uint32_t query, uint32_t flags);
int32_t noema_vkCmdBeginRendering(noema_vk_cache *cache, void *commandBuffer, const void *renderingInfo);
int32_t noema_vkCmdBeginRenderingKHR(noema_vk_cache *cache, void *commandBuffer, const void *renderingInfo);
int32_t noema_vkCmdBindDescriptorSets(noema_vk_cache *cache, void *commandBuffer, uint32_t bindPoint, uint64_t layout, uint32_t first, uint32_t count, const uint64_t *sets, uint32_t dynamicCount, const uint32_t *dynamicOffsets);
int32_t noema_vkCmdBindIndexBuffer(noema_vk_cache *cache, void *commandBuffer, uint64_t buffer, uint64_t offset, uint32_t indexType);
int32_t noema_vkCmdBindPipeline(noema_vk_cache *cache, void *commandBuffer, uint32_t bindPoint, uint64_t pipeline);
int32_t noema_vkCmdBindVertexBuffers(noema_vk_cache *cache, void *commandBuffer, uint32_t first, uint32_t count, const uint64_t *buffers, const uint64_t *offsets);
int32_t noema_vkCmdBlitImage(noema_vk_cache *cache, void *commandBuffer, uint64_t source, uint32_t sourceLayout, uint64_t destination, uint32_t destinationLayout, uint32_t regionCount, const void *regions, uint32_t filter);
int32_t noema_vkCmdClearColorImage(noema_vk_cache *cache, void *commandBuffer, uint64_t image, uint32_t layout, const void *color, uint32_t rangeCount, const void *ranges);
int32_t noema_vkCmdCopyBuffer(noema_vk_cache *cache, void *commandBuffer, uint64_t source, uint64_t destination, uint32_t regionCount, const void *regions);
int32_t noema_vkCmdCopyBufferToImage(noema_vk_cache *cache, void *commandBuffer, uint64_t buffer, uint64_t image, uint32_t layout, uint32_t regionCount, const void *regions);
int32_t noema_vkCmdCopyImageToBuffer(noema_vk_cache *cache, void *commandBuffer, uint64_t image, uint32_t layout, uint64_t buffer, uint32_t regionCount, const void *regions);
int32_t noema_vkCmdDraw(noema_vk_cache *cache, void *commandBuffer, uint32_t vertexCount, uint32_t instanceCount, uint32_t firstVertex, uint32_t firstInstance);
int32_t noema_vkCmdDrawIndexed(noema_vk_cache *cache, void *commandBuffer, uint32_t indexCount, uint32_t instanceCount, uint32_t firstIndex, int32_t vertexOffset, uint32_t firstInstance);
int32_t noema_vkCmdDrawIndexedIndirect(noema_vk_cache *cache, void *commandBuffer, uint64_t buffer, uint64_t offset, uint32_t drawCount, uint32_t stride);
int32_t noema_vkCmdEndQuery(noema_vk_cache *cache, void *commandBuffer, uint64_t pool, uint32_t query);
int32_t noema_vkCmdEndRendering(noema_vk_cache *cache, void *commandBuffer);
int32_t noema_vkCmdEndRenderingKHR(noema_vk_cache *cache, void *commandBuffer);
int32_t noema_vkCmdPipelineBarrier(noema_vk_cache *cache, void *commandBuffer, uint32_t srcStage, uint32_t dstStage, uint32_t dependencyFlags, uint32_t memoryCount, const void *memory, uint32_t bufferCount, const void *buffer, uint32_t imageCount, const void *image);
int32_t noema_vkCmdResetQueryPool(noema_vk_cache *cache, void *commandBuffer, uint64_t pool, uint32_t first, uint32_t count);
int32_t noema_vkCmdSetScissor(noema_vk_cache *cache, void *commandBuffer, uint32_t first, uint32_t count, const void *scissors);
int32_t noema_vkCmdSetViewport(noema_vk_cache *cache, void *commandBuffer, uint32_t first, uint32_t count, const void *viewports);
int32_t noema_vkCmdWriteTimestamp(noema_vk_cache *cache, void *commandBuffer, uint32_t stage, uint64_t pool, uint32_t query);
int32_t noema_vkCreateBuffer(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateCommandPool(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateComputePipelines(noema_vk_cache *cache, void *device, uint64_t pipelineCache, uint32_t count, const void *createInfos, const void *allocator, uint64_t *pipelines);
int32_t noema_vkCreateDebugUtilsMessengerEXT(noema_vk_cache *cache, void *instance, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateDescriptorPool(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateDescriptorSetLayout(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateDevice(noema_vk_cache *cache, void *physicalDevice, const void *createInfo, const void *allocator, void **out);
int32_t noema_vkCreateFence(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateGraphicsPipelines(noema_vk_cache *cache, void *device, uint64_t pipelineCache, uint32_t count, const void *createInfos, const void *allocator, uint64_t *pipelines);
int32_t noema_vkCreateImage(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateImageView(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateInstance(noema_vk_cache *cache, const void *createInfo, const void *allocator, void **out);
int32_t noema_vkCreatePipelineCache(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreatePipelineLayout(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateQueryPool(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateSampler(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateShaderModule(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateSwapchainKHR(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkCreateWin32SurfaceKHR(noema_vk_cache *cache, void *instance, const void *createInfo, const void *allocator, uint64_t *out);
int32_t noema_vkDestroyBuffer(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkDestroyCommandPool(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkDestroyDebugUtilsMessengerEXT(noema_vk_cache *cache, void *instance, uint64_t messenger, const void *allocator);
int32_t noema_vkDestroyDevice(noema_vk_cache *cache, void *device, const void *allocator);
int32_t noema_vkDestroyFence(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkDestroyImage(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkDestroyInstance(noema_vk_cache *cache, void *instance, const void *allocator);
int32_t noema_vkDestroyPipeline(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkDestroyPipelineLayout(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkDestroyShaderModule(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkDestroySurfaceKHR(noema_vk_cache *cache, void *instance, uint64_t surface, const void *allocator);
int32_t noema_vkDestroySwapchainKHR(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator);
int32_t noema_vkDeviceWaitIdle(noema_vk_cache *cache, void *device);
int32_t noema_vkEndCommandBuffer(noema_vk_cache *cache, void *commandBuffer);
int32_t noema_vkEnumeratePhysicalDevices(noema_vk_cache *cache, void *instance, uint32_t *count, void **devices);
int32_t noema_vkFlushMappedMemoryRanges(noema_vk_cache *cache, void *device, uint32_t count, const void *ranges);
int32_t noema_vkFreeMemory(noema_vk_cache *cache, void *device, uint64_t memory, const void *allocator);
int32_t noema_vkGetBufferMemoryRequirements(noema_vk_cache *cache, void *device, uint64_t buffer, void *requirements);
int32_t noema_vkGetDeviceQueue(noema_vk_cache *cache, void *device, uint32_t family, uint32_t index, void **out);
int32_t noema_vkGetImageMemoryRequirements(noema_vk_cache *cache, void *device, uint64_t image, void *requirements);
int32_t noema_vkGetPhysicalDeviceFeatures(noema_vk_cache *cache, void *physicalDevice, void *features);
int32_t noema_vkGetPhysicalDeviceFeatures2(noema_vk_cache *cache, void *instance, void *physicalDevice, void *features);
int32_t noema_vkGetPhysicalDeviceImageFormatProperties(noema_vk_cache *cache, void *physicalDevice, uint32_t format, uint32_t type, uint32_t tiling, uint32_t usage, uint32_t flags, void *properties);
int32_t noema_vkGetPhysicalDeviceMemoryProperties(noema_vk_cache *cache, void *physicalDevice, void *properties);
int32_t noema_vkGetPhysicalDeviceProperties(noema_vk_cache *cache, void *physicalDevice, void *properties);
int32_t noema_vkGetPhysicalDeviceQueueFamilyProperties(noema_vk_cache *cache, void *physicalDevice, uint32_t *count, void *properties);
int32_t noema_vkGetPhysicalDeviceSurfaceCapabilitiesKHR(noema_vk_cache *cache, void *physicalDevice, uint64_t surface, void *capabilities);
int32_t noema_vkGetPhysicalDeviceSurfaceFormatsKHR(noema_vk_cache *cache, void *physicalDevice, uint64_t surface, uint32_t *count, void *formats);
int32_t noema_vkGetPhysicalDeviceSurfacePresentModesKHR(noema_vk_cache *cache, void *physicalDevice, uint64_t surface, uint32_t *count, uint32_t *modes);
int32_t noema_vkGetPhysicalDeviceSurfaceSupportKHR(noema_vk_cache *cache, void *physicalDevice, uint32_t family, uint64_t surface, uint32_t *supported);
int32_t noema_vkGetPipelineCacheData(noema_vk_cache *cache, void *device, uint64_t pipelineCache, uint64_t *size, void *data);
int32_t noema_vkGetQueryPoolResults(noema_vk_cache *cache, void *device, uint64_t pool, uint32_t first, uint32_t count, uint64_t dataSize, void *data, uint64_t stride, uint32_t flags);
int32_t noema_vkGetSwapchainImagesKHR(noema_vk_cache *cache, void *device, uint64_t swapchain, uint32_t *count, uint64_t *images);
int32_t noema_vkInvalidateMappedMemoryRanges(noema_vk_cache *cache, void *device, uint32_t count, const void *ranges);
int32_t noema_vkMapMemory(noema_vk_cache *cache, void *device, uint64_t memory, uint64_t offset, uint64_t size, uint32_t flags, void **data);
int32_t noema_vkQueuePresentKHR(noema_vk_cache *cache, void *queue, const void *presentInfo);
int32_t noema_vkQueueSubmit(noema_vk_cache *cache, void *queue, uint32_t submitCount, const void *submits, uint64_t fence);
int32_t noema_vkUnmapMemory(noema_vk_cache *cache, void *device, uint64_t memory);
int32_t noema_vkUpdateDescriptorSets(noema_vk_cache *cache, void *device, uint32_t writeCount, const void *writes, uint32_t copyCount, const void *copies);
int32_t noema_vkWaitForFences(noema_vk_cache *cache, void *device, uint32_t count, const uint64_t *fences, uint32_t waitAll, uint64_t timeout);

/* every slot unresolved and unlooked-for: one batch starts here */
void noema_vk_cache_clear(noema_vk_cache *cache)
{
  memset(cache, 0, sizeof *cache);
}

/* the name of a slot, or NULL outside the table */
const char *noema_vk_name(int32_t slot)
{
  return (slot < 0 || slot >= NOEMA_VK_SLOT_COUNT) ? NULL : noema_vk_names[slot];
}

/*
 * The loader module: the one already in the process, else `vulkan-1.dll` from the system directory.
 * The name is the constant above; no argument chooses a library.
 */
static void *noema_vk_module_of(noema_vk_cache *cache)
{
  if (cache->module_tried == 0) {
    cache->module_tried = 1;
    cache->module = (void *)GetModuleHandleA(NOEMA_VK_MODULE);
    if (cache->module == NULL) {
      cache->module = (void *)LoadLibraryExA(NOEMA_VK_MODULE, NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
    }
  }
  return cache->module;
}

/* the loader module of the cache, or NULL when the process has none (a probe: nothing is called) */
void *noema_vk_module(noema_vk_cache *cache)
{
  return noema_vk_module_of(cache);
}

/* one command, resolved at most once per cache; NULL for a command the loader does not export */
void *noema_vk_proc(noema_vk_cache *cache, int32_t slot)
{
  void *module;

  if (slot < 0 || slot >= NOEMA_VK_SLOT_COUNT) {
    return NULL;
  }
  if (cache->tried[slot] != 0) {
    return cache->procs[slot];
  }
  cache->tried[slot] = 1;
  module = noema_vk_module_of(cache);
  if (module == NULL) {
    return NULL;
  }
  cache->procs[slot] = (void *)GetProcAddress((HMODULE)module, noema_vk_names[slot]);
  return cache->procs[slot];
}

/* the core-or-KHR pair: the core name first, the extension name second */
void *noema_vk_proc_either(noema_vk_cache *cache, int32_t first, int32_t second)
{
  void *found = noema_vk_proc(cache, first);

  return (found != NULL) ? found : noema_vk_proc(cache, second);
}

/* `vkGetInstanceProcAddr` itself, for a caller that resolves instance and device commands by name */
void *noema_vk_get_instance_proc(noema_vk_cache *cache, void *instance, const char *name)
{
  void *(*fn)(void *, const char *) =
      (void *(*)(void *, const char *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETINSTANCEPROCADDR);

  return (fn == NULL) ? NULL : fn(instance, name);
}

/* ---- the forwarding functions ---- */

int32_t noema_vkAcquireNextImageKHR(noema_vk_cache *cache, void *device, uint64_t swapchain, uint64_t timeout, uint64_t semaphore, uint64_t fence, uint32_t *index)
{
  int32_t (*fn)(void *, uint64_t, uint64_t, uint64_t, uint64_t, uint32_t *) = (int32_t (*)(void *, uint64_t, uint64_t, uint64_t, uint64_t, uint32_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_ACQUIRENEXTIMAGEKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, swapchain, timeout, semaphore, fence, index);
}

int32_t noema_vkAllocateCommandBuffers(noema_vk_cache *cache, void *device, const void *allocateInfo, void **out)
{
  int32_t (*fn)(void *, const void *, void **) = (int32_t (*)(void *, const void *, void **))noema_vk_proc(cache, NOEMA_VK_SLOT_ALLOCATECOMMANDBUFFERS);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, allocateInfo, out);
}

int32_t noema_vkAllocateDescriptorSets(noema_vk_cache *cache, void *device, const void *allocateInfo, uint64_t *sets)
{
  int32_t (*fn)(void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_ALLOCATEDESCRIPTORSETS);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, allocateInfo, sets);
}

int32_t noema_vkAllocateMemory(noema_vk_cache *cache, void *device, const void *allocateInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_ALLOCATEMEMORY);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, allocateInfo, allocator, out);
}

int32_t noema_vkBeginCommandBuffer(noema_vk_cache *cache, void *commandBuffer, const void *beginInfo)
{
  int32_t (*fn)(void *, const void *) = (int32_t (*)(void *, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_BEGINCOMMANDBUFFER);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(commandBuffer, beginInfo);
}

int32_t noema_vkBindBufferMemory(noema_vk_cache *cache, void *device, uint64_t buffer, uint64_t memory, uint64_t offset)
{
  int32_t (*fn)(void *, uint64_t, uint64_t, uint64_t) = (int32_t (*)(void *, uint64_t, uint64_t, uint64_t))noema_vk_proc(cache, NOEMA_VK_SLOT_BINDBUFFERMEMORY);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, buffer, memory, offset);
}

int32_t noema_vkBindImageMemory(noema_vk_cache *cache, void *device, uint64_t image, uint64_t memory, uint64_t offset)
{
  int32_t (*fn)(void *, uint64_t, uint64_t, uint64_t) = (int32_t (*)(void *, uint64_t, uint64_t, uint64_t))noema_vk_proc(cache, NOEMA_VK_SLOT_BINDIMAGEMEMORY);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, image, memory, offset);
}

int32_t noema_vkCmdBeginQuery(noema_vk_cache *cache, void *commandBuffer, uint64_t pool, uint32_t query, uint32_t flags)
{
  void (*fn)(void *, uint64_t, uint32_t, uint32_t) = (void (*)(void *, uint64_t, uint32_t, uint32_t))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDBEGINQUERY);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, pool, query, flags);
  return 0;
}

int32_t noema_vkCmdBeginRendering(noema_vk_cache *cache, void *commandBuffer, const void *renderingInfo)
{
  void (*fn)(void *, const void *) = (void (*)(void *, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDBEGINRENDERING);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, renderingInfo);
  return 0;
}

int32_t noema_vkCmdBeginRenderingKHR(noema_vk_cache *cache, void *commandBuffer, const void *renderingInfo)
{
  void (*fn)(void *, const void *) = (void (*)(void *, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDBEGINRENDERINGKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, renderingInfo);
  return 0;
}

int32_t noema_vkCmdBindDescriptorSets(noema_vk_cache *cache, void *commandBuffer, uint32_t bindPoint, uint64_t layout, uint32_t first, uint32_t count, const uint64_t *sets, uint32_t dynamicCount, const uint32_t *dynamicOffsets)
{
  void (*fn)(void *, uint32_t, uint64_t, uint32_t, uint32_t, const uint64_t *, uint32_t, const uint32_t *) = (void (*)(void *, uint32_t, uint64_t, uint32_t, uint32_t, const uint64_t *, uint32_t, const uint32_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDBINDDESCRIPTORSETS);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, bindPoint, layout, first, count, sets, dynamicCount, dynamicOffsets);
  return 0;
}

int32_t noema_vkCmdBindIndexBuffer(noema_vk_cache *cache, void *commandBuffer, uint64_t buffer, uint64_t offset, uint32_t indexType)
{
  void (*fn)(void *, uint64_t, uint64_t, uint32_t) = (void (*)(void *, uint64_t, uint64_t, uint32_t))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDBINDINDEXBUFFER);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, buffer, offset, indexType);
  return 0;
}

int32_t noema_vkCmdBindPipeline(noema_vk_cache *cache, void *commandBuffer, uint32_t bindPoint, uint64_t pipeline)
{
  void (*fn)(void *, uint32_t, uint64_t) = (void (*)(void *, uint32_t, uint64_t))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDBINDPIPELINE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, bindPoint, pipeline);
  return 0;
}

int32_t noema_vkCmdBindVertexBuffers(noema_vk_cache *cache, void *commandBuffer, uint32_t first, uint32_t count, const uint64_t *buffers, const uint64_t *offsets)
{
  void (*fn)(void *, uint32_t, uint32_t, const uint64_t *, const uint64_t *) = (void (*)(void *, uint32_t, uint32_t, const uint64_t *, const uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDBINDVERTEXBUFFERS);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, first, count, buffers, offsets);
  return 0;
}

int32_t noema_vkCmdBlitImage(noema_vk_cache *cache, void *commandBuffer, uint64_t source, uint32_t sourceLayout, uint64_t destination, uint32_t destinationLayout, uint32_t regionCount, const void *regions, uint32_t filter)
{
  void (*fn)(void *, uint64_t, uint32_t, uint64_t, uint32_t, uint32_t, const void *, uint32_t) = (void (*)(void *, uint64_t, uint32_t, uint64_t, uint32_t, uint32_t, const void *, uint32_t))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDBLITIMAGE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, source, sourceLayout, destination, destinationLayout, regionCount, regions, filter);
  return 0;
}

int32_t noema_vkCmdClearColorImage(noema_vk_cache *cache, void *commandBuffer, uint64_t image, uint32_t layout, const void *color, uint32_t rangeCount, const void *ranges)
{
  void (*fn)(void *, uint64_t, uint32_t, const void *, uint32_t, const void *) = (void (*)(void *, uint64_t, uint32_t, const void *, uint32_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDCLEARCOLORIMAGE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, image, layout, color, rangeCount, ranges);
  return 0;
}

int32_t noema_vkCmdCopyBuffer(noema_vk_cache *cache, void *commandBuffer, uint64_t source, uint64_t destination, uint32_t regionCount, const void *regions)
{
  void (*fn)(void *, uint64_t, uint64_t, uint32_t, const void *) = (void (*)(void *, uint64_t, uint64_t, uint32_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDCOPYBUFFER);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, source, destination, regionCount, regions);
  return 0;
}

int32_t noema_vkCmdCopyBufferToImage(noema_vk_cache *cache, void *commandBuffer, uint64_t buffer, uint64_t image, uint32_t layout, uint32_t regionCount, const void *regions)
{
  void (*fn)(void *, uint64_t, uint64_t, uint32_t, uint32_t, const void *) = (void (*)(void *, uint64_t, uint64_t, uint32_t, uint32_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDCOPYBUFFERTOIMAGE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, buffer, image, layout, regionCount, regions);
  return 0;
}

int32_t noema_vkCmdCopyImageToBuffer(noema_vk_cache *cache, void *commandBuffer, uint64_t image, uint32_t layout, uint64_t buffer, uint32_t regionCount, const void *regions)
{
  void (*fn)(void *, uint64_t, uint32_t, uint64_t, uint32_t, const void *) = (void (*)(void *, uint64_t, uint32_t, uint64_t, uint32_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDCOPYIMAGETOBUFFER);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, image, layout, buffer, regionCount, regions);
  return 0;
}

int32_t noema_vkCmdDraw(noema_vk_cache *cache, void *commandBuffer, uint32_t vertexCount, uint32_t instanceCount, uint32_t firstVertex, uint32_t firstInstance)
{
  void (*fn)(void *, uint32_t, uint32_t, uint32_t, uint32_t) = (void (*)(void *, uint32_t, uint32_t, uint32_t, uint32_t))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDDRAW);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, vertexCount, instanceCount, firstVertex, firstInstance);
  return 0;
}

int32_t noema_vkCmdDrawIndexed(noema_vk_cache *cache, void *commandBuffer, uint32_t indexCount, uint32_t instanceCount, uint32_t firstIndex, int32_t vertexOffset, uint32_t firstInstance)
{
  void (*fn)(void *, uint32_t, uint32_t, uint32_t, int32_t, uint32_t) = (void (*)(void *, uint32_t, uint32_t, uint32_t, int32_t, uint32_t))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDDRAWINDEXED);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, indexCount, instanceCount, firstIndex, vertexOffset, firstInstance);
  return 0;
}

int32_t noema_vkCmdDrawIndexedIndirect(noema_vk_cache *cache, void *commandBuffer, uint64_t buffer, uint64_t offset, uint32_t drawCount, uint32_t stride)
{
  void (*fn)(void *, uint64_t, uint64_t, uint32_t, uint32_t) = (void (*)(void *, uint64_t, uint64_t, uint32_t, uint32_t))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDDRAWINDEXEDINDIRECT);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, buffer, offset, drawCount, stride);
  return 0;
}

int32_t noema_vkCmdEndQuery(noema_vk_cache *cache, void *commandBuffer, uint64_t pool, uint32_t query)
{
  void (*fn)(void *, uint64_t, uint32_t) = (void (*)(void *, uint64_t, uint32_t))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDENDQUERY);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, pool, query);
  return 0;
}

int32_t noema_vkCmdEndRendering(noema_vk_cache *cache, void *commandBuffer)
{
  void (*fn)(void *) = (void (*)(void *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDENDRENDERING);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer);
  return 0;
}

int32_t noema_vkCmdEndRenderingKHR(noema_vk_cache *cache, void *commandBuffer)
{
  void (*fn)(void *) = (void (*)(void *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDENDRENDERINGKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer);
  return 0;
}

int32_t noema_vkCmdPipelineBarrier(noema_vk_cache *cache, void *commandBuffer, uint32_t srcStage, uint32_t dstStage, uint32_t dependencyFlags, uint32_t memoryCount, const void *memory, uint32_t bufferCount, const void *buffer, uint32_t imageCount, const void *image)
{
  void (*fn)(void *, uint32_t, uint32_t, uint32_t, uint32_t, const void *, uint32_t, const void *, uint32_t, const void *) = (void (*)(void *, uint32_t, uint32_t, uint32_t, uint32_t, const void *, uint32_t, const void *, uint32_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDPIPELINEBARRIER);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, srcStage, dstStage, dependencyFlags, memoryCount, memory, bufferCount, buffer, imageCount, image);
  return 0;
}

int32_t noema_vkCmdResetQueryPool(noema_vk_cache *cache, void *commandBuffer, uint64_t pool, uint32_t first, uint32_t count)
{
  void (*fn)(void *, uint64_t, uint32_t, uint32_t) = (void (*)(void *, uint64_t, uint32_t, uint32_t))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDRESETQUERYPOOL);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, pool, first, count);
  return 0;
}

int32_t noema_vkCmdSetScissor(noema_vk_cache *cache, void *commandBuffer, uint32_t first, uint32_t count, const void *scissors)
{
  void (*fn)(void *, uint32_t, uint32_t, const void *) = (void (*)(void *, uint32_t, uint32_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDSETSCISSOR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, first, count, scissors);
  return 0;
}

int32_t noema_vkCmdSetViewport(noema_vk_cache *cache, void *commandBuffer, uint32_t first, uint32_t count, const void *viewports)
{
  void (*fn)(void *, uint32_t, uint32_t, const void *) = (void (*)(void *, uint32_t, uint32_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDSETVIEWPORT);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, first, count, viewports);
  return 0;
}

int32_t noema_vkCmdWriteTimestamp(noema_vk_cache *cache, void *commandBuffer, uint32_t stage, uint64_t pool, uint32_t query)
{
  void (*fn)(void *, uint32_t, uint64_t, uint32_t) = (void (*)(void *, uint32_t, uint64_t, uint32_t))noema_vk_proc(cache, NOEMA_VK_SLOT_CMDWRITETIMESTAMP);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(commandBuffer, stage, pool, query);
  return 0;
}

int32_t noema_vkCreateBuffer(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEBUFFER);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreateCommandPool(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATECOMMANDPOOL);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreateComputePipelines(noema_vk_cache *cache, void *device, uint64_t pipelineCache, uint32_t count, const void *createInfos, const void *allocator, uint64_t *pipelines)
{
  int32_t (*fn)(void *, uint64_t, uint32_t, const void *, const void *, uint64_t *) = (int32_t (*)(void *, uint64_t, uint32_t, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATECOMPUTEPIPELINES);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, pipelineCache, count, createInfos, allocator, pipelines);
}

int32_t noema_vkCreateDebugUtilsMessengerEXT(noema_vk_cache *cache, void *instance, const void *createInfo, const void *allocator, uint64_t *out)
{
  /* an instance extension command: the loader does not export it, `vkGetInstanceProcAddr` resolves it */
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_get_instance_proc(cache, instance, noema_vk_names[NOEMA_VK_SLOT_CREATEDEBUGUTILSMESSENGEREXT]);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(instance, createInfo, allocator, out);
}

int32_t noema_vkCreateDescriptorPool(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEDESCRIPTORPOOL);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreateDescriptorSetLayout(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEDESCRIPTORSETLAYOUT);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreateDevice(noema_vk_cache *cache, void *physicalDevice, const void *createInfo, const void *allocator, void **out)
{
  int32_t (*fn)(void *, const void *, const void *, void **) = (int32_t (*)(void *, const void *, const void *, void **))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEDEVICE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(physicalDevice, createInfo, allocator, out);
}

int32_t noema_vkCreateFence(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEFENCE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreateGraphicsPipelines(noema_vk_cache *cache, void *device, uint64_t pipelineCache, uint32_t count, const void *createInfos, const void *allocator, uint64_t *pipelines)
{
  int32_t (*fn)(void *, uint64_t, uint32_t, const void *, const void *, uint64_t *) = (int32_t (*)(void *, uint64_t, uint32_t, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEGRAPHICSPIPELINES);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, pipelineCache, count, createInfos, allocator, pipelines);
}

int32_t noema_vkCreateImage(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEIMAGE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreateImageView(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEIMAGEVIEW);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreateInstance(noema_vk_cache *cache, const void *createInfo, const void *allocator, void **out)
{
  int32_t (*fn)(const void *, const void *, void **) = (int32_t (*)(const void *, const void *, void **))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEINSTANCE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(createInfo, allocator, out);
}

int32_t noema_vkCreatePipelineCache(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEPIPELINECACHE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreatePipelineLayout(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEPIPELINELAYOUT);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreateQueryPool(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEQUERYPOOL);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreateSampler(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATESAMPLER);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreateShaderModule(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATESHADERMODULE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreateSwapchainKHR(noema_vk_cache *cache, void *device, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATESWAPCHAINKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, createInfo, allocator, out);
}

int32_t noema_vkCreateWin32SurfaceKHR(noema_vk_cache *cache, void *instance, const void *createInfo, const void *allocator, uint64_t *out)
{
  int32_t (*fn)(void *, const void *, const void *, uint64_t *) = (int32_t (*)(void *, const void *, const void *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_CREATEWIN32SURFACEKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(instance, createInfo, allocator, out);
}

int32_t noema_vkDestroyBuffer(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_DESTROYBUFFER);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkDestroyCommandPool(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_DESTROYCOMMANDPOOL);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkDestroyDebugUtilsMessengerEXT(noema_vk_cache *cache, void *instance, uint64_t messenger, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_get_instance_proc(cache, instance, noema_vk_names[NOEMA_VK_SLOT_DESTROYDEBUGUTILSMESSENGEREXT]);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(instance, messenger, allocator);
  return 0;
}

int32_t noema_vkDestroyDevice(noema_vk_cache *cache, void *device, const void *allocator)
{
  void (*fn)(void *, const void *) = (void (*)(void *, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_DESTROYDEVICE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, allocator);
  return 0;
}

int32_t noema_vkDestroyFence(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_DESTROYFENCE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkDestroyImage(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_DESTROYIMAGE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkDestroyInstance(noema_vk_cache *cache, void *instance, const void *allocator)
{
  void (*fn)(void *, const void *) = (void (*)(void *, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_DESTROYINSTANCE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(instance, allocator);
  return 0;
}

int32_t noema_vkDestroyPipeline(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_DESTROYPIPELINE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkDestroyPipelineLayout(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_DESTROYPIPELINELAYOUT);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkDestroyShaderModule(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_DESTROYSHADERMODULE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkDestroySurfaceKHR(noema_vk_cache *cache, void *instance, uint64_t surface, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_DESTROYSURFACEKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(instance, surface, allocator);
  return 0;
}

int32_t noema_vkDestroySwapchainKHR(noema_vk_cache *cache, void *device, uint64_t handle, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_DESTROYSWAPCHAINKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, handle, allocator);
  return 0;
}

int32_t noema_vkDeviceWaitIdle(noema_vk_cache *cache, void *device)
{
  int32_t (*fn)(void *) = (int32_t (*)(void *))noema_vk_proc(cache, NOEMA_VK_SLOT_DEVICEWAITIDLE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device);
}

int32_t noema_vkEndCommandBuffer(noema_vk_cache *cache, void *commandBuffer)
{
  int32_t (*fn)(void *) = (int32_t (*)(void *))noema_vk_proc(cache, NOEMA_VK_SLOT_ENDCOMMANDBUFFER);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(commandBuffer);
}

int32_t noema_vkEnumeratePhysicalDevices(noema_vk_cache *cache, void *instance, uint32_t *count, void **devices)
{
  int32_t (*fn)(void *, uint32_t *, void **) = (int32_t (*)(void *, uint32_t *, void **))noema_vk_proc(cache, NOEMA_VK_SLOT_ENUMERATEPHYSICALDEVICES);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(instance, count, devices);
}

int32_t noema_vkFlushMappedMemoryRanges(noema_vk_cache *cache, void *device, uint32_t count, const void *ranges)
{
  int32_t (*fn)(void *, uint32_t, const void *) = (int32_t (*)(void *, uint32_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_FLUSHMAPPEDMEMORYRANGES);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, count, ranges);
}

int32_t noema_vkFreeMemory(noema_vk_cache *cache, void *device, uint64_t memory, const void *allocator)
{
  void (*fn)(void *, uint64_t, const void *) = (void (*)(void *, uint64_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_FREEMEMORY);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, memory, allocator);
  return 0;
}

int32_t noema_vkGetBufferMemoryRequirements(noema_vk_cache *cache, void *device, uint64_t buffer, void *requirements)
{
  void (*fn)(void *, uint64_t, void *) = (void (*)(void *, uint64_t, void *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETBUFFERMEMORYREQUIREMENTS);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, buffer, requirements);
  return 0;
}

int32_t noema_vkGetDeviceQueue(noema_vk_cache *cache, void *device, uint32_t family, uint32_t index, void **out)
{
  void (*fn)(void *, uint32_t, uint32_t, void **) = (void (*)(void *, uint32_t, uint32_t, void **))noema_vk_proc(cache, NOEMA_VK_SLOT_GETDEVICEQUEUE);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, family, index, out);
  return 0;
}

int32_t noema_vkGetImageMemoryRequirements(noema_vk_cache *cache, void *device, uint64_t image, void *requirements)
{
  void (*fn)(void *, uint64_t, void *) = (void (*)(void *, uint64_t, void *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETIMAGEMEMORYREQUIREMENTS);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, image, requirements);
  return 0;
}

int32_t noema_vkGetPhysicalDeviceFeatures(noema_vk_cache *cache, void *physicalDevice, void *features)
{
  void (*fn)(void *, void *) = (void (*)(void *, void *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETPHYSICALDEVICEFEATURES);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(physicalDevice, features);
  return 0;
}

int32_t noema_vkGetPhysicalDeviceImageFormatProperties(noema_vk_cache *cache, void *physicalDevice, uint32_t format, uint32_t type, uint32_t tiling, uint32_t usage, uint32_t flags, void *properties)
{
  int32_t (*fn)(void *, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, void *) = (int32_t (*)(void *, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, void *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETPHYSICALDEVICEIMAGEFORMATPROPERTIES);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(physicalDevice, format, type, tiling, usage, flags, properties);
}

int32_t noema_vkGetPhysicalDeviceMemoryProperties(noema_vk_cache *cache, void *physicalDevice, void *properties)
{
  void (*fn)(void *, void *) = (void (*)(void *, void *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETPHYSICALDEVICEMEMORYPROPERTIES);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(physicalDevice, properties);
  return 0;
}

int32_t noema_vkGetPhysicalDeviceProperties(noema_vk_cache *cache, void *physicalDevice, void *properties)
{
  void (*fn)(void *, void *) = (void (*)(void *, void *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETPHYSICALDEVICEPROPERTIES);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(physicalDevice, properties);
  return 0;
}

int32_t noema_vkGetPhysicalDeviceQueueFamilyProperties(noema_vk_cache *cache, void *physicalDevice, uint32_t *count, void *properties)
{
  void (*fn)(void *, uint32_t *, void *) = (void (*)(void *, uint32_t *, void *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETPHYSICALDEVICEQUEUEFAMILYPROPERTIES);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(physicalDevice, count, properties);
  return 0;
}

int32_t noema_vkGetPhysicalDeviceSurfaceCapabilitiesKHR(noema_vk_cache *cache, void *physicalDevice, uint64_t surface, void *capabilities)
{
  int32_t (*fn)(void *, uint64_t, void *) = (int32_t (*)(void *, uint64_t, void *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETPHYSICALDEVICESURFACECAPABILITIESKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(physicalDevice, surface, capabilities);
}

int32_t noema_vkGetPhysicalDeviceSurfaceFormatsKHR(noema_vk_cache *cache, void *physicalDevice, uint64_t surface, uint32_t *count, void *formats)
{
  int32_t (*fn)(void *, uint64_t, uint32_t *, void *) = (int32_t (*)(void *, uint64_t, uint32_t *, void *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETPHYSICALDEVICESURFACEFORMATSKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(physicalDevice, surface, count, formats);
}

int32_t noema_vkGetPhysicalDeviceSurfacePresentModesKHR(noema_vk_cache *cache, void *physicalDevice, uint64_t surface, uint32_t *count, uint32_t *modes)
{
  int32_t (*fn)(void *, uint64_t, uint32_t *, uint32_t *) = (int32_t (*)(void *, uint64_t, uint32_t *, uint32_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETPHYSICALDEVICESURFACEPRESENTMODESKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(physicalDevice, surface, count, modes);
}

int32_t noema_vkGetPhysicalDeviceSurfaceSupportKHR(noema_vk_cache *cache, void *physicalDevice, uint32_t family, uint64_t surface, uint32_t *supported)
{
  int32_t (*fn)(void *, uint32_t, uint64_t, uint32_t *) = (int32_t (*)(void *, uint32_t, uint64_t, uint32_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETPHYSICALDEVICESURFACESUPPORTKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(physicalDevice, family, surface, supported);
}

int32_t noema_vkGetPipelineCacheData(noema_vk_cache *cache, void *device, uint64_t pipelineCache, uint64_t *size, void *data)
{
  int32_t (*fn)(void *, uint64_t, uint64_t *, void *) = (int32_t (*)(void *, uint64_t, uint64_t *, void *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETPIPELINECACHEDATA);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, pipelineCache, size, data);
}

int32_t noema_vkGetQueryPoolResults(noema_vk_cache *cache, void *device, uint64_t pool, uint32_t first, uint32_t count, uint64_t dataSize, void *data, uint64_t stride, uint32_t flags)
{
  int32_t (*fn)(void *, uint64_t, uint32_t, uint32_t, uint64_t, void *, uint64_t, uint32_t) = (int32_t (*)(void *, uint64_t, uint32_t, uint32_t, uint64_t, void *, uint64_t, uint32_t))noema_vk_proc(cache, NOEMA_VK_SLOT_GETQUERYPOOLRESULTS);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, pool, first, count, dataSize, data, stride, flags);
}

int32_t noema_vkGetSwapchainImagesKHR(noema_vk_cache *cache, void *device, uint64_t swapchain, uint32_t *count, uint64_t *images)
{
  int32_t (*fn)(void *, uint64_t, uint32_t *, uint64_t *) = (int32_t (*)(void *, uint64_t, uint32_t *, uint64_t *))noema_vk_proc(cache, NOEMA_VK_SLOT_GETSWAPCHAINIMAGESKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, swapchain, count, images);
}

int32_t noema_vkInvalidateMappedMemoryRanges(noema_vk_cache *cache, void *device, uint32_t count, const void *ranges)
{
  int32_t (*fn)(void *, uint32_t, const void *) = (int32_t (*)(void *, uint32_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_INVALIDATEMAPPEDMEMORYRANGES);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, count, ranges);
}

int32_t noema_vkMapMemory(noema_vk_cache *cache, void *device, uint64_t memory, uint64_t offset, uint64_t size, uint32_t flags, void **data)
{
  int32_t (*fn)(void *, uint64_t, uint64_t, uint64_t, uint32_t, void **) = (int32_t (*)(void *, uint64_t, uint64_t, uint64_t, uint32_t, void **))noema_vk_proc(cache, NOEMA_VK_SLOT_MAPMEMORY);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, memory, offset, size, flags, data);
}

int32_t noema_vkQueuePresentKHR(noema_vk_cache *cache, void *queue, const void *presentInfo)
{
  int32_t (*fn)(void *, const void *) = (int32_t (*)(void *, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_QUEUEPRESENTKHR);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(queue, presentInfo);
}

int32_t noema_vkQueueSubmit(noema_vk_cache *cache, void *queue, uint32_t submitCount, const void *submits, uint64_t fence)
{
  int32_t (*fn)(void *, uint32_t, const void *, uint64_t) = (int32_t (*)(void *, uint32_t, const void *, uint64_t))noema_vk_proc(cache, NOEMA_VK_SLOT_QUEUESUBMIT);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(queue, submitCount, submits, fence);
}

int32_t noema_vkUnmapMemory(noema_vk_cache *cache, void *device, uint64_t memory)
{
  void (*fn)(void *, uint64_t) = (void (*)(void *, uint64_t))noema_vk_proc(cache, NOEMA_VK_SLOT_UNMAPMEMORY);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, memory);
  return 0;
}

int32_t noema_vkUpdateDescriptorSets(noema_vk_cache *cache, void *device, uint32_t writeCount, const void *writes, uint32_t copyCount, const void *copies)
{
  void (*fn)(void *, uint32_t, const void *, uint32_t, const void *) = (void (*)(void *, uint32_t, const void *, uint32_t, const void *))noema_vk_proc(cache, NOEMA_VK_SLOT_UPDATEDESCRIPTORSETS);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(device, writeCount, writes, copyCount, copies);
  return 0;
}

int32_t noema_vkWaitForFences(noema_vk_cache *cache, void *device, uint32_t count, const uint64_t *fences, uint32_t waitAll, uint64_t timeout)
{
  int32_t (*fn)(void *, uint32_t, const uint64_t *, uint32_t, uint64_t) = (int32_t (*)(void *, uint32_t, const uint64_t *, uint32_t, uint64_t))noema_vk_proc(cache, NOEMA_VK_SLOT_WAITFORFENCES);

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  return fn(device, count, fences, waitAll, timeout);
}

/* A command outside the loader's table: `vkGetPhysicalDeviceFeatures2` is resolved through the instance. */
#define NOEMA_VK_SLOT_GETPHYSICALDEVICEFEATURES2 89

int32_t noema_vkGetPhysicalDeviceFeatures2(noema_vk_cache *cache, void *instance, void *physicalDevice, void *features)
{
  void (*fn)(void *, void *) = (void (*)(void *, void *))noema_vk_get_instance_proc(cache, instance, "vkGetPhysicalDeviceFeatures2");

  if (fn == NULL) {
    return NOEMA_VK_NOT_PRESENT;
  }
  fn(physicalDevice, features);
  return 0;
}
