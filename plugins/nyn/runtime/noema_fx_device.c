/*
 * noema_fx_device.c: the C machine of nyn's GPU device family (WG-6397). MECHANISM ONLY.
 *
 * It executes a plan, a flat word array `[sid, op, op, ...]` (an op is `[code, phase, index, n, a1 .. an]`),
 * op by op against Vulkan and owns the Vulkan objects of up to four sessions. It decides nothing about what
 * a command means: validation, the state machine of passes, the barriers between work and every refusal
 * that does not depend on the GPU are Noema definitions' business (`plugins/nyn/NynPlugin/FxDev*.lean`),
 * made before a plan is built. The op table, the plan encoding and the result are section 12 of
 * `docs/design/p8-runtime-port.md`; the interface is `noema_fx_device.h`.
 *
 * What the machine still refuses by itself is what would otherwise be undefined behaviour on its own
 * memory: a table index out of range (a bug of the caller) answers BAD_STATE, a host range that would be
 * read past its length answers RANGE_OUT_OF_BOUNDS, and an allocation that fails answers OUT_OF_MEMORY.
 *
 * The Vulkan-facing mechanics (create infos, memory type selection, sub-allocation, alignment, dedicated
 * staging, barrier masks, view caching by key, chunked staging copies, fence waits, error reasons and the
 * VkResult kept as `native`) are ported from `executors/effect/nyn_effect_device_{vk,load,make,define,run,
 * stream}.h`. Vulkan is reached only through `noema_vkXxx(cache, ...)` of `codegen/runtime/noema_fx_vk.c`;
 * this file is compiled after that file, in the same translation unit, with `-I plugins/nyn/runtime`.
 */
#include <stdio.h>
#include <signal.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>

#include "noema_fx_device.h"

/* ------------------------------------------------------------------------ */
/* Vulkan ABI: the slice of the registry the machine uses, restated by hand    */
/* ------------------------------------------------------------------------ */

typedef uint64_t noema_dv_h; /* a non-dispatchable handle */

#define NOEMA_DV_API_VERSION_1_3 ((1u << 22) | (3u << 12))

#define NOEMA_DV_ST_APPLICATION_INFO 0u
#define NOEMA_DV_ST_INSTANCE_CREATE_INFO 1u
#define NOEMA_DV_ST_DEVICE_QUEUE_CREATE_INFO 2u
#define NOEMA_DV_ST_DEVICE_CREATE_INFO 3u
#define NOEMA_DV_ST_SUBMIT_INFO 4u
#define NOEMA_DV_ST_MEMORY_ALLOCATE_INFO 5u
#define NOEMA_DV_ST_FENCE_CREATE_INFO 8u
#define NOEMA_DV_ST_QUERY_POOL_CREATE_INFO 11u
#define NOEMA_DV_ST_BUFFER_CREATE_INFO 12u
#define NOEMA_DV_ST_IMAGE_CREATE_INFO 14u
#define NOEMA_DV_ST_IMAGE_VIEW_CREATE_INFO 15u
#define NOEMA_DV_ST_SHADER_MODULE_CREATE_INFO 16u
#define NOEMA_DV_ST_PIPELINE_SHADER_STAGE 18u
#define NOEMA_DV_ST_PIPELINE_VERTEX_INPUT 19u
#define NOEMA_DV_ST_PIPELINE_INPUT_ASSEMBLY 20u
#define NOEMA_DV_ST_PIPELINE_VIEWPORT 22u
#define NOEMA_DV_ST_PIPELINE_RASTERIZATION 23u
#define NOEMA_DV_ST_PIPELINE_MULTISAMPLE 24u
#define NOEMA_DV_ST_PIPELINE_DEPTH_STENCIL 25u
#define NOEMA_DV_ST_PIPELINE_COLOR_BLEND 26u
#define NOEMA_DV_ST_PIPELINE_DYNAMIC_STATE 27u
#define NOEMA_DV_ST_GRAPHICS_PIPELINE_CREATE_INFO 28u
#define NOEMA_DV_ST_COMPUTE_PIPELINE_CREATE_INFO 29u
#define NOEMA_DV_ST_PIPELINE_LAYOUT_CREATE_INFO 30u
#define NOEMA_DV_ST_SAMPLER_CREATE_INFO 31u
#define NOEMA_DV_ST_DESCRIPTOR_SET_LAYOUT_CREATE_INFO 32u
#define NOEMA_DV_ST_DESCRIPTOR_POOL_CREATE_INFO 33u
#define NOEMA_DV_ST_DESCRIPTOR_SET_ALLOCATE_INFO 34u
#define NOEMA_DV_ST_WRITE_DESCRIPTOR_SET 35u
#define NOEMA_DV_ST_COMMAND_POOL_CREATE_INFO 39u
#define NOEMA_DV_ST_COMMAND_BUFFER_ALLOCATE_INFO 40u
#define NOEMA_DV_ST_COMMAND_BUFFER_BEGIN_INFO 42u
#define NOEMA_DV_ST_IMAGE_MEMORY_BARRIER 45u
#define NOEMA_DV_ST_MEMORY_BARRIER 46u
#define NOEMA_DV_ST_PHYSICAL_DEVICE_VULKAN_1_1_FEATURES 49u
#define NOEMA_DV_ST_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES 51u
#define NOEMA_DV_ST_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES 53u
#define NOEMA_DV_ST_PHYSICAL_DEVICE_FEATURES_2 1000059000u
#define NOEMA_DV_ST_ROBUSTNESS_2_FEATURES 1000286000u
#define NOEMA_DV_ST_IMAGE_FORMAT_LIST_CREATE_INFO 1000147000u
#define NOEMA_DV_ST_DESCRIPTOR_SET_LAYOUT_BINDING_FLAGS 1000161000u
#define NOEMA_DV_ST_PIPELINE_RENDERING_CREATE_INFO 1000044002u
#define NOEMA_DV_ST_RENDERING_INFO 1000044000u
#define NOEMA_DV_ST_RENDERING_ATTACHMENT_INFO 1000044001u

#define NOEMA_DV_SUCCESS 0
#define NOEMA_DV_INCOMPLETE 5
#define NOEMA_DV_ERROR_OUT_OF_HOST_MEMORY (-1)
#define NOEMA_DV_ERROR_OUT_OF_DEVICE_MEMORY (-2)
#define NOEMA_DV_ERROR_DEVICE_LOST (-4)
#define NOEMA_DV_TRUE 1u

#define NOEMA_DV_BUF_TRANSFER_SRC 0x1u
#define NOEMA_DV_BUF_TRANSFER_DST 0x2u
#define NOEMA_DV_BUF_UNIFORM 0x10u
#define NOEMA_DV_BUF_STORAGE 0x20u
#define NOEMA_DV_BUF_INDEX 0x40u
#define NOEMA_DV_BUF_VERTEX 0x80u
#define NOEMA_DV_BUF_INDIRECT 0x100u

#define NOEMA_DV_IMG_TRANSFER_SRC 0x1u
#define NOEMA_DV_IMG_TRANSFER_DST 0x2u
#define NOEMA_DV_IMG_SAMPLED 0x4u
#define NOEMA_DV_IMG_STORAGE 0x8u
#define NOEMA_DV_IMG_COLOR_ATTACHMENT 0x10u
#define NOEMA_DV_IMG_DEPTH_ATTACHMENT 0x20u
#define NOEMA_DV_IMG_CREATE_MUTABLE_FORMAT 0x8u
#define NOEMA_DV_IMG_CREATE_CUBE_COMPATIBLE 0x10u

#define NOEMA_DV_LAYOUT_UNDEFINED 0u
#define NOEMA_DV_LAYOUT_GENERAL 1u

#define NOEMA_DV_ASPECT_COLOR 0x1u
#define NOEMA_DV_ASPECT_DEPTH 0x2u

#define NOEMA_DV_MEM_DEVICE_LOCAL 0x1u
#define NOEMA_DV_MEM_HOST_VISIBLE 0x2u
#define NOEMA_DV_MEM_HOST_COHERENT 0x4u
#define NOEMA_DV_MEM_HOST_CACHED 0x8u

#define NOEMA_DV_STAGE_TOP_OF_PIPE 0x1u
#define NOEMA_DV_STAGE_BOTTOM_OF_PIPE 0x2000u
#define NOEMA_DV_STAGE_ALL_COMMANDS 0x10000u
#define NOEMA_DV_ACCESS_MEMORY_READ 0x8000u
#define NOEMA_DV_ACCESS_MEMORY_WRITE 0x10000u

#define NOEMA_DV_SHADER_VERTEX 0x1u
#define NOEMA_DV_SHADER_FRAGMENT 0x10u
#define NOEMA_DV_SHADER_COMPUTE 0x20u
#define NOEMA_DV_DESC_SAMPLER 0u
#define NOEMA_DV_DESC_SAMPLED_IMAGE 2u
#define NOEMA_DV_DESC_STORAGE_IMAGE 3u
#define NOEMA_DV_DESC_UNIFORM_BUFFER 6u
#define NOEMA_DV_DESC_STORAGE_BUFFER 7u
#define NOEMA_DV_DESC_UNIFORM_BUFFER_DYNAMIC 8u
#define NOEMA_DV_DESC_STORAGE_BUFFER_DYNAMIC 9u
#define NOEMA_DV_DESC_BINDING_PARTIALLY_BOUND 0x4u

#define NOEMA_DV_BIND_GRAPHICS 0u
#define NOEMA_DV_BIND_COMPUTE 1u

#define NOEMA_DV_DYN_VIEWPORT 0u
#define NOEMA_DV_DYN_SCISSOR 1u
#define NOEMA_DV_DYN_BLEND_CONSTANTS 4u
#define NOEMA_DV_DYN_STENCIL_REFERENCE 8u

#define NOEMA_DV_QUEUE_GRAPHICS 0x1u
#define NOEMA_DV_QUEUE_COMPUTE 0x2u
#define NOEMA_DV_QUERY_TYPE_TIMESTAMP 2u
#define NOEMA_DV_QUERY_RESULT_64 0x1u
#define NOEMA_DV_QUERY_RESULT_WAIT 0x2u
#define NOEMA_DV_COMMAND_POOL_RESET 0x2u
#define NOEMA_DV_CMD_ONE_TIME_SUBMIT 0x1u
#define NOEMA_DV_FENCE_WAIT_FOREVER 0xFFFFFFFFFFFFFFFFull

#define NOEMA_DV_CORE_FEATURES 55u

typedef struct {
  uint32_t sType; const void *pNext; const char *pApplicationName; uint32_t applicationVersion;
  const char *pEngineName; uint32_t engineVersion; uint32_t apiVersion;
} noema_dv_application_info;

typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; const noema_dv_application_info *pApplicationInfo;
  uint32_t enabledLayerCount; const char *const *ppEnabledLayerNames;
  uint32_t enabledExtensionCount; const char *const *ppEnabledExtensionNames;
} noema_dv_instance_create_info;

typedef struct { uint32_t sType; void *pNext; uint32_t features[NOEMA_DV_CORE_FEATURES]; } noema_dv_features2;
typedef struct { uint32_t sType; void *pNext; uint32_t b[12]; } noema_dv_features11;
typedef struct { uint32_t sType; void *pNext; uint32_t b[48]; } noema_dv_features12;
typedef struct { uint32_t sType; void *pNext; uint32_t b[16]; } noema_dv_features13;
typedef struct { uint32_t sType; void *pNext; uint32_t robustBufferAccess2; uint32_t robustImageAccess2;
                 uint32_t nullDescriptor; } noema_dv_robustness2;

/* VkPhysicalDeviceProperties as bytes: apiVersion 0, driverVersion 4, vendorID 8, deviceID 12, deviceType 16,
 * limits 296. */
typedef struct { _Alignas(8) uint8_t raw[824]; } noema_dv_properties;
#define NOEMA_DV_PROP_API_VERSION 0u
#define NOEMA_DV_PROP_VENDOR_ID 8u
#define NOEMA_DV_PROP_DEVICE_ID 12u
#define NOEMA_DV_PROP_DEVICE_TYPE 16u
#define NOEMA_DV_PROP_LIMITS 296u
#define NOEMA_DV_LIMIT_MAX_PUSH_CONSTANTS 32u
#define NOEMA_DV_LIMIT_BUFFER_IMAGE_GRANULARITY 48u
#define NOEMA_DV_LIMIT_TIMESTAMP_PERIOD 424u

typedef struct { uint32_t queueFlags; uint32_t queueCount; uint32_t timestampValidBits; uint32_t granularity[3]; } noema_dv_queue_family;
typedef struct { uint32_t propertyFlags; uint32_t heapIndex; } noema_dv_memory_type;
typedef struct { uint64_t size; uint32_t flags; uint32_t pad; } noema_dv_memory_heap;
typedef struct {
  uint32_t memoryTypeCount; noema_dv_memory_type memoryTypes[32];
  uint32_t memoryHeapCount; noema_dv_memory_heap memoryHeaps[16];
} noema_dv_memory_properties;
typedef struct { char extensionName[256]; uint32_t specVersion; } noema_dv_extension_properties;

typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t queueFamilyIndex; uint32_t queueCount;
  const float *pQueuePriorities;
} noema_dv_device_queue_create_info;

typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t queueCreateInfoCount;
  const noema_dv_device_queue_create_info *pQueueCreateInfos; uint32_t enabledLayerCount;
  const char *const *ppEnabledLayerNames; uint32_t enabledExtensionCount;
  const char *const *ppEnabledExtensionNames; const void *pEnabledFeatures;
} noema_dv_device_create_info;

typedef struct { uint32_t sType; const void *pNext; uint64_t allocationSize; uint32_t memoryTypeIndex; } noema_dv_memory_allocate_info;
typedef struct { uint64_t size; uint64_t alignment; uint32_t memoryTypeBits; } noema_dv_memory_requirements;

typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint64_t size; uint32_t usage; uint32_t sharingMode;
  uint32_t queueFamilyIndexCount; const uint32_t *pQueueFamilyIndices;
} noema_dv_buffer_create_info;

typedef struct { uint32_t width, height, depth; } noema_dv_extent3;
typedef struct { int32_t x, y, z; } noema_dv_offset3;

typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t imageType; uint32_t format;
  noema_dv_extent3 extent; uint32_t mipLevels; uint32_t arrayLayers; uint32_t samples; uint32_t tiling;
  uint32_t usage; uint32_t sharingMode; uint32_t queueFamilyIndexCount; const uint32_t *pQueueFamilyIndices;
  uint32_t initialLayout;
} noema_dv_image_create_info;

typedef struct { uint32_t sType; const void *pNext; uint32_t viewFormatCount; const uint32_t *pViewFormats; } noema_dv_image_format_list;

typedef struct { uint32_t aspectMask, baseMipLevel, levelCount, baseArrayLayer, layerCount; } noema_dv_subresource_range;
typedef struct { uint32_t aspectMask, mipLevel, baseArrayLayer, layerCount; } noema_dv_subresource_layers;

typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; noema_dv_h image; uint32_t viewType; uint32_t format;
  uint32_t components[4]; noema_dv_subresource_range subresourceRange;
} noema_dv_image_view_create_info;

typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t magFilter; uint32_t minFilter; uint32_t mipmapMode;
  uint32_t addressModeU; uint32_t addressModeV; uint32_t addressModeW; float mipLodBias;
  uint32_t anisotropyEnable; float maxAnisotropy; uint32_t compareEnable; uint32_t compareOp; float minLod;
  float maxLod; uint32_t borderColor; uint32_t unnormalizedCoordinates;
} noema_dv_sampler_create_info;

typedef struct { uint32_t sType; const void *pNext; uint32_t flags; size_t codeSize; const uint32_t *pCode; } noema_dv_shader_module_create_info;

typedef struct { uint32_t binding; uint32_t descriptorType; uint32_t descriptorCount; uint32_t stageFlags; const noema_dv_h *pImmutableSamplers; } noema_dv_dsl_binding;
typedef struct { uint32_t sType; const void *pNext; uint32_t flags; uint32_t bindingCount; const noema_dv_dsl_binding *pBindings; } noema_dv_dsl_create_info;
typedef struct { uint32_t sType; const void *pNext; uint32_t bindingCount; const uint32_t *pBindingFlags; } noema_dv_dsl_binding_flags;
typedef struct { uint32_t stageFlags, offset, size; } noema_dv_push_range;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t setLayoutCount; const noema_dv_h *pSetLayouts;
  uint32_t pushConstantRangeCount; const noema_dv_push_range *pPushConstantRanges;
} noema_dv_pipeline_layout_create_info;

typedef struct { uint32_t type; uint32_t descriptorCount; } noema_dv_pool_size;
typedef struct { uint32_t sType; const void *pNext; uint32_t flags; uint32_t maxSets; uint32_t poolSizeCount; const noema_dv_pool_size *pPoolSizes; } noema_dv_descriptor_pool_create_info;
typedef struct { uint32_t sType; const void *pNext; noema_dv_h descriptorPool; uint32_t descriptorSetCount; const noema_dv_h *pSetLayouts; } noema_dv_descriptor_set_allocate_info;
typedef struct { noema_dv_h sampler; noema_dv_h imageView; uint32_t imageLayout; } noema_dv_descriptor_image_info;
typedef struct { noema_dv_h buffer; uint64_t offset; uint64_t range; } noema_dv_descriptor_buffer_info;
typedef struct {
  uint32_t sType; const void *pNext; noema_dv_h dstSet; uint32_t dstBinding; uint32_t dstArrayElement;
  uint32_t descriptorCount; uint32_t descriptorType; const noema_dv_descriptor_image_info *pImageInfo;
  const noema_dv_descriptor_buffer_info *pBufferInfo; const noema_dv_h *pTexelBufferView;
} noema_dv_write_descriptor_set;

typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t stage; noema_dv_h module; const char *pName;
  const void *pSpecializationInfo;
} noema_dv_shader_stage;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; noema_dv_shader_stage stage; noema_dv_h layout;
  noema_dv_h basePipelineHandle; int32_t basePipelineIndex;
} noema_dv_compute_pipeline_create_info;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t vertexBindingDescriptionCount;
  const void *pVertexBindingDescriptions; uint32_t vertexAttributeDescriptionCount;
  const void *pVertexAttributeDescriptions;
} noema_dv_vertex_input_state;
typedef struct { uint32_t sType; const void *pNext; uint32_t flags; uint32_t topology; uint32_t primitiveRestartEnable; } noema_dv_input_assembly_state;
typedef struct { float x, y, width, height, minDepth, maxDepth; } noema_dv_viewport;
typedef struct { int32_t x, y; uint32_t width, height; } noema_dv_rect2d;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t viewportCount; const noema_dv_viewport *pViewports;
  uint32_t scissorCount; const noema_dv_rect2d *pScissors;
} noema_dv_viewport_state;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t depthClampEnable; uint32_t rasterizerDiscardEnable;
  uint32_t polygonMode; uint32_t cullMode; uint32_t frontFace; uint32_t depthBiasEnable;
  float depthBiasConstantFactor; float depthBiasClamp; float depthBiasSlopeFactor; float lineWidth;
} noema_dv_rasterization_state;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t rasterizationSamples; uint32_t sampleShadingEnable;
  float minSampleShading; const uint32_t *pSampleMask; uint32_t alphaToCoverageEnable; uint32_t alphaToOneEnable;
} noema_dv_multisample_state;
typedef struct { uint32_t failOp, passOp, depthFailOp, compareOp, compareMask, writeMask, reference; } noema_dv_stencil_state;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t depthTestEnable; uint32_t depthWriteEnable;
  uint32_t depthCompareOp; uint32_t depthBoundsTestEnable; uint32_t stencilTestEnable; noema_dv_stencil_state front;
  noema_dv_stencil_state back; float minDepthBounds; float maxDepthBounds;
} noema_dv_depth_stencil_state;
typedef struct {
  uint32_t blendEnable, srcColorBlendFactor, dstColorBlendFactor, colorBlendOp, srcAlphaBlendFactor,
      dstAlphaBlendFactor, alphaBlendOp, colorWriteMask;
} noema_dv_blend_attachment;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t logicOpEnable; uint32_t logicOp;
  uint32_t attachmentCount; const noema_dv_blend_attachment *pAttachments; float blendConstants[4];
} noema_dv_color_blend_state;
typedef struct { uint32_t sType; const void *pNext; uint32_t flags; uint32_t dynamicStateCount; const uint32_t *pDynamicStates; } noema_dv_dynamic_state;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t viewMask; uint32_t colorAttachmentCount;
  const uint32_t *pColorAttachmentFormats; uint32_t depthAttachmentFormat; uint32_t stencilAttachmentFormat;
} noema_dv_pipeline_rendering_info;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t stageCount; const noema_dv_shader_stage *pStages;
  const noema_dv_vertex_input_state *pVertexInputState; const noema_dv_input_assembly_state *pInputAssemblyState;
  const void *pTessellationState; const noema_dv_viewport_state *pViewportState;
  const noema_dv_rasterization_state *pRasterizationState; const noema_dv_multisample_state *pMultisampleState;
  const noema_dv_depth_stencil_state *pDepthStencilState; const noema_dv_color_blend_state *pColorBlendState;
  const noema_dv_dynamic_state *pDynamicState; noema_dv_h layout; noema_dv_h renderPass; uint32_t subpass;
  noema_dv_h basePipelineHandle; int32_t basePipelineIndex;
} noema_dv_graphics_pipeline_create_info;

typedef struct { uint32_t sType; const void *pNext; uint32_t flags; uint32_t queueFamilyIndex; } noema_dv_command_pool_create_info;
typedef struct { uint32_t sType; const void *pNext; noema_dv_h commandPool; uint32_t level; uint32_t commandBufferCount; } noema_dv_command_buffer_allocate_info;
typedef struct { uint32_t sType; const void *pNext; uint32_t flags; const void *pInheritanceInfo; } noema_dv_command_buffer_begin_info;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t waitSemaphoreCount; const noema_dv_h *pWaitSemaphores;
  const uint32_t *pWaitDstStageMask; uint32_t commandBufferCount; void *const *pCommandBuffers;
  uint32_t signalSemaphoreCount; const noema_dv_h *pSignalSemaphores;
} noema_dv_submit_info;
typedef struct { uint32_t sType; const void *pNext; uint32_t flags; } noema_dv_fence_create_info;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; uint32_t queryType; uint32_t queryCount;
  uint32_t pipelineStatistics;
} noema_dv_query_pool_create_info;

typedef struct { uint32_t sType; const void *pNext; uint32_t srcAccessMask; uint32_t dstAccessMask; } noema_dv_memory_barrier;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t srcAccessMask; uint32_t dstAccessMask; uint32_t oldLayout;
  uint32_t newLayout; uint32_t srcQueueFamilyIndex; uint32_t dstQueueFamilyIndex; noema_dv_h image;
  noema_dv_subresource_range subresourceRange;
} noema_dv_image_barrier;

typedef struct { uint64_t srcOffset, dstOffset, size; } noema_dv_buffer_copy;
typedef struct {
  uint64_t bufferOffset; uint32_t bufferRowLength; uint32_t bufferImageHeight;
  noema_dv_subresource_layers imageSubresource; noema_dv_offset3 imageOffset; noema_dv_extent3 imageExtent;
} noema_dv_buffer_image_copy;
typedef struct {
  noema_dv_subresource_layers srcSubresource; noema_dv_offset3 srcOffset; noema_dv_subresource_layers dstSubresource;
  noema_dv_offset3 dstOffset; noema_dv_extent3 extent;
} noema_dv_image_copy;
typedef struct { float depth; uint32_t stencil; } noema_dv_clear_depth_stencil;
typedef union { float f32[4]; uint32_t u32[4]; } noema_dv_clear_color;
typedef union { noema_dv_clear_color color; noema_dv_clear_depth_stencil depthStencil; } noema_dv_clear_value;

typedef struct {
  uint32_t sType; const void *pNext; noema_dv_h imageView; uint32_t imageLayout; uint32_t resolveMode;
  noema_dv_h resolveImageView; uint32_t resolveImageLayout; uint32_t loadOp; uint32_t storeOp;
  noema_dv_clear_value clearValue;
} noema_dv_rendering_attachment;
typedef struct {
  uint32_t sType; const void *pNext; uint32_t flags; noema_dv_rect2d renderArea; uint32_t layerCount;
  uint32_t viewMask; uint32_t colorAttachmentCount; const noema_dv_rendering_attachment *pColorAttachments;
  const noema_dv_rendering_attachment *pDepthAttachment; const noema_dv_rendering_attachment *pStencilAttachment;
} noema_dv_rendering_info;

/* ------------------------------------------------------------------------ */
/* Reasons (nyn's NYN_DV_R_*, `NynPlugin.FxDev.r*`), formats, features         */
/* ------------------------------------------------------------------------ */

#define NOEMA_DV_R_BAD_PATH 1u
#define NOEMA_DV_R_BAD_MAGIC 2u
#define NOEMA_DV_R_BAD_VERSION 3u
#define NOEMA_DV_R_TRUNCATED_FILE 4u
#define NOEMA_DV_R_SPV_MISSING 5u
#define NOEMA_DV_R_UNSUPPORTED_FORMAT 7u
#define NOEMA_DV_R_UNSUPPORTED_FEATURE 8u
#define NOEMA_DV_R_UNKNOWN_RESOURCE 9u
#define NOEMA_DV_R_BAD_STATE 13u
#define NOEMA_DV_R_RANGE_OUT_OF_BOUNDS 14u
#define NOEMA_DV_R_LAYOUT_MISMATCH 15u
#define NOEMA_DV_R_TOO_LARGE 16u
#define NOEMA_DV_R_UNKNOWN_SESSION 17u
#define NOEMA_DV_R_DEVICE_LOST 18u
#define NOEMA_DV_R_VULKAN_FAILED 19u
#define NOEMA_DV_R_OUT_OF_MEMORY 22u

typedef struct {
  uint8_t bytes; /* bytes per texel */
  uint8_t depth; /* 1 for a depth format */
  uint32_t vk;   /* the VkFormat */
} noema_dv_format;

#define NOEMA_DV_FORMAT_CODES 13u
static const noema_dv_format noema_dv_formats[NOEMA_DV_FORMAT_CODES] = {
  { 0, 0, 0 },
  { 1, 0, 9 },    /*  1 R8Unorm */
  { 2, 0, 16 },   /*  2 Rg8Unorm */
  { 4, 0, 37 },   /*  3 Rgba8Unorm */
  { 4, 0, 43 },   /*  4 Rgba8UnormSrgb */
  { 4, 0, 44 },   /*  5 Bgra8Unorm */
  { 4, 0, 50 },   /*  6 Bgra8UnormSrgb */
  { 2, 0, 70 },   /*  7 R16Unorm */
  { 4, 0, 77 },   /*  8 Rg16Unorm */
  { 4, 0, 100 },  /*  9 R32Float */
  { 4, 0, 98 },   /* 10 R32Uint */
  { 8, 0, 97 },   /* 11 Rgba16Float */
  { 4, 1, 126 },  /* 12 Depth32Float */
};

static const noema_dv_format *noema_dv_format_of(uint64_t code)
{
  return (code >= 1u && code < NOEMA_DV_FORMAT_CODES) ? &noema_dv_formats[code] : NULL;
}

/* Every feature the machine can enable: the structure it lives in (0 VkPhysicalDeviceFeatures, 1 Vulkan 1.1,
 * 2 Vulkan 1.2, 3 Vulkan 1.3, 4 robustness2) and the index of its VkBool32 there. The order is the feature id
 * (the bit of a `needed` mask) and is nyn's `NYN_DV_FEATURES`. */
typedef enum {
  NOEMA_DV_FID_ROBUST_BUFFER,
  NOEMA_DV_FID_IMAGE_CUBE_ARRAY,
  NOEMA_DV_FID_INDEPENDENT_BLEND,
  NOEMA_DV_FID_SAMPLE_RATE_SHADING,
  NOEMA_DV_FID_MULTI_DRAW_INDIRECT,
  NOEMA_DV_FID_DRAW_INDIRECT_FIRST_INSTANCE,
  NOEMA_DV_FID_DEPTH_CLAMP,
  NOEMA_DV_FID_DEPTH_BIAS_CLAMP,
  NOEMA_DV_FID_SAMPLER_ANISOTROPY,
  NOEMA_DV_FID_VERTEX_STORES_ATOMICS,
  NOEMA_DV_FID_FRAGMENT_STORES_ATOMICS,
  NOEMA_DV_FID_IMAGE_GATHER_EXTENDED,
  NOEMA_DV_FID_STORAGE_IMAGE_EXTENDED_FORMATS,
  NOEMA_DV_FID_STORAGE_IMAGE_READ_WITHOUT_FORMAT,
  NOEMA_DV_FID_STORAGE_IMAGE_WRITE_WITHOUT_FORMAT,
  NOEMA_DV_FID_UNIFORM_BUFFER_ARRAY_DYNAMIC,
  NOEMA_DV_FID_SAMPLED_IMAGE_ARRAY_DYNAMIC,
  NOEMA_DV_FID_STORAGE_BUFFER_ARRAY_DYNAMIC,
  NOEMA_DV_FID_STORAGE_IMAGE_ARRAY_DYNAMIC,
  NOEMA_DV_FID_CLIP_DISTANCE,
  NOEMA_DV_FID_CULL_DISTANCE,
  NOEMA_DV_FID_SHADER_FLOAT64,
  NOEMA_DV_FID_SHADER_INT64,
  NOEMA_DV_FID_SHADER_INT16,
  NOEMA_DV_FID_STORAGE_BUFFER_16BIT,
  NOEMA_DV_FID_UNIFORM_STORAGE_BUFFER_16BIT,
  NOEMA_DV_FID_STORAGE_PUSH_CONSTANT_16BIT,
  NOEMA_DV_FID_STORAGE_INPUT_OUTPUT_16BIT,
  NOEMA_DV_FID_VARIABLE_POINTERS_STORAGE_BUFFER,
  NOEMA_DV_FID_VARIABLE_POINTERS,
  NOEMA_DV_FID_SHADER_DRAW_PARAMETERS,
  NOEMA_DV_FID_STORAGE_BUFFER_8BIT,
  NOEMA_DV_FID_UNIFORM_STORAGE_BUFFER_8BIT,
  NOEMA_DV_FID_STORAGE_PUSH_CONSTANT_8BIT,
  NOEMA_DV_FID_SHADER_BUFFER_INT64_ATOMICS,
  NOEMA_DV_FID_SHADER_FLOAT16,
  NOEMA_DV_FID_SHADER_INT8,
  NOEMA_DV_FID_UNIFORM_BUFFER_ARRAY_NON_UNIFORM,
  NOEMA_DV_FID_SAMPLED_IMAGE_ARRAY_NON_UNIFORM,
  NOEMA_DV_FID_STORAGE_BUFFER_ARRAY_NON_UNIFORM,
  NOEMA_DV_FID_STORAGE_IMAGE_ARRAY_NON_UNIFORM,
  NOEMA_DV_FID_DESCRIPTOR_BINDING_PARTIALLY_BOUND,
  NOEMA_DV_FID_RUNTIME_DESCRIPTOR_ARRAY,
  NOEMA_DV_FID_SEPARATE_DEPTH_STENCIL_LAYOUTS,
  NOEMA_DV_FID_VULKAN_MEMORY_MODEL,
  NOEMA_DV_FID_DEMOTE_TO_HELPER_INVOCATION,
  NOEMA_DV_FID_DYNAMIC_RENDERING,
  NOEMA_DV_FID_ROBUST_BUFFER_ACCESS_2,
  NOEMA_DV_FID_ROBUST_IMAGE_ACCESS_2,
  NOEMA_DV_FEATURE_COUNT
} noema_dv_feature_id;

_Static_assert(NOEMA_DV_FEATURE_COUNT <= 63, "the feature mask is one 64-bit word");

#define NOEMA_DV_F(name) (1ull << NOEMA_DV_FID_##name)

typedef struct { uint8_t group; uint8_t index; } noema_dv_feature_row;
static const noema_dv_feature_row noema_dv_feature_rows[NOEMA_DV_FEATURE_COUNT] = {
  { 0, 0 }, /* ROBUST_BUFFER */
  { 0, 2 }, /* IMAGE_CUBE_ARRAY */
  { 0, 3 }, /* INDEPENDENT_BLEND */
  { 0, 6 }, /* SAMPLE_RATE_SHADING */
  { 0, 9 }, /* MULTI_DRAW_INDIRECT */
  { 0, 10 }, /* DRAW_INDIRECT_FIRST_INSTANCE */
  { 0, 11 }, /* DEPTH_CLAMP */
  { 0, 12 }, /* DEPTH_BIAS_CLAMP */
  { 0, 19 }, /* SAMPLER_ANISOTROPY */
  { 0, 25 }, /* VERTEX_STORES_ATOMICS */
  { 0, 26 }, /* FRAGMENT_STORES_ATOMICS */
  { 0, 28 }, /* IMAGE_GATHER_EXTENDED */
  { 0, 29 }, /* STORAGE_IMAGE_EXTENDED_FORMATS */
  { 0, 31 }, /* STORAGE_IMAGE_READ_WITHOUT_FORMAT */
  { 0, 32 }, /* STORAGE_IMAGE_WRITE_WITHOUT_FORMAT */
  { 0, 33 }, /* UNIFORM_BUFFER_ARRAY_DYNAMIC */
  { 0, 34 }, /* SAMPLED_IMAGE_ARRAY_DYNAMIC */
  { 0, 35 }, /* STORAGE_BUFFER_ARRAY_DYNAMIC */
  { 0, 36 }, /* STORAGE_IMAGE_ARRAY_DYNAMIC */
  { 0, 37 }, /* CLIP_DISTANCE */
  { 0, 38 }, /* CULL_DISTANCE */
  { 0, 39 }, /* SHADER_FLOAT64 */
  { 0, 40 }, /* SHADER_INT64 */
  { 0, 41 }, /* SHADER_INT16 */
  { 1, 0 }, /* STORAGE_BUFFER_16BIT */
  { 1, 1 }, /* UNIFORM_STORAGE_BUFFER_16BIT */
  { 1, 2 }, /* STORAGE_PUSH_CONSTANT_16BIT */
  { 1, 3 }, /* STORAGE_INPUT_OUTPUT_16BIT */
  { 1, 7 }, /* VARIABLE_POINTERS_STORAGE_BUFFER */
  { 1, 8 }, /* VARIABLE_POINTERS */
  { 1, 11 }, /* SHADER_DRAW_PARAMETERS */
  { 2, 2 }, /* STORAGE_BUFFER_8BIT */
  { 2, 3 }, /* UNIFORM_STORAGE_BUFFER_8BIT */
  { 2, 4 }, /* STORAGE_PUSH_CONSTANT_8BIT */
  { 2, 5 }, /* SHADER_BUFFER_INT64_ATOMICS */
  { 2, 7 }, /* SHADER_FLOAT16 */
  { 2, 8 }, /* SHADER_INT8 */
  { 2, 13 }, /* UNIFORM_BUFFER_ARRAY_NON_UNIFORM */
  { 2, 14 }, /* SAMPLED_IMAGE_ARRAY_NON_UNIFORM */
  { 2, 15 }, /* STORAGE_BUFFER_ARRAY_NON_UNIFORM */
  { 2, 16 }, /* STORAGE_IMAGE_ARRAY_NON_UNIFORM */
  { 2, 27 }, /* DESCRIPTOR_BINDING_PARTIALLY_BOUND */
  { 2, 29 }, /* RUNTIME_DESCRIPTOR_ARRAY */
  { 2, 35 }, /* SEPARATE_DEPTH_STENCIL_LAYOUTS */
  { 2, 41 }, /* VULKAN_MEMORY_MODEL */
  { 3, 5 }, /* DEMOTE_TO_HELPER_INVOCATION */
  { 3, 12 }, /* DYNAMIC_RENDERING */
  { 4, 0 }, /* ROBUST_BUFFER_ACCESS_2 */
  { 4, 1 }, /* ROBUST_IMAGE_ACCESS_2 */
};

/* ------------------------------------------------------------------------ */
/* Op codes, limits, session                                                  */
/* ------------------------------------------------------------------------ */

enum {
  NOEMA_DV_OP_MAKE_DEVICE = 1, NOEMA_DV_OP_CHECK_FEATURES = 2, NOEMA_DV_OP_CHECK_PUSH = 3,
  NOEMA_DV_OP_CLOSE_SESSION = 4, NOEMA_DV_OP_FLUSH_WRITES = 5,
  NOEMA_DV_OP_CREATE_RESOURCES = 10, NOEMA_DV_OP_CREATE_LAYOUTS = 11, NOEMA_DV_OP_CREATE_PIPELINES = 12,
  NOEMA_DV_OP_CREATE_GROUPS = 13,
  NOEMA_DV_OP_WRITE_HOST = 20, NOEMA_DV_OP_WRITE_TEXTURE_HOST = 21,
  NOEMA_DV_OP_WINDOW_BEGIN = 30, NOEMA_DV_OP_WINDOW_END = 31, NOEMA_DV_OP_WINDOW_ABORT = 32,
  NOEMA_DV_OP_R_WRITE_BLOB = 40, NOEMA_DV_OP_R_WRITE_TEXTURE = 41, NOEMA_DV_OP_R_COPY_B2B = 42,
  NOEMA_DV_OP_R_COPY_BT = 43, NOEMA_DV_OP_R_COPY_T2T = 44, NOEMA_DV_OP_R_CLEAR_BUFFER = 45,
  NOEMA_DV_OP_R_CLEAR_TEXTURE = 46, NOEMA_DV_OP_R_BARRIER = 47, NOEMA_DV_OP_R_BEGIN_RENDERING = 48,
  NOEMA_DV_OP_R_END_RENDERING = 49, NOEMA_DV_OP_R_BIND_PIPELINE = 50, NOEMA_DV_OP_R_BIND_SET = 51,
  NOEMA_DV_OP_R_PUSH = 52, NOEMA_DV_OP_R_BIND_INDEX = 53, NOEMA_DV_OP_R_DISPATCH = 54,
  NOEMA_DV_OP_R_DISPATCH_INDIRECT = 55, NOEMA_DV_OP_R_DRAW = 56, NOEMA_DV_OP_R_DRAW_INDIRECT = 57,
  NOEMA_DV_OP_READ_BACK = 60, NOEMA_DV_OP_READ_BACK_FILE = 61
};

#define NOEMA_DV_MAX_SESSIONS 4u
#define NOEMA_DV_MAX_SETS 4u
#define NOEMA_DV_MAX_TARGETS 8u
#define NOEMA_DV_MAX_DYNAMIC 16u
#define NOEMA_DV_IMMEDIATE_BYTES 128u
#define NOEMA_DV_STAGING_BYTES (32ull * 1024ull * 1024ull)
#define NOEMA_DV_BLOCK_BYTES (128ull * 1024ull * 1024ull)
#define NOEMA_DV_MEMORY_TYPES 32u
#define NOEMA_DV_ALIGN_UP(value, alignment) ((((value) + (alignment) - 1u) / (alignment)) * (alignment))

typedef struct { uint32_t phase, reason, index; int32_t native; } noema_dv_error;

typedef struct {
  uint32_t id, usage; uint64_t size; uint32_t flags; noema_dv_h vk;
} noema_dv_buffer;

typedef struct {
  uint32_t id, usage, width, height, depth_or_layers, mips, format, dimension, kind, view_format, flags;
  uint32_t bytes, vk_format, aspect; noema_dv_h vk;
} noema_dv_texture;

typedef struct { uint8_t kind; uint32_t index; } noema_dv_res; /* 0 none, 1 buffer, 2 texture */

typedef struct {
  uint32_t id, address[3], mag, min, mip, compare, aniso, border; float lod_min, lod_max; noema_dv_h vk;
} noema_dv_sampler;

typedef struct {
  uint32_t binding, visibility, kind, dynamic_offset, view_dimension, sample_type, sampler_type, storage_access;
  uint32_t storage_format, array_count, min_binding_size, rank;
} noema_dv_bgl_entry;

typedef struct { uint32_t id, entry_count, dynamic_count; noema_dv_bgl_entry *entries; noema_dv_h vk; } noema_dv_bgl;

typedef struct {
  uint32_t id, set_count, immediate_size, stages; uint32_t bgl[NOEMA_DV_MAX_SETS]; noema_dv_h vk;
} noema_dv_playout;

typedef struct {
  uint32_t format, write_mask, blend_enable, color_src, color_dst, color_op, alpha_src, alpha_dst, alpha_op;
} noema_dv_target;

typedef struct {
  uint32_t id, kind, layout; char *spv[2]; char *entry[2];
  uint32_t topology, strip_index_format, front_face, cull_mode, unclipped_depth, conservative;
  uint32_t ds_present, depth_write, depth_compare, ds_format;
  int32_t bias_constant; float bias_slope, bias_clamp;
  uint32_t sample_count; uint64_t sample_mask; uint32_t alpha_to_coverage, vertex_buffer_count, target_count;
  noema_dv_target targets[NOEMA_DV_MAX_TARGETS];
  noema_dv_h vk;
} noema_dv_pipeline;

typedef struct { uint32_t id, bgl; noema_dv_h vk; } noema_dv_group; /* bgl: index into the bgl table */

typedef struct {
  uint32_t texture, format, dimension, aspect, base_mip, mip_count, base_layer, layer_count;
  noema_dv_h vk; uint8_t used;
} noema_dv_view;

typedef struct { noema_dv_h memory; uint64_t size, used; uint32_t type; } noema_dv_block;

typedef struct {
  noema_vk_cache *cache;
  int live;  /* the slot holds a session */
  int ready; /* MAKE_DEVICE ran to the end */
  void *instance, *physical, *device, *queue, *command;
  uint32_t queue_family, timestamp_bits;
  double timestamp_period;
  uint64_t granularity;
  noema_dv_memory_properties memory;
  uint64_t features;
  uint32_t push_limit;
  uint32_t width, height, flags;
  char *spv_dir;
  FILE *blobs; uint64_t blob_size;
  /* tables */
  uint32_t buffer_count, texture_count, sampler_count, res_count;
  noema_dv_buffer *buffers; noema_dv_texture *textures; noema_dv_sampler *samplers; noema_dv_res *res;
  uint32_t bgl_count, layout_count, pipeline_count, group_count;
  noema_dv_bgl *bgls; noema_dv_playout *layouts; noema_dv_pipeline *pipelines; noema_dv_group *groups;
  int have_resources, have_bgls, have_layouts, have_pipelines, have_groups;
  /* the machinery */
  noema_dv_h command_pool, fence, query_pool, descriptor_pool;
  noema_dv_h staging, staging_memory;
  uint8_t *staging_ptr;
  uint64_t staging_capacity, staging_used;
  noema_dv_block *blocks; uint32_t block_count, block_capacity;
  uint32_t current_block[NOEMA_DV_MEMORY_TYPES]; /* index + 1 into blocks, 0 = none */
  noema_dv_view *views; uint32_t view_capacity, view_count;
  int open;          /* a command buffer is being recorded */
  int write_pending; /* the open buffer holds only host writes, submitted by FLUSH_WRITES */
  int window_timed;  /* the open window wrote its first timestamp */
} noema_dv_session;

static noema_dv_session noema_dv_sessions[NOEMA_DV_MAX_SESSIONS];
static uint8_t *noema_dv_result_bytes;
static uint64_t noema_dv_result_length;

/* ------------------------------------------------------------------------ */
/* Errors                                                                      */
/* ------------------------------------------------------------------------ */

/* The function that last refused, named in the log with the pipeline detail. */
static const char *noema_dv_refused_in;
static int noema_dv_refuse_in(const char *where, noema_dv_error *error, uint32_t phase, uint32_t reason, uint32_t index)
{
  noema_dv_refused_in = where;
  error->phase = phase;
  error->reason = reason;
  error->native = 0;
  error->index = index;
  return 1;
}
#define noema_dv_refuse(...) noema_dv_refuse_in(__func__, __VA_ARGS__)

static int noema_dv_vkfail(noema_dv_error *error, uint32_t phase, int32_t result, uint32_t index)
{
  uint32_t reason = NOEMA_DV_R_VULKAN_FAILED;

  if (result == NOEMA_DV_ERROR_DEVICE_LOST) {
    reason = NOEMA_DV_R_DEVICE_LOST;
  } else if (result == NOEMA_DV_ERROR_OUT_OF_HOST_MEMORY || result == NOEMA_DV_ERROR_OUT_OF_DEVICE_MEMORY) {
    reason = NOEMA_DV_R_OUT_OF_MEMORY;
  }
  noema_dv_refuse(error, phase, reason, index);
  error->native = result;
  return 1;
}

/* Vulkan through the shim: the session's device or command buffer is the first handle; `s` is in scope. */
#define VKD(name, ...) noema_vk##name(s->cache, s->device, __VA_ARGS__)
#define VKC(name, ...) noema_vk##name(s->cache, s->command, __VA_ARGS__)

/* Whole-process time counters (logged every 100 windows): the fence wait, the submit, copies into the
 * staging area, file reads made by the machine, and the work between commands. */
int __stdcall noema_dvc_qpc(long long *) __asm__("QueryPerformanceCounter");
int __stdcall noema_dvc_qpf(long long *) __asm__("QueryPerformanceFrequency");
static uint64_t noema_dvc_us(void)
{
  long long f, t;
  noema_dvc_qpf(&f); noema_dvc_qpc(&t);
  return (uint64_t)t / (uint64_t)f * 1000000ull + (uint64_t)t % (uint64_t)f * 1000000ull / (uint64_t)f;
}
uint64_t noema_dv_us_marshal, noema_dv_marshal_bytes, noema_dv_us_command, noema_dv_first_us, noema_dv_commands;
static uint64_t noema_dv_us_fence, noema_dv_us_submit, noema_dv_us_stagecopy, noema_dv_stagecopy_bytes,
  noema_dv_us_readat, noema_dv_readat_bytes, noema_dv_fences;

/* ------------------------------------------------------------------------ */
/* The plan cursor                                                            */
/* ------------------------------------------------------------------------ */

typedef struct { const uint64_t *w; uint64_t n, at; int bad; } noema_dv_cur;

static uint64_t noema_dv_w(noema_dv_cur *c)
{
  if (c->bad != 0 || c->at >= c->n) {
    c->bad = 1;
    return 0;
  }
  c->at += 1;
  return c->w[c->at - 1u];
}

static uint32_t noema_dv_w32(noema_dv_cur *c)
{
  return (uint32_t)noema_dv_w(c);
}

/* A count of elements of at least `per` words each: bad when the words are not there. */
static uint64_t noema_dv_count(noema_dv_cur *c, uint64_t per)
{
  uint64_t count = noema_dv_w(c);

  if (c->bad != 0 || (per != 0 && count > (c->n - c->at) / per)) {
    c->bad = 1;
    return 0;
  }
  return count;
}

/* `length` words, one byte each, as a fresh NUL-terminated string; NULL when the plan ran out or memory did. */
static char *noema_dv_str(noema_dv_cur *c, uint64_t length)
{
  char *copy;
  uint64_t at;

  if (c->bad != 0 || length > c->n - c->at) {
    c->bad = 1;
    return NULL;
  }
  copy = (char *)malloc((size_t)length + 1u);
  if (copy == NULL) {
    c->bad = 1;
    return NULL;
  }
  for (at = 0; at < length; at += 1) {
    copy[at] = (char)(uint8_t)c->w[c->at + at];
  }
  copy[length] = '\0';
  c->at += length;
  return copy;
}

static uint32_t noema_dv_max1(uint32_t value)
{
  return value > 0 ? value : 1u;
}

static int noema_dv_fits(uint64_t offset, uint64_t size, uint64_t limit)
{
  return offset <= limit && size <= limit - offset;
}

/* ------------------------------------------------------------------------ */
/* Files                                                                      */
/* ------------------------------------------------------------------------ */

#define NOEMA_DV_PATH_UNITS 1024

/* Opens a UTF-8 path. NULL when it cannot be converted or opened. */
static FILE *noema_dv_fopen(const char *path, const char *mode)
{
  wchar_t wide[NOEMA_DV_PATH_UNITS];
  wchar_t wide_mode[8];
  uint32_t index;

  if (MultiByteToWideChar(65001u, 0, path, -1, wide, NOEMA_DV_PATH_UNITS) <= 0) {
    return NULL;
  }
  for (index = 0; mode[index] != '\0' && index < 7u; index += 1) {
    wide_mode[index] = (wchar_t)mode[index];
  }
  wide_mode[index] = L'\0';
  return _wfopen(wide, wide_mode);
}

/* `dir` + "/" + `name` as a fresh string. */
static char *noema_dv_join(const char *dir, const char *name)
{
  size_t dir_length = strlen(dir);
  size_t name_length = strlen(name);
  char *path = (char *)malloc(dir_length + name_length + 2u);

  if (path == NULL) {
    return NULL;
  }
  memcpy(path, dir, dir_length);
  if (dir_length > 0 && dir[dir_length - 1] != '/' && dir[dir_length - 1] != '\\') {
    path[dir_length] = '/';
    dir_length += 1;
  }
  memcpy(path + dir_length, name, name_length + 1u);
  return path;
}

/* Reads a whole file. 0 on success (`*data` is malloc'd), 1 when it cannot be read. */
static int noema_dv_read_file(const char *path, uint8_t **data, uint64_t *length)
{
  FILE *file = noema_dv_fopen(path, "rb");
  long long size = 0;
  uint8_t *bytes = NULL;

  *data = NULL;
  *length = 0;
  if (file == NULL) {
    return 1;
  }
  if (_fseeki64(file, 0, SEEK_END) != 0 || (size = _ftelli64(file)) < 0 || _fseeki64(file, 0, SEEK_SET) != 0) {
    fclose(file);
    return 1;
  }
  bytes = (uint8_t *)malloc((size_t)size + 4u);
  if (bytes == NULL || fread(bytes, 1, (size_t)size, file) != (size_t)size) {
    free(bytes);
    fclose(file);
    return 1;
  }
  fclose(file);
  *data = bytes;
  *length = (uint64_t)size;
  return 0;
}

/* Reads `length` bytes at `offset` of an open file into `into`. 0 on success. */
static int noema_dv_read_at(FILE *file, uint64_t offset, uint8_t *into, uint64_t length)
{
  if (length == 0) {
    return 0;
  }
  if (file == NULL) {
    return 1;
  }
  return (_fseeki64(file, (long long)offset, SEEK_SET) != 0 || fread(into, 1, (size_t)length, file) != (size_t)length) ? 1 : 0;
}

/* ------------------------------------------------------------------------ */
/* Memory                                                                     */
/* ------------------------------------------------------------------------ */

/* The first memory type that `bits` allows and that has `required` (and, when one exists, `preferred` too). */
static int noema_dv_pick_type(const noema_dv_session *s, uint32_t bits, uint32_t required, uint32_t preferred,
                              uint32_t *type)
{
  uint32_t pass;
  uint32_t at;

  for (pass = 0; pass < 2u; pass += 1) {
    uint32_t want = pass == 0 ? (required | preferred) : required;

    for (at = 0; at < s->memory.memoryTypeCount && at < NOEMA_DV_MEMORY_TYPES; at += 1) {
      if (((bits >> at) & 1u) != 0 && (s->memory.memoryTypes[at].propertyFlags & want) == want) {
        *type = at;
        return 0;
      }
    }
  }
  return 1;
}

static int noema_dv_block_add(noema_dv_session *s, noema_dv_h memory, uint64_t size, uint32_t type)
{
  if (s->block_count == s->block_capacity) {
    uint32_t capacity = s->block_capacity == 0 ? 16u : s->block_capacity * 2u;
    noema_dv_block *grown = (noema_dv_block *)realloc(s->blocks, (size_t)capacity * sizeof *grown);

    if (grown == NULL) {
      return 1;
    }
    s->blocks = grown;
    s->block_capacity = capacity;
  }
  s->blocks[s->block_count].memory = memory;
  s->blocks[s->block_count].size = size;
  s->blocks[s->block_count].used = 0;
  s->blocks[s->block_count].type = type;
  s->block_count += 1;
  return 0;
}

/*
 * Memory for one object. A small object is sub-allocated from the current block of its type (the block size and
 * `bufferImageGranularity` alignment keep buffers and images apart); a large one gets a block of its own; a
 * `dedicated` one is returned to the caller to free (the staging buffer, which is regrown).
 */
static int noema_dv_alloc(noema_dv_session *s, const noema_dv_memory_requirements *requirements, uint32_t required,
                          uint32_t preferred, int dedicated, noema_dv_h *memory, uint64_t *offset,
                          noema_dv_error *error, uint32_t phase, uint32_t index)
{
  uint32_t type = 0;
  noema_dv_memory_allocate_info info;
  uint64_t size = requirements->size;
  int shared = (dedicated == 0 && size <= NOEMA_DV_BLOCK_BYTES / 2u) ? 1 : 0;
  uint64_t align = requirements->alignment > s->granularity ? requirements->alignment : s->granularity;
  int32_t result;

  if (align == 0) {
    align = 1;
  }
  if (noema_dv_pick_type(s, requirements->memoryTypeBits, required, preferred, &type) != 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_UNSUPPORTED_FEATURE, index);
  }
  if (shared != 0 && s->current_block[type] != 0) {
    noema_dv_block *block = &s->blocks[s->current_block[type] - 1u];
    uint64_t at = NOEMA_DV_ALIGN_UP(block->used, align);

    if (at + size <= block->size) {
      block->used = at + size;
      *memory = block->memory;
      *offset = at;
      return 0;
    }
  }
  memset(&info, 0, sizeof info);
  info.sType = NOEMA_DV_ST_MEMORY_ALLOCATE_INFO;
  info.allocationSize = shared != 0 ? NOEMA_DV_BLOCK_BYTES : size;
  info.memoryTypeIndex = type;
  result = VKD(AllocateMemory, &info, NULL, memory);
  if (result != NOEMA_DV_SUCCESS) {
    return noema_dv_vkfail(error, phase, result, index);
  }
  *offset = 0;
  if (dedicated != 0) {
    return 0;
  }
  if (noema_dv_block_add(s, *memory, info.allocationSize, type) != 0) {
    VKD(FreeMemory, *memory, NULL);
    return noema_dv_refuse(error, phase, NOEMA_DV_R_OUT_OF_MEMORY, index);
  }
  if (shared != 0) {
    s->current_block[type] = s->block_count;
    s->blocks[s->block_count - 1u].used = size;
  }
  return 0;
}

/* A buffer with its memory bound. `offset_out` is where the memory was bound inside `memory`. */
static int noema_dv_create_buffer(noema_dv_session *s, uint64_t size, uint32_t usage, uint32_t required,
                                  uint32_t preferred, int dedicated, noema_dv_h *buffer, noema_dv_h *memory,
                                  uint64_t *offset_out, noema_dv_error *error, uint32_t phase, uint32_t index)
{
  noema_dv_buffer_create_info info;
  noema_dv_memory_requirements requirements;
  uint64_t offset = 0;
  int32_t result;

  memset(&info, 0, sizeof info);
  info.sType = NOEMA_DV_ST_BUFFER_CREATE_INFO;
  info.size = size;
  info.usage = usage;
  result = VKD(CreateBuffer, &info, NULL, buffer);
  if (result != NOEMA_DV_SUCCESS) {
    *buffer = 0;
    return noema_dv_vkfail(error, phase, result, index);
  }
  memset(&requirements, 0, sizeof requirements);
  (void)VKD(GetBufferMemoryRequirements, *buffer, &requirements);
  if (noema_dv_alloc(s, &requirements, required, preferred, dedicated, memory, &offset, error, phase, index) != 0) {
    (void)VKD(DestroyBuffer, *buffer, NULL);
    *buffer = 0;
    return 1;
  }
  result = VKD(BindBufferMemory, *buffer, *memory, offset);
  if (result != NOEMA_DV_SUCCESS) {
    (void)VKD(DestroyBuffer, *buffer, NULL);
    *buffer = 0;
    return noema_dv_vkfail(error, phase, result, index);
  }
  if (offset_out != NULL) {
    *offset_out = offset;
  }
  return 0;
}

/* ------------------------------------------------------------------------ */
/* Command buffer, barriers, staging                                          */
/* ------------------------------------------------------------------------ */

/* The one barrier the family emits, with any image layout transitions it carries. */
static void noema_dv_barrier(noema_dv_session *s, const noema_dv_image_barrier *images, uint32_t count)
{
  noema_dv_memory_barrier memory;

  memset(&memory, 0, sizeof memory);
  memory.sType = NOEMA_DV_ST_MEMORY_BARRIER;
  memory.srcAccessMask = NOEMA_DV_ACCESS_MEMORY_WRITE;
  memory.dstAccessMask = NOEMA_DV_ACCESS_MEMORY_READ | NOEMA_DV_ACCESS_MEMORY_WRITE;
  (void)VKC(CmdPipelineBarrier, NOEMA_DV_STAGE_ALL_COMMANDS, NOEMA_DV_STAGE_ALL_COMMANDS, 0, 1, &memory, 0, NULL,
            count, images);
}

static uint32_t noema_dv_layers_of(const noema_dv_texture *texture)
{
  return texture->dimension == 1u ? texture->depth_or_layers : 1u;
}

/* A layout transition of all of one texture's subresources. */
static noema_dv_image_barrier noema_dv_transition(const noema_dv_texture *texture, uint32_t from, uint32_t to)
{
  noema_dv_image_barrier barrier;

  memset(&barrier, 0, sizeof barrier);
  barrier.sType = NOEMA_DV_ST_IMAGE_MEMORY_BARRIER;
  barrier.srcAccessMask = from == NOEMA_DV_LAYOUT_UNDEFINED ? 0u : NOEMA_DV_ACCESS_MEMORY_WRITE;
  barrier.dstAccessMask = NOEMA_DV_ACCESS_MEMORY_READ | NOEMA_DV_ACCESS_MEMORY_WRITE;
  barrier.oldLayout = from;
  barrier.newLayout = to;
  barrier.srcQueueFamilyIndex = 0xFFFFFFFFu;
  barrier.dstQueueFamilyIndex = 0xFFFFFFFFu;
  barrier.image = texture->vk;
  barrier.subresourceRange.aspectMask = texture->aspect;
  barrier.subresourceRange.levelCount = texture->mips;
  barrier.subresourceRange.layerCount = noema_dv_layers_of(texture);
  return barrier;
}

/* Starts recording the session's one command buffer; every buffer opens with the full barrier. A buffer left
 * recording by an earlier failed plan is ended and dropped first. */
static int noema_dv_cb_begin(noema_dv_session *s, noema_dv_error *error, uint32_t phase, uint32_t index)
{
  noema_dv_command_buffer_begin_info begin;
  int32_t result;

  if (s->open != 0) {
    (void)noema_vkEndCommandBuffer(s->cache, s->command);
    s->open = 0;
    s->write_pending = 0;
  }
  memset(&begin, 0, sizeof begin);
  begin.sType = NOEMA_DV_ST_COMMAND_BUFFER_BEGIN_INFO;
  begin.flags = NOEMA_DV_CMD_ONE_TIME_SUBMIT;
  result = noema_vkBeginCommandBuffer(s->cache, s->command, &begin);
  if (result != NOEMA_DV_SUCCESS) {
    return noema_dv_vkfail(error, phase, result, index);
  }
  s->open = 1;
  s->staging_used = 0;
  noema_dv_barrier(s, NULL, 0);
  return 0;
}

/* Ends the command buffer, submits it and waits for the fence. */
static int noema_dv_cb_submit(noema_dv_session *s, noema_dv_error *error, uint32_t phase, uint32_t index)
{
  noema_dv_submit_info submit;
  void *commands[1];
  int32_t result;

  s->open = 0;
  s->write_pending = 0;
  result = noema_vkEndCommandBuffer(s->cache, s->command);
  if (result != NOEMA_DV_SUCCESS) {
    return noema_dv_vkfail(error, phase, result, index);
  }
  commands[0] = s->command;
  memset(&submit, 0, sizeof submit);
  submit.sType = NOEMA_DV_ST_SUBMIT_INFO;
  submit.commandBufferCount = 1;
  submit.pCommandBuffers = commands;
  {
    uint64_t t0 = noema_dvc_us();
    result = noema_vkQueueSubmit(s->cache, s->queue, 1, &submit, s->fence);
    noema_dv_us_submit += noema_dvc_us() - t0;
  }
  if (result != NOEMA_DV_SUCCESS) {
    return noema_dv_vkfail(error, phase, result, index);
  }
  {
    uint64_t t0 = noema_dvc_us();
    result = VKD(WaitForFences, 1, &s->fence, 1, NOEMA_DV_FENCE_WAIT_FOREVER);
    noema_dv_us_fence += noema_dvc_us() - t0;
    noema_dv_fences += 1;
  }
  if (result != NOEMA_DV_SUCCESS) {
    return noema_dv_vkfail(error, phase, result, index);
  }
  result = VKD(ResetFences, 1, &s->fence);
  if (result != NOEMA_DV_SUCCESS) {
    return noema_dv_vkfail(error, phase, result, index);
  }
  return 0;
}

/* Submits what is recorded and starts a new buffer: the staging area is free again. */
static int noema_dv_cb_flush(noema_dv_session *s, noema_dv_error *error, uint32_t phase, uint32_t index)
{
  if (noema_dv_cb_submit(s, error, phase, index) != 0) {
    return 1;
  }
  return noema_dv_cb_begin(s, error, phase, index);
}

/* Submits host writes still recorded, so that a command that records from a clean buffer finds them done. */
static int noema_dv_settle(noema_dv_session *s, noema_dv_error *error, uint32_t phase, uint32_t index)
{
  if (s->open != 0 && s->write_pending != 0) {
    return noema_dv_cb_submit(s, error, phase, index);
  }
  return 0;
}

/* Creates (or regrows to) a staging buffer of at least `bytes`. Nothing may be recorded against the old one. */
static int noema_dv_staging_ensure(noema_dv_session *s, uint64_t bytes, noema_dv_error *error, uint32_t phase,
                                   uint32_t index)
{
  uint64_t capacity = NOEMA_DV_STAGING_BYTES;
  uint64_t offset = 0;
  void *mapped = NULL;
  int32_t result;

  if (s->staging != 0 && s->staging_capacity >= bytes) {
    return 0;
  }
  if (bytes > capacity) {
    capacity = NOEMA_DV_ALIGN_UP(bytes, 4096ull);
  }
  if (s->staging != 0) {
    (void)VKD(UnmapMemory, s->staging_memory);
    (void)VKD(DestroyBuffer, s->staging, NULL);
    (void)VKD(FreeMemory, s->staging_memory, NULL);
    s->staging = 0;
    s->staging_memory = 0;
    s->staging_ptr = NULL;
    s->staging_capacity = 0;
  }
  if (noema_dv_create_buffer(s, capacity, NOEMA_DV_BUF_TRANSFER_SRC | NOEMA_DV_BUF_TRANSFER_DST,
                             NOEMA_DV_MEM_HOST_VISIBLE | NOEMA_DV_MEM_HOST_COHERENT, NOEMA_DV_MEM_HOST_CACHED, 1,
                             &s->staging, &s->staging_memory, &offset, error, phase, index) != 0) {
    return 1;
  }
  result = VKD(MapMemory, s->staging_memory, 0, capacity, 0, &mapped);
  if (result != NOEMA_DV_SUCCESS) {
    (void)VKD(DestroyBuffer, s->staging, NULL);
    (void)VKD(FreeMemory, s->staging_memory, NULL);
    s->staging = 0;
    s->staging_memory = 0;
    return noema_dv_vkfail(error, phase, result, index);
  }
  s->staging_ptr = (uint8_t *)mapped;
  s->staging_capacity = capacity;
  return 0;
}

/* Reserves `bytes` (16-aligned) of staging. When it is full and `flush` is set, submits and starts again. */
static int noema_dv_stage(noema_dv_session *s, uint64_t bytes, int flush, uint64_t *offset, noema_dv_error *error,
                          uint32_t phase, uint32_t index)
{
  uint64_t at = NOEMA_DV_ALIGN_UP(s->staging_used, 16ull);

  if (s->staging_capacity == 0) { /* no staging buffer: a chunk loop over it would never end */
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, index);
  }
  if (at + bytes > s->staging_capacity) {
    if (flush == 0 || bytes > s->staging_capacity) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_TOO_LARGE, index);
    }
    if (noema_dv_cb_flush(s, error, phase, index) != 0) {
      return 1;
    }
    at = 0;
  }
  *offset = at;
  s->staging_used = at + bytes;
  return 0;
}

/* ------------------------------------------------------------------------ */
/* Resource lookup and texture geometry                                       */
/* ------------------------------------------------------------------------ */

static const noema_dv_buffer *noema_dv_buffer_of(const noema_dv_session *s, uint64_t id)
{
  return (id >= 1u && id < s->res_count && s->res[id].kind == 1u) ? &s->buffers[s->res[id].index] : NULL;
}

static const noema_dv_texture *noema_dv_texture_of(const noema_dv_session *s, uint64_t id)
{
  return (id >= 1u && id < s->res_count && s->res[id].kind == 2u) ? &s->textures[s->res[id].index] : NULL;
}

/* The extent of one mip: width, height and (3-D only) depth. */
static void noema_dv_mip_extent(const noema_dv_texture *texture, uint32_t mip, uint32_t *width, uint32_t *height,
                                uint32_t *depth)
{
  *width = noema_dv_max1(mip < 32u ? texture->width >> mip : 0u);
  *height = noema_dv_max1(mip < 32u ? texture->height >> mip : 0u);
  *depth = texture->dimension == 2u ? noema_dv_max1(mip < 32u ? texture->depth_or_layers >> mip : 0u) : 1u;
}

/* The Vulkan image region of a texel copy: array layers for a 2-D texture, depth for a 3-D one. The values were
 * checked by Noema; nothing is judged here. */
static void noema_dv_region(const noema_dv_texture *texture, uint32_t mip, const uint32_t origin[3],
                            const uint32_t size[3], noema_dv_buffer_image_copy *region)
{
  memset(region, 0, sizeof *region);
  region->imageSubresource.aspectMask = texture->aspect;
  region->imageSubresource.mipLevel = mip;
  region->imageOffset.x = (int32_t)origin[0];
  region->imageOffset.y = (int32_t)origin[1];
  region->imageExtent.width = size[0];
  region->imageExtent.height = size[1];
  if (texture->dimension == 2u) {
    region->imageOffset.z = (int32_t)origin[2];
    region->imageExtent.depth = size[2];
    region->imageSubresource.layerCount = 1;
  } else {
    region->imageSubresource.baseArrayLayer = origin[2];
    region->imageSubresource.layerCount = size[2];
    region->imageExtent.depth = 1;
  }
}

/* ------------------------------------------------------------------------ */
/* Views                                                                      */
/* ------------------------------------------------------------------------ */

typedef struct {
  uint32_t texture; /* index in the texture table */
  uint32_t format;  /* format code */
  uint32_t dimension, aspect, base_mip, mip_count, base_layer, layer_count;
} noema_dv_view_key;

static uint32_t noema_dv_view_hash(const noema_dv_view_key *key)
{
  const uint8_t *bytes = (const uint8_t *)key;
  uint64_t hash = 0xcbf29ce484222325ull;
  size_t index;

  for (index = 0; index < sizeof *key; index += 1) {
    hash = (hash ^ bytes[index]) * 0x100000001b3ull;
  }
  return (uint32_t)(hash ^ (hash >> 32));
}

static int noema_dv_view_same(const noema_dv_view *view, const noema_dv_view_key *key)
{
  return view->used != 0 && view->texture == key->texture && view->format == key->format
      && view->dimension == key->dimension && view->aspect == key->aspect && view->base_mip == key->base_mip
      && view->mip_count == key->mip_count && view->base_layer == key->base_layer
      && view->layer_count == key->layer_count;
}

static int noema_dv_view_grow(noema_dv_session *s)
{
  uint32_t capacity = s->view_capacity == 0 ? 1024u : s->view_capacity * 2u;
  noema_dv_view *grown = (noema_dv_view *)calloc(capacity, sizeof *grown);
  uint32_t at;

  if (grown == NULL) {
    return 1;
  }
  for (at = 0; at < s->view_capacity; at += 1) {
    noema_dv_view_key key;
    uint32_t slot;

    if (s->views[at].used == 0) {
      continue;
    }
    key.texture = s->views[at].texture; key.format = s->views[at].format;
    key.dimension = s->views[at].dimension; key.aspect = s->views[at].aspect;
    key.base_mip = s->views[at].base_mip; key.mip_count = s->views[at].mip_count;
    key.base_layer = s->views[at].base_layer; key.layer_count = s->views[at].layer_count;
    slot = noema_dv_view_hash(&key) & (capacity - 1u);
    while (grown[slot].used != 0) {
      slot = (slot + 1u) & (capacity - 1u);
    }
    grown[slot] = s->views[at];
  }
  free(s->views);
  s->views = grown;
  s->view_capacity = capacity;
  return 0;
}

static const uint8_t noema_dv_view_types[6] = { 0, 1, 5, 3, 6, 2 }; /* D1, D2, D2Array, Cube, CubeArray, D3 */

/* The view of a texture a bind group element or a render-pass attachment names, made on first use and kept. */
static int noema_dv_view_get(noema_dv_session *s, const noema_dv_view_key *key, noema_dv_h *view,
                             noema_dv_error *error, uint32_t phase, uint32_t index)
{
  const noema_dv_texture *texture;
  const noema_dv_format *format = noema_dv_format_of(key->format);
  noema_dv_image_view_create_info info;
  uint32_t slot;
  int32_t result;

  if (key->texture >= s->texture_count) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, index);
  }
  texture = &s->textures[key->texture];
  if (format == NULL || key->dimension > 5u || key->aspect > 2u || key->aspect == 2u
      || (key->aspect == 1u && texture->aspect != NOEMA_DV_ASPECT_DEPTH)) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_UNSUPPORTED_FORMAT, index);
  }
  if (key->mip_count == 0 || key->layer_count == 0 || key->base_mip + key->mip_count > texture->mips
      || key->base_layer + key->layer_count > noema_dv_layers_of(texture)) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_RANGE_OUT_OF_BOUNDS, index);
  }
  if (s->view_count * 2u >= s->view_capacity && noema_dv_view_grow(s) != 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_OUT_OF_MEMORY, index);
  }
  slot = noema_dv_view_hash(key) & (s->view_capacity - 1u);
  while (s->views[slot].used != 0) {
    if (noema_dv_view_same(&s->views[slot], key)) {
      *view = s->views[slot].vk;
      return 0;
    }
    slot = (slot + 1u) & (s->view_capacity - 1u);
  }
  memset(&info, 0, sizeof info);
  info.sType = NOEMA_DV_ST_IMAGE_VIEW_CREATE_INFO;
  info.image = texture->vk;
  info.viewType = noema_dv_view_types[key->dimension];
  info.format = format->vk;
  info.subresourceRange.aspectMask = texture->aspect;
  info.subresourceRange.baseMipLevel = key->base_mip;
  info.subresourceRange.levelCount = key->mip_count;
  info.subresourceRange.baseArrayLayer = key->base_layer;
  info.subresourceRange.layerCount = key->layer_count;
  result = VKD(CreateImageView, &info, NULL, view);
  if (result != NOEMA_DV_SUCCESS) {
    return noema_dv_vkfail(error, phase, result, index);
  }
  s->views[slot].used = 1;
  s->views[slot].texture = key->texture; s->views[slot].format = key->format;
  s->views[slot].dimension = key->dimension; s->views[slot].aspect = key->aspect;
  s->views[slot].base_mip = key->base_mip; s->views[slot].mip_count = key->mip_count;
  s->views[slot].base_layer = key->base_layer; s->views[slot].layer_count = key->layer_count;
  s->views[slot].vk = *view;
  s->view_count += 1;
  return 0;
}

/* ------------------------------------------------------------------------ */
/* Instance, device, machinery                                                */
/* ------------------------------------------------------------------------ */

typedef struct {
  noema_dv_features2 f2;
  noema_dv_features11 f11;
  noema_dv_features12 f12;
  noema_dv_features13 f13;
  noema_dv_robustness2 r2;
} noema_dv_feature_set;

static void noema_dv_feature_set_init(noema_dv_feature_set *set, int with_robustness2)
{
  memset(set, 0, sizeof *set);
  set->f2.sType = NOEMA_DV_ST_PHYSICAL_DEVICE_FEATURES_2;
  set->f11.sType = NOEMA_DV_ST_PHYSICAL_DEVICE_VULKAN_1_1_FEATURES;
  set->f12.sType = NOEMA_DV_ST_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES;
  set->f13.sType = NOEMA_DV_ST_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES;
  set->r2.sType = NOEMA_DV_ST_ROBUSTNESS_2_FEATURES;
  set->f2.pNext = &set->f11;
  set->f11.pNext = &set->f12;
  set->f12.pNext = &set->f13;
  set->f13.pNext = with_robustness2 != 0 ? (void *)&set->r2 : NULL;
}

static uint32_t *noema_dv_feature_slot(noema_dv_feature_set *set, uint32_t id)
{
  const noema_dv_feature_row *row = &noema_dv_feature_rows[id];

  switch (row->group) {
  case 0: return &set->f2.features[row->index];
  case 1: return &set->f11.b[row->index];
  case 2: return &set->f12.b[row->index];
  case 3: return &set->f13.b[row->index];
  default: return row->index == 0 ? &set->r2.robustBufferAccess2 : &set->r2.robustImageAccess2;
  }
}

static uint32_t noema_dv_read_u32(const uint8_t *at)
{
  uint32_t value;

  memcpy(&value, at, sizeof value);
  return value;
}

/* Picks the physical device: the first discrete one, else the first (the session has no recorded GPU to match). */
static uint32_t noema_dv_pick_physical(noema_dv_session *s, void **devices, uint32_t count)
{
  uint32_t best = 0;
  uint32_t best_score = 0;
  uint32_t at;

  for (at = 0; at < count; at += 1) {
    noema_dv_properties properties;
    uint32_t score = 1;

    memset(&properties, 0, sizeof properties);
    (void)noema_vkGetPhysicalDeviceProperties(s->cache, devices[at], &properties);
    if (noema_dv_read_u32(properties.raw + NOEMA_DV_PROP_VENDOR_ID) == 0
        && noema_dv_read_u32(properties.raw + NOEMA_DV_PROP_DEVICE_ID) == 0) {
      score += 4u;
    }
    score += noema_dv_read_u32(properties.raw + NOEMA_DV_PROP_DEVICE_TYPE) == 2u ? 2u : 0u;
    if (score > best_score) {
      best_score = score;
      best = at;
    }
  }
  return best;
}

/* The instance and the device, with every feature of the closed table the GPU has enabled. */
static int noema_dv_make_device(noema_dv_session *s, noema_dv_error *error, uint32_t phase)
{
  noema_dv_application_info application;
  noema_dv_instance_create_info instance_info;
  void *devices[16];
  uint32_t device_count = 16;
  noema_dv_properties properties;
  noema_dv_queue_family families[32];
  uint32_t family_count = 32;
  noema_dv_extension_properties *extensions = NULL;
  uint32_t extension_count = 0;
  int has_robustness2 = 0;
  noema_dv_feature_set supported;
  noema_dv_feature_set enabled;
  uint64_t supported_mask = 0;
  uint64_t enable_mask;
  noema_dv_device_queue_create_info queue_info;
  noema_dv_device_create_info device_info;
  const char *extension_names[1] = { "VK_EXT_robustness2" };
  float priority = 1.0f;
  uint32_t id;
  uint32_t family;
  int32_t result;

  memset(&application, 0, sizeof application);
  application.sType = NOEMA_DV_ST_APPLICATION_INFO;
  application.pApplicationName = "noema-device";
  application.apiVersion = NOEMA_DV_API_VERSION_1_3;
  memset(&instance_info, 0, sizeof instance_info);
  instance_info.sType = NOEMA_DV_ST_INSTANCE_CREATE_INFO;
  instance_info.pApplicationInfo = &application;
  result = noema_vkCreateInstance(s->cache, &instance_info, NULL, &s->instance);
  if (result != NOEMA_DV_SUCCESS) {
    s->instance = NULL;
    return noema_dv_vkfail(error, phase, result, 0);
  }
  result = noema_vkEnumeratePhysicalDevices(s->cache, s->instance, &device_count, devices);
  if ((result != NOEMA_DV_SUCCESS && result != NOEMA_DV_INCOMPLETE) || device_count == 0) {
    return result < 0 ? noema_dv_vkfail(error, phase, result, 0)
                      : noema_dv_refuse(error, phase, NOEMA_DV_R_UNSUPPORTED_FEATURE, 0);
  }
  s->physical = devices[noema_dv_pick_physical(s, devices, device_count)];
  memset(&properties, 0, sizeof properties);
  (void)noema_vkGetPhysicalDeviceProperties(s->cache, s->physical, &properties);
  if (noema_dv_read_u32(properties.raw + NOEMA_DV_PROP_API_VERSION) < NOEMA_DV_API_VERSION_1_3) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_UNSUPPORTED_FEATURE, 0);
  }
  {
    uint32_t granularity_low = noema_dv_read_u32(properties.raw + NOEMA_DV_PROP_LIMITS + NOEMA_DV_LIMIT_BUFFER_IMAGE_GRANULARITY);
    uint32_t granularity_high = noema_dv_read_u32(properties.raw + NOEMA_DV_PROP_LIMITS + NOEMA_DV_LIMIT_BUFFER_IMAGE_GRANULARITY + 4u);
    float period;

    s->granularity = (uint64_t)granularity_low | ((uint64_t)granularity_high << 32);
    memcpy(&period, properties.raw + NOEMA_DV_PROP_LIMITS + NOEMA_DV_LIMIT_TIMESTAMP_PERIOD, sizeof period);
    s->timestamp_period = (double)period;
    s->push_limit = noema_dv_read_u32(properties.raw + NOEMA_DV_PROP_LIMITS + NOEMA_DV_LIMIT_MAX_PUSH_CONSTANTS);
  }
  memset(&s->memory, 0, sizeof s->memory);
  (void)noema_vkGetPhysicalDeviceMemoryProperties(s->cache, s->physical, &s->memory);
  memset(families, 0, sizeof families);
  (void)noema_vkGetPhysicalDeviceQueueFamilyProperties(s->cache, s->physical, &family_count, families);
  s->queue_family = 0xFFFFFFFFu;
  for (family = 0; family < family_count && family < 32u; family += 1) {
    if ((families[family].queueFlags & (NOEMA_DV_QUEUE_GRAPHICS | NOEMA_DV_QUEUE_COMPUTE))
        == (NOEMA_DV_QUEUE_GRAPHICS | NOEMA_DV_QUEUE_COMPUTE)) {
      s->queue_family = family;
      s->timestamp_bits = families[family].timestampValidBits;
      break;
    }
  }
  if (s->queue_family == 0xFFFFFFFFu) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_UNSUPPORTED_FEATURE, 0);
  }
  if (noema_vkEnumerateDeviceExtensionProperties(s->cache, s->physical, NULL, &extension_count, NULL) == NOEMA_DV_SUCCESS
      && extension_count > 0) {
    extensions = (noema_dv_extension_properties *)malloc((size_t)extension_count * sizeof *extensions);
    if (extensions != NULL
        && noema_vkEnumerateDeviceExtensionProperties(s->cache, s->physical, NULL, &extension_count, extensions)
               == NOEMA_DV_SUCCESS) {
      for (id = 0; id < extension_count; id += 1) {
        has_robustness2 |= strcmp(extensions[id].extensionName, extension_names[0]) == 0 ? 1 : 0;
      }
    }
    free(extensions);
  }
  noema_dv_feature_set_init(&supported, has_robustness2);
  (void)noema_vkGetPhysicalDeviceFeatures2(s->cache, s->instance, s->physical, &supported.f2);
  for (id = 0; id < NOEMA_DV_FEATURE_COUNT; id += 1) {
    supported_mask |= (*noema_dv_feature_slot(&supported, id) != 0) ? (1ull << id) : 0ull;
  }
  enable_mask = supported_mask;
  if (has_robustness2 != 0 && (supported_mask & (NOEMA_DV_F(ROBUST_BUFFER_ACCESS_2) | NOEMA_DV_F(ROBUST_IMAGE_ACCESS_2)))
                                  == (NOEMA_DV_F(ROBUST_BUFFER_ACCESS_2) | NOEMA_DV_F(ROBUST_IMAGE_ACCESS_2))) {
    enable_mask |= NOEMA_DV_F(ROBUST_BUFFER_ACCESS_2) | NOEMA_DV_F(ROBUST_IMAGE_ACCESS_2) | NOEMA_DV_F(ROBUST_BUFFER);
  } else {
    has_robustness2 = 0;
    enable_mask &= ~(NOEMA_DV_F(ROBUST_BUFFER_ACCESS_2) | NOEMA_DV_F(ROBUST_IMAGE_ACCESS_2));
  }
  noema_dv_feature_set_init(&enabled, has_robustness2);
  for (id = 0; id < NOEMA_DV_FEATURE_COUNT; id += 1) {
    if (((enable_mask >> id) & 1ull) != 0) {
      *noema_dv_feature_slot(&enabled, id) = NOEMA_DV_TRUE;
    }
  }
  s->features = enable_mask;
  memset(&queue_info, 0, sizeof queue_info);
  queue_info.sType = NOEMA_DV_ST_DEVICE_QUEUE_CREATE_INFO;
  queue_info.queueFamilyIndex = s->queue_family;
  queue_info.queueCount = 1;
  queue_info.pQueuePriorities = &priority;
  memset(&device_info, 0, sizeof device_info);
  device_info.sType = NOEMA_DV_ST_DEVICE_CREATE_INFO;
  device_info.pNext = &enabled.f2;
  device_info.queueCreateInfoCount = 1;
  device_info.pQueueCreateInfos = &queue_info;
  device_info.enabledExtensionCount = has_robustness2 != 0 ? 1u : 0u;
  device_info.ppEnabledExtensionNames = extension_names;
  result = noema_vkCreateDevice(s->cache, s->physical, &device_info, NULL, &s->device);
  if (result != NOEMA_DV_SUCCESS) {
    s->device = NULL;
    return noema_dv_vkfail(error, phase, result, 0);
  }
  result = noema_vkGetDeviceQueue(s->cache, s->device, s->queue_family, 0, &s->queue);
  if (result != NOEMA_DV_SUCCESS || s->queue == NULL) {
    return noema_dv_vkfail(error, phase, result, 0);
  }
  return 0;
}

/* The command pool, buffer, fence, timestamp pool and staging buffer of the session. */
static int noema_dv_make_machinery(noema_dv_session *s, noema_dv_error *error, uint32_t phase)
{
  noema_dv_command_pool_create_info pool;
  noema_dv_command_buffer_allocate_info allocate;
  noema_dv_fence_create_info fence;
  int32_t result;

  memset(&pool, 0, sizeof pool);
  pool.sType = NOEMA_DV_ST_COMMAND_POOL_CREATE_INFO;
  pool.flags = NOEMA_DV_COMMAND_POOL_RESET;
  pool.queueFamilyIndex = s->queue_family;
  result = VKD(CreateCommandPool, &pool, NULL, &s->command_pool);
  if (result != NOEMA_DV_SUCCESS) {
    return noema_dv_vkfail(error, phase, result, 0);
  }
  memset(&allocate, 0, sizeof allocate);
  allocate.sType = NOEMA_DV_ST_COMMAND_BUFFER_ALLOCATE_INFO;
  allocate.commandPool = s->command_pool;
  allocate.commandBufferCount = 1;
  result = VKD(AllocateCommandBuffers, &allocate, &s->command);
  if (result != NOEMA_DV_SUCCESS) {
    return noema_dv_vkfail(error, phase, result, 0);
  }
  memset(&fence, 0, sizeof fence);
  fence.sType = NOEMA_DV_ST_FENCE_CREATE_INFO;
  result = VKD(CreateFence, &fence, NULL, &s->fence);
  if (result != NOEMA_DV_SUCCESS) {
    return noema_dv_vkfail(error, phase, result, 0);
  }
  if (s->timestamp_bits > 0) {
    noema_dv_query_pool_create_info query;

    memset(&query, 0, sizeof query);
    query.sType = NOEMA_DV_ST_QUERY_POOL_CREATE_INFO;
    query.queryType = NOEMA_DV_QUERY_TYPE_TIMESTAMP;
    query.queryCount = 2; /* one window at a time: its first and last stamp */
    result = VKD(CreateQueryPool, &query, NULL, &s->query_pool);
    if (result != NOEMA_DV_SUCCESS) {
      return noema_dv_vkfail(error, phase, result, 0);
    }
  }
  return noema_dv_staging_ensure(s, NOEMA_DV_STAGING_BYTES, error, phase, 0);
}

/* ------------------------------------------------------------------------ */
/* Teardown                                                                   */
/* ------------------------------------------------------------------------ */

/* Releases everything the session made, in reverse order, whatever stage its creation reached. */
static void noema_dv_session_destroy(noema_dv_session *s)
{
  uint32_t index;

  if (s->device != NULL) {
    (void)noema_vkDeviceWaitIdle(s->cache, s->device);
    for (index = 0; index < s->view_capacity; index += 1) {
      if (s->views[index].used != 0) {
        (void)VKD(DestroyImageView, s->views[index].vk, NULL);
      }
    }
    for (index = 0; index < s->pipeline_count; index += 1) {
      if (s->pipelines[index].vk != 0) {
        (void)VKD(DestroyPipeline, s->pipelines[index].vk, NULL);
      }
    }
    for (index = 0; index < s->layout_count; index += 1) {
      if (s->layouts[index].vk != 0) {
        (void)VKD(DestroyPipelineLayout, s->layouts[index].vk, NULL);
      }
    }
    if (s->descriptor_pool != 0) {
      (void)VKD(DestroyDescriptorPool, s->descriptor_pool, NULL);
    }
    for (index = 0; index < s->bgl_count; index += 1) {
      if (s->bgls[index].vk != 0) {
        (void)VKD(DestroyDescriptorSetLayout, s->bgls[index].vk, NULL);
      }
    }
    for (index = 0; index < s->sampler_count; index += 1) {
      if (s->samplers[index].vk != 0) {
        (void)VKD(DestroySampler, s->samplers[index].vk, NULL);
      }
    }
    for (index = 0; index < s->texture_count; index += 1) {
      if (s->textures[index].vk != 0) {
        (void)VKD(DestroyImage, s->textures[index].vk, NULL);
      }
    }
    for (index = 0; index < s->buffer_count; index += 1) {
      if (s->buffers[index].vk != 0) {
        (void)VKD(DestroyBuffer, s->buffers[index].vk, NULL);
      }
    }
    if (s->staging != 0) {
      (void)VKD(UnmapMemory, s->staging_memory);
      (void)VKD(DestroyBuffer, s->staging, NULL);
      (void)VKD(FreeMemory, s->staging_memory, NULL);
    }
    for (index = 0; index < s->block_count; index += 1) {
      (void)VKD(FreeMemory, s->blocks[index].memory, NULL);
    }
    if (s->query_pool != 0) {
      (void)VKD(DestroyQueryPool, s->query_pool, NULL);
    }
    if (s->fence != 0) {
      (void)VKD(DestroyFence, s->fence, NULL);
    }
    if (s->command_pool != 0) {
      (void)VKD(DestroyCommandPool, s->command_pool, NULL);
    }
    (void)noema_vkDestroyDevice(s->cache, s->device, NULL);
  }
  if (s->instance != NULL) {
    (void)noema_vkDestroyInstance(s->cache, s->instance, NULL);
  }
  for (index = 0; s->bgls != NULL && index < s->bgl_count; index += 1) {
    free(s->bgls[index].entries);
  }
  for (index = 0; s->pipelines != NULL && index < s->pipeline_count; index += 1) {
    free(s->pipelines[index].spv[0]);
    free(s->pipelines[index].spv[1]);
    free(s->pipelines[index].entry[0]);
    free(s->pipelines[index].entry[1]);
  }
  if (s->blobs != NULL) {
    fclose(s->blobs);
  }
  free(s->blocks);
  free(s->views);
  free(s->buffers);
  free(s->textures);
  free(s->samplers);
  free(s->res);
  free(s->bgls);
  free(s->layouts);
  free(s->pipelines);
  free(s->groups);
  free(s->spv_dir);
  memset(s, 0, sizeof *s);
}

/* ------------------------------------------------------------------------ */
/* MAKE_DEVICE (1)                                                            */
/* ------------------------------------------------------------------------ */

/* Opens the blob file at `path` and checks its preamble (`NMRBLB01`, version 1). */
static int noema_dv_open_blobs(noema_dv_session *s, const char *path, noema_dv_error *error, uint32_t phase)
{
  uint8_t head[16];
  static const uint8_t magic[8] = { 'N', 'M', 'R', 'B', 'L', 'B', '0', '1' };

  s->blobs = noema_dv_fopen(path, "rb");
  if (s->blobs == NULL) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_PATH, 0);
  }
  if (fread(head, 1, sizeof head, s->blobs) != sizeof head || _fseeki64(s->blobs, 0, SEEK_END) != 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_TRUNCATED_FILE, 0);
  }
  s->blob_size = (uint64_t)_ftelli64(s->blobs);
  if (memcmp(head, magic, 8) != 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_MAGIC, 0);
  }
  return noema_dv_read_u32(head + 8) != 1u ? noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_VERSION, 0) : 0;
}

/* args: width height flags spvLen spv[] blobsLen blobs[]. The session is kept even when this fails, so that
 * CLOSE_SESSION destroys what exists. */
static int noema_dv_op_make_device(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t length;
  char *blobs;

  s->width = noema_dv_w32(c);
  s->height = noema_dv_w32(c);
  s->flags = noema_dv_w32(c);
  length = noema_dv_w(c);
  s->spv_dir = noema_dv_str(c, length);
  length = noema_dv_w(c);
  blobs = noema_dv_str(c, length);
  if (c->bad != 0 || s->spv_dir == NULL || blobs == NULL) {
    free(blobs);
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, 0);
  }
  if (blobs[0] != '\0' && noema_dv_open_blobs(s, blobs, error, phase) != 0) {
    free(blobs);
    return 1;
  }
  free(blobs);
  if (noema_dv_make_device(s, error, phase) != 0 || noema_dv_make_machinery(s, error, phase) != 0) {
    return 1;
  }
  s->ready = 1;
  return 0;
}

/* ------------------------------------------------------------------------ */
/* CREATE_RESOURCES (10)                                                      */
/* ------------------------------------------------------------------------ */

static uint32_t noema_dv_buffer_usage_of(uint32_t wgpu)
{
  uint32_t usage = NOEMA_DV_BUF_TRANSFER_SRC | NOEMA_DV_BUF_TRANSFER_DST | NOEMA_DV_BUF_INDIRECT;

  usage |= (wgpu & 16u) != 0 ? NOEMA_DV_BUF_INDEX : 0u;
  usage |= (wgpu & 32u) != 0 ? NOEMA_DV_BUF_VERTEX : 0u;
  usage |= (wgpu & 64u) != 0 ? NOEMA_DV_BUF_UNIFORM : 0u;
  usage |= (wgpu & 128u) != 0 ? NOEMA_DV_BUF_STORAGE : 0u;
  return usage;
}

static int noema_dv_create_texture(noema_dv_session *s, noema_dv_texture *texture, noema_dv_error *error,
                                   uint32_t phase)
{
  noema_dv_image_create_info info;
  noema_dv_image_format_list list;
  noema_dv_memory_requirements requirements;
  uint32_t formats[2];
  uint64_t offset = 0;
  noema_dv_h memory = 0;
  int32_t result;

  memset(&info, 0, sizeof info);
  info.sType = NOEMA_DV_ST_IMAGE_CREATE_INFO;
  info.imageType = texture->dimension == 2u ? 2u : 1u;
  info.format = texture->vk_format;
  info.extent.width = texture->width;
  info.extent.height = texture->height;
  info.extent.depth = texture->dimension == 2u ? texture->depth_or_layers : 1u;
  info.mipLevels = texture->mips;
  info.arrayLayers = noema_dv_layers_of(texture);
  info.samples = 1;
  info.usage = NOEMA_DV_IMG_TRANSFER_SRC | NOEMA_DV_IMG_TRANSFER_DST;
  info.usage |= (texture->usage & 4u) != 0 ? NOEMA_DV_IMG_SAMPLED : 0u;
  info.usage |= (texture->usage & 8u) != 0 ? NOEMA_DV_IMG_STORAGE : 0u;
  if ((texture->usage & 16u) != 0 || texture->kind == 1u) {
    info.usage |= texture->aspect == NOEMA_DV_ASPECT_DEPTH ? NOEMA_DV_IMG_DEPTH_ATTACHMENT : NOEMA_DV_IMG_COLOR_ATTACHMENT;
  }
  if (texture->dimension == 1u && info.arrayLayers >= 6u && texture->width == texture->height) {
    info.flags |= NOEMA_DV_IMG_CREATE_CUBE_COMPATIBLE;
  }
  if (texture->view_format != 0) {
    formats[0] = texture->vk_format;
    formats[1] = noema_dv_formats[texture->view_format].vk;
    memset(&list, 0, sizeof list);
    list.sType = NOEMA_DV_ST_IMAGE_FORMAT_LIST_CREATE_INFO;
    list.viewFormatCount = 2;
    list.pViewFormats = formats;
    info.pNext = &list;
    info.flags |= NOEMA_DV_IMG_CREATE_MUTABLE_FORMAT;
  }
  result = VKD(CreateImage, &info, NULL, &texture->vk);
  if (result != NOEMA_DV_SUCCESS) {
    texture->vk = 0;
    return noema_dv_vkfail(error, phase, result, texture->id);
  }
  memset(&requirements, 0, sizeof requirements);
  (void)VKD(GetImageMemoryRequirements, texture->vk, &requirements);
  if (noema_dv_alloc(s, &requirements, 0, NOEMA_DV_MEM_DEVICE_LOCAL, 0, &memory, &offset, error, phase, texture->id) != 0) {
    return 1;
  }
  result = VKD(BindImageMemory, texture->vk, memory, offset);
  return result != NOEMA_DV_SUCCESS ? noema_dv_vkfail(error, phase, result, texture->id) : 0;
}

static const uint8_t noema_dv_address_modes[4] = { 2, 0, 1, 3 };       /* ClampToEdge, Repeat, Mirror, ClampToBorder */
static const uint8_t noema_dv_border_colors[3] = { 0, 2, 4 };          /* TransparentBlack, OpaqueBlack, OpaqueWhite */

static int noema_dv_create_sampler(noema_dv_session *s, noema_dv_sampler *sampler, noema_dv_error *error,
                                   uint32_t phase)
{
  noema_dv_sampler_create_info info;
  int32_t result;

  if (sampler->address[0] > 3u || sampler->address[1] > 3u || sampler->address[2] > 3u || sampler->border > 2u
      || sampler->compare > 8u) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, sampler->id);
  }
  memset(&info, 0, sizeof info);
  info.sType = NOEMA_DV_ST_SAMPLER_CREATE_INFO;
  info.magFilter = sampler->mag;
  info.minFilter = sampler->min;
  info.mipmapMode = sampler->mip;
  info.addressModeU = noema_dv_address_modes[sampler->address[0]];
  info.addressModeV = noema_dv_address_modes[sampler->address[1]];
  info.addressModeW = noema_dv_address_modes[sampler->address[2]];
  info.anisotropyEnable = sampler->aniso > 1u ? NOEMA_DV_TRUE : 0u;
  info.maxAnisotropy = (float)sampler->aniso;
  info.compareEnable = sampler->compare != 0 ? NOEMA_DV_TRUE : 0u;
  info.compareOp = sampler->compare != 0 ? sampler->compare - 1u : 0u;
  info.minLod = sampler->lod_min;
  info.maxLod = sampler->lod_max;
  info.borderColor = noema_dv_border_colors[sampler->border];
  result = VKD(CreateSampler, &info, NULL, &sampler->vk);
  return result != NOEMA_DV_SUCCESS ? noema_dv_vkfail(error, phase, result, sampler->id) : 0;
}

/* Every buffer and texture is created with zero contents: images move from UNDEFINED to GENERAL, where they live
 * between passes, buffers are filled with zero and textures cleared. */
static int noema_dv_restore(noema_dv_session *s, noema_dv_error *error, uint32_t phase, uint32_t index)
{
  uint32_t at;

  if (noema_dv_cb_begin(s, error, phase, index) != 0) {
    return 1;
  }
  {
    noema_dv_image_barrier batch[64];
    uint32_t held = 0;

    for (at = 0; at < s->texture_count; at += 1) {
      batch[held] = noema_dv_transition(&s->textures[at], NOEMA_DV_LAYOUT_UNDEFINED, NOEMA_DV_LAYOUT_GENERAL);
      held += 1;
      if (held == 64u || at + 1u == s->texture_count) {
        noema_dv_barrier(s, batch, held);
        held = 0;
      }
    }
  }
  for (at = 0; at < s->buffer_count; at += 1) {
    (void)VKC(CmdFillBuffer, s->buffers[at].vk, 0, NOEMA_DV_ALIGN_UP(s->buffers[at].size, 4ull), 0);
  }
  for (at = 0; at < s->texture_count; at += 1) {
    const noema_dv_texture *texture = &s->textures[at];
    noema_dv_subresource_range range;

    memset(&range, 0, sizeof range);
    range.aspectMask = texture->aspect;
    range.levelCount = texture->mips;
    range.layerCount = noema_dv_layers_of(texture);
    if (texture->aspect == NOEMA_DV_ASPECT_DEPTH) {
      noema_dv_clear_depth_stencil zero = { 0.0f, 0 };

      (void)VKC(CmdClearDepthStencilImage, texture->vk, NOEMA_DV_LAYOUT_GENERAL, &zero, 1, &range);
    } else {
      noema_dv_clear_color zero;

      memset(&zero, 0, sizeof zero);
      (void)VKC(CmdClearColorImage, texture->vk, NOEMA_DV_LAYOUT_GENERAL, &zero, 1, &range);
    }
  }
  return noema_dv_cb_submit(s, error, phase, index);
}

/* args: image(Buf[]) image(Tex[]) image(Smp[]). */
static int noema_dv_op_create_resources(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase,
                                        uint32_t op_index)
{
  uint64_t nb, nt, ns, at;
  noema_dv_buffer *buffers;
  noema_dv_texture *textures;
  noema_dv_sampler *samplers;
  noema_dv_res *res;

  if (s->have_resources != 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, op_index);
  }
  nb = noema_dv_count(c, 7);
  buffers = (noema_dv_buffer *)calloc((size_t)noema_dv_max1((uint32_t)nb), sizeof *buffers);
  for (at = 0; at < nb && c->bad == 0 && buffers != NULL; at += 1) {
    noema_dv_buffer *b = &buffers[at];

    b->id = noema_dv_w32(c); b->usage = noema_dv_w32(c); b->size = noema_dv_w(c);
    (void)noema_dv_w(c); (void)noema_dv_w(c); (void)noema_dv_w(c); /* blobOff blobLen owner: contents are zero */
    b->flags = noema_dv_w32(c);
  }
  nt = c->bad == 0 ? noema_dv_count(c, 16) : 0;
  textures = (noema_dv_texture *)calloc((size_t)noema_dv_max1((uint32_t)nt), sizeof *textures);
  for (at = 0; at < nt && c->bad == 0 && textures != NULL; at += 1) {
    noema_dv_texture *t = &textures[at];

    t->id = noema_dv_w32(c); t->usage = noema_dv_w32(c); t->width = noema_dv_w32(c); t->height = noema_dv_w32(c);
    t->depth_or_layers = noema_dv_w32(c); t->mips = noema_dv_w32(c); t->format = noema_dv_w32(c);
    t->dimension = noema_dv_w32(c); t->kind = noema_dv_w32(c); t->view_format = noema_dv_w32(c);
    t->flags = noema_dv_w32(c);
    (void)noema_dv_w(c); (void)noema_dv_w(c); /* blobOff blobLen */
    (void)noema_dv_w(c); (void)noema_dv_w(c); (void)noema_dv_w(c); /* bytes vkFormat aspect: from the format table */
  }
  ns = c->bad == 0 ? noema_dv_count(c, 12) : 0;
  samplers = (noema_dv_sampler *)calloc((size_t)noema_dv_max1((uint32_t)ns), sizeof *samplers);
  for (at = 0; at < ns && c->bad == 0 && samplers != NULL; at += 1) {
    noema_dv_sampler *m = &samplers[at];
    uint32_t bits;

    m->id = noema_dv_w32(c);
    m->address[0] = noema_dv_w32(c); m->address[1] = noema_dv_w32(c); m->address[2] = noema_dv_w32(c);
    m->mag = noema_dv_w32(c); m->min = noema_dv_w32(c); m->mip = noema_dv_w32(c); m->compare = noema_dv_w32(c);
    m->aniso = noema_dv_w32(c); m->border = noema_dv_w32(c);
    bits = noema_dv_w32(c); memcpy(&m->lod_min, &bits, sizeof bits);
    bits = noema_dv_w32(c); memcpy(&m->lod_max, &bits, sizeof bits);
  }
  res = (noema_dv_res *)calloc((size_t)(nb + nt) + 1u, sizeof *res);
  if (buffers == NULL || textures == NULL || samplers == NULL || res == NULL) {
    free(buffers); free(textures); free(samplers); free(res);
    return noema_dv_refuse(error, phase, c->bad != 0 ? NOEMA_DV_R_BAD_STATE : NOEMA_DV_R_OUT_OF_MEMORY, op_index);
  }
  if (c->bad != 0) {
    free(buffers); free(textures); free(samplers); free(res);
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, op_index);
  }
  s->buffers = buffers; s->textures = textures; s->samplers = samplers; s->res = res;
  s->buffer_count = (uint32_t)nb; s->texture_count = (uint32_t)nt; s->sampler_count = (uint32_t)ns;
  s->res_count = (uint32_t)(nb + nt) + 1u;
  s->have_resources = 1;
  for (at = 0; at < nb; at += 1) {
    if (buffers[at].id == 0 || buffers[at].id >= s->res_count || res[buffers[at].id].kind != 0) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_UNKNOWN_RESOURCE, buffers[at].id);
    }
    if (buffers[at].size == 0) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_RANGE_OUT_OF_BOUNDS, buffers[at].id);
    }
    res[buffers[at].id].kind = 1;
    res[buffers[at].id].index = (uint32_t)at;
  }
  for (at = 0; at < nt; at += 1) {
    noema_dv_texture *t = &textures[at];
    const noema_dv_format *format = noema_dv_format_of(t->format);

    if (t->id == 0 || t->id >= s->res_count || res[t->id].kind != 0) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_UNKNOWN_RESOURCE, t->id);
    }
    if (format == NULL || t->dimension == 0u || t->dimension > 2u
        || (t->view_format != 0 && noema_dv_format_of(t->view_format) == NULL)) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_UNSUPPORTED_FORMAT, t->id);
    }
    if (t->width == 0 || t->height == 0 || t->depth_or_layers == 0 || t->mips == 0 || t->mips > 32u) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_RANGE_OUT_OF_BOUNDS, t->id);
    }
    t->bytes = format->bytes;
    t->vk_format = format->vk;
    t->aspect = format->depth != 0 ? NOEMA_DV_ASPECT_DEPTH : NOEMA_DV_ASPECT_COLOR;
    res[t->id].kind = 2;
    res[t->id].index = (uint32_t)at;
  }
  for (at = 0; at < nb; at += 1) {
    noema_dv_h memory = 0;
    uint64_t offset = 0;

    if (noema_dv_create_buffer(s, NOEMA_DV_ALIGN_UP(buffers[at].size, 4ull), noema_dv_buffer_usage_of(buffers[at].usage),
                               0, NOEMA_DV_MEM_DEVICE_LOCAL, 0, &buffers[at].vk, &memory, &offset, error, phase,
                               buffers[at].id) != 0) {
      return 1;
    }
  }
  for (at = 0; at < nt; at += 1) {
    if (noema_dv_create_texture(s, &textures[at], error, phase) != 0) {
      return 1;
    }
  }
  for (at = 0; at < ns; at += 1) {
    if (noema_dv_create_sampler(s, &samplers[at], error, phase) != 0) {
      return 1;
    }
  }
  return noema_dv_restore(s, error, phase, op_index);
}

/* ------------------------------------------------------------------------ */
/* CREATE_LAYOUTS (11), CREATE_PIPELINES (12)                                 */
/* ------------------------------------------------------------------------ */

static uint32_t noema_dv_stage_flags_of(uint32_t visibility)
{
  return ((visibility & 1u) != 0 ? NOEMA_DV_SHADER_VERTEX : 0u) | ((visibility & 2u) != 0 ? NOEMA_DV_SHADER_FRAGMENT : 0u)
      | ((visibility & 4u) != 0 ? NOEMA_DV_SHADER_COMPUTE : 0u);
}

/* The descriptor type of a bind-group-layout entry. */
static uint32_t noema_dv_descriptor_type_of(const noema_dv_bgl_entry *entry)
{
  switch (entry->kind) {
  case 0: return entry->dynamic_offset != 0 ? NOEMA_DV_DESC_UNIFORM_BUFFER_DYNAMIC : NOEMA_DV_DESC_UNIFORM_BUFFER;
  case 1:
  case 2: return entry->dynamic_offset != 0 ? NOEMA_DV_DESC_STORAGE_BUFFER_DYNAMIC : NOEMA_DV_DESC_STORAGE_BUFFER;
  case 3: return NOEMA_DV_DESC_SAMPLED_IMAGE;
  case 4: return NOEMA_DV_DESC_STORAGE_IMAGE;
  default: return NOEMA_DV_DESC_SAMPLER;
  }
}

static int noema_dv_create_bgl(noema_dv_session *s, noema_dv_bgl *bgl, noema_dv_error *error, uint32_t phase)
{
  noema_dv_dsl_binding *bindings = (noema_dv_dsl_binding *)calloc(noema_dv_max1(bgl->entry_count), sizeof *bindings);
  uint32_t *flags = (uint32_t *)calloc(noema_dv_max1(bgl->entry_count), sizeof *flags);
  noema_dv_dsl_create_info info;
  noema_dv_dsl_binding_flags flag_info;
  uint32_t entry;
  int32_t result;

  if (bindings == NULL || flags == NULL) {
    free(bindings);
    free(flags);
    return noema_dv_refuse(error, phase, NOEMA_DV_R_OUT_OF_MEMORY, bgl->id);
  }
  for (entry = 0; entry < bgl->entry_count; entry += 1) {
    const noema_dv_bgl_entry *item = &bgl->entries[entry];

    bindings[entry].binding = item->rank;
    bindings[entry].descriptorType = noema_dv_descriptor_type_of(item);
    bindings[entry].descriptorCount = noema_dv_max1(item->array_count);
    bindings[entry].stageFlags = noema_dv_stage_flags_of(item->visibility);
    flags[entry] = item->array_count > 0 ? NOEMA_DV_DESC_BINDING_PARTIALLY_BOUND : 0u;
  }
  memset(&flag_info, 0, sizeof flag_info);
  flag_info.sType = NOEMA_DV_ST_DESCRIPTOR_SET_LAYOUT_BINDING_FLAGS;
  flag_info.bindingCount = bgl->entry_count;
  flag_info.pBindingFlags = flags;
  memset(&info, 0, sizeof info);
  info.sType = NOEMA_DV_ST_DESCRIPTOR_SET_LAYOUT_CREATE_INFO;
  info.pNext = &flag_info;
  info.bindingCount = bgl->entry_count;
  info.pBindings = bindings;
  result = VKD(CreateDescriptorSetLayout, &info, NULL, &bgl->vk);
  free(bindings);
  free(flags);
  return result != NOEMA_DV_SUCCESS ? noema_dv_vkfail(error, phase, result, bgl->id) : 0;
}

/* args: image(Bgl[]) image(Playout[]). The descriptor set layouts are made here; the pipeline layouts are made by
 * CREATE_PIPELINES, because their push-constant stages are those of the pipelines that use them. */
static int noema_dv_op_create_layouts(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase,
                                      uint32_t op_index)
{
  uint64_t nb, nl, at, entry, set;
  noema_dv_bgl *bgls;
  noema_dv_playout *layouts;

  if (s->have_bgls != 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, op_index);
  }
  nb = noema_dv_count(c, 3);
  bgls = (noema_dv_bgl *)calloc((size_t)noema_dv_max1((uint32_t)nb), sizeof *bgls);
  for (at = 0; at < nb && c->bad == 0 && bgls != NULL; at += 1) {
    noema_dv_bgl *b = &bgls[at];
    uint64_t ne;

    b->id = noema_dv_w32(c);
    ne = noema_dv_count(c, 12);
    b->entries = (noema_dv_bgl_entry *)calloc((size_t)noema_dv_max1((uint32_t)ne), sizeof *b->entries);
    if (b->entries == NULL) {
      c->bad = 1;
      break;
    }
    b->entry_count = (uint32_t)ne;
    for (entry = 0; entry < ne && c->bad == 0; entry += 1) {
      noema_dv_bgl_entry *e = &b->entries[entry];

      e->binding = noema_dv_w32(c); e->visibility = noema_dv_w32(c); e->kind = noema_dv_w32(c);
      e->dynamic_offset = noema_dv_w32(c); e->view_dimension = noema_dv_w32(c); e->sample_type = noema_dv_w32(c);
      e->sampler_type = noema_dv_w32(c); e->storage_access = noema_dv_w32(c); e->storage_format = noema_dv_w32(c);
      e->array_count = noema_dv_w32(c); e->min_binding_size = noema_dv_w32(c); e->rank = noema_dv_w32(c);
    }
    b->dynamic_count = noema_dv_w32(c);
  }
  nl = c->bad == 0 ? noema_dv_count(c, 3) : 0;
  layouts = (noema_dv_playout *)calloc((size_t)noema_dv_max1((uint32_t)nl), sizeof *layouts);
  for (at = 0; at < nl && c->bad == 0 && layouts != NULL; at += 1) {
    noema_dv_playout *l = &layouts[at];
    uint64_t sets;

    l->id = noema_dv_w32(c);
    sets = noema_dv_count(c, 1);
    if (sets > NOEMA_DV_MAX_SETS) {
      c->bad = 2; /* too many sets: refused below */
      break;
    }
    l->set_count = (uint32_t)sets;
    for (set = 0; set < sets; set += 1) {
      l->bgl[set] = noema_dv_w32(c);
    }
    l->immediate_size = noema_dv_w32(c);
  }
  if (bgls == NULL || layouts == NULL || c->bad != 0) {
    uint32_t reason = c->bad == 2 ? NOEMA_DV_R_UNSUPPORTED_FEATURE
                                  : (bgls == NULL || layouts == NULL ? NOEMA_DV_R_OUT_OF_MEMORY : NOEMA_DV_R_BAD_STATE);

    for (at = 0; bgls != NULL && at < nb; at += 1) {
      free(bgls[at].entries);
    }
    free(bgls);
    free(layouts);
    return noema_dv_refuse(error, phase, reason, op_index);
  }
  for (at = 0; at < nl; at += 1) {
    if (layouts[at].immediate_size > NOEMA_DV_IMMEDIATE_BYTES) {
      uint32_t id = layouts[at].id;

      for (set = 0; set < nb; set += 1) {
        free(bgls[set].entries);
      }
      free(bgls);
      free(layouts);
      return noema_dv_refuse(error, phase, NOEMA_DV_R_UNSUPPORTED_FEATURE, id);
    }
    for (set = 0; set < layouts[at].set_count; set += 1) {
      if (layouts[at].bgl[set] >= nb) {
        uint32_t id = layouts[at].id;

        for (entry = 0; entry < nb; entry += 1) {
          free(bgls[entry].entries);
        }
        free(bgls);
        free(layouts);
        return noema_dv_refuse(error, phase, NOEMA_DV_R_LAYOUT_MISMATCH, id);
      }
    }
  }
  s->bgls = bgls; s->bgl_count = (uint32_t)nb; s->layouts = layouts; s->layout_count = (uint32_t)nl;
  s->have_bgls = 1;
  for (at = 0; at < nb; at += 1) {
    if (noema_dv_create_bgl(s, &bgls[at], error, phase) != 0) {
      return 1;
    }
  }
  return 0;
}

static const uint8_t noema_dv_blend_factors[13] = { 0, 1, 2, 3, 6, 7, 4, 5, 8, 9, 14, 10, 11 };

/* The stage flag a pipeline stage slot has: compute, or vertex then fragment. */
static uint32_t noema_dv_stage_flag(const noema_dv_pipeline *pipeline, uint32_t slot)
{
  return pipeline->kind == 0 ? NOEMA_DV_SHADER_COMPUTE : (slot == 0 ? NOEMA_DV_SHADER_VERTEX : NOEMA_DV_SHADER_FRAGMENT);
}

/* One shader module from the `.spv` file `name` of the session's spv directory. */
static int noema_dv_make_module(noema_dv_session *s, const char *name, noema_dv_h *module, noema_dv_error *error,
                                uint32_t phase, uint32_t id)
{
  noema_dv_shader_module_create_info info;
  uint8_t *bytes = NULL;
  uint64_t length = 0;
  char *path = noema_dv_join(s->spv_dir, name);
  int failed;
  int32_t result;

  if (path == NULL) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_OUT_OF_MEMORY, id);
  }
  failed = noema_dv_read_file(path, &bytes, &length);
  free(path);
  if (failed != 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_SPV_MISSING, id);
  }
  if ((length & 3u) != 0 || length < 20u || (((uintptr_t)bytes) & 3u) != 0) {
    free(bytes);
    return noema_dv_refuse(error, phase, NOEMA_DV_R_TRUNCATED_FILE, id);
  }
  memset(&info, 0, sizeof info);
  info.sType = NOEMA_DV_ST_SHADER_MODULE_CREATE_INFO;
  info.codeSize = (size_t)length;
  info.pCode = (const uint32_t *)(void *)bytes;
  result = VKD(CreateShaderModule, &info, NULL, module);
  free(bytes);
  return result != NOEMA_DV_SUCCESS ? noema_dv_vkfail(error, phase, result, id) : 0;
}

static int noema_dv_create_graphics(noema_dv_session *s, noema_dv_pipeline *pipeline, noema_dv_error *error,
                                    uint32_t phase)
{
  noema_dv_shader_stage stages[2];
  noema_dv_h modules[2] = { 0, 0 };
  uint32_t stage_count = 0;
  noema_dv_vertex_input_state vertex;
  noema_dv_input_assembly_state assembly;
  noema_dv_viewport_state viewport;
  noema_dv_rasterization_state raster;
  noema_dv_multisample_state multisample;
  noema_dv_depth_stencil_state depth;
  noema_dv_blend_attachment attachments[NOEMA_DV_MAX_TARGETS];
  noema_dv_color_blend_state blend;
  noema_dv_dynamic_state dynamic;
  static const uint32_t dynamic_states[4] = { NOEMA_DV_DYN_VIEWPORT, NOEMA_DV_DYN_SCISSOR, NOEMA_DV_DYN_BLEND_CONSTANTS,
                                              NOEMA_DV_DYN_STENCIL_REFERENCE };
  noema_dv_pipeline_rendering_info rendering;
  uint32_t color_formats[NOEMA_DV_MAX_TARGETS];
  noema_dv_graphics_pipeline_create_info info;
  uint32_t sample_mask = (uint32_t)pipeline->sample_mask;
  uint32_t slot;
  uint32_t target;
  int failed = 0;
  int32_t result = NOEMA_DV_SUCCESS;

  memset(stages, 0, sizeof stages);
  for (slot = 0; slot < 2u; slot += 1) {
    if (pipeline->spv[slot] == NULL || pipeline->spv[slot][0] == '\0') {
      continue;
    }
    if (noema_dv_make_module(s, pipeline->spv[slot], &modules[slot], error, phase, pipeline->id) != 0) {
      failed = 1;
      break;
    }
    stages[stage_count].sType = NOEMA_DV_ST_PIPELINE_SHADER_STAGE;
    stages[stage_count].stage = noema_dv_stage_flag(pipeline, slot);
    stages[stage_count].module = modules[slot];
    stages[stage_count].pName = pipeline->entry[slot];
    stage_count += 1;
  }
  memset(&vertex, 0, sizeof vertex);
  vertex.sType = NOEMA_DV_ST_PIPELINE_VERTEX_INPUT;
  memset(&assembly, 0, sizeof assembly);
  assembly.sType = NOEMA_DV_ST_PIPELINE_INPUT_ASSEMBLY;
  assembly.topology = pipeline->topology;
  assembly.primitiveRestartEnable = (pipeline->topology == 2u || pipeline->topology == 4u) ? NOEMA_DV_TRUE : 0u;
  memset(&viewport, 0, sizeof viewport);
  viewport.sType = NOEMA_DV_ST_PIPELINE_VIEWPORT;
  viewport.viewportCount = 1;
  viewport.scissorCount = 1;
  memset(&raster, 0, sizeof raster);
  raster.sType = NOEMA_DV_ST_PIPELINE_RASTERIZATION;
  raster.depthClampEnable = pipeline->unclipped_depth != 0 ? NOEMA_DV_TRUE : 0u;
  raster.cullMode = pipeline->cull_mode == 0 ? 0u : (pipeline->cull_mode == 1u ? 1u : 2u);
  raster.frontFace = pipeline->front_face;
  raster.depthBiasEnable = (pipeline->bias_constant != 0 || pipeline->bias_slope != 0.0f || pipeline->bias_clamp != 0.0f)
                               ? NOEMA_DV_TRUE : 0u;
  raster.depthBiasConstantFactor = (float)pipeline->bias_constant;
  raster.depthBiasClamp = pipeline->bias_clamp;
  raster.depthBiasSlopeFactor = pipeline->bias_slope;
  raster.lineWidth = 1.0f;
  memset(&multisample, 0, sizeof multisample);
  multisample.sType = NOEMA_DV_ST_PIPELINE_MULTISAMPLE;
  multisample.rasterizationSamples = 1;
  multisample.pSampleMask = sample_mask != 0xFFFFFFFFu ? &sample_mask : NULL;
  multisample.alphaToCoverageEnable = pipeline->alpha_to_coverage != 0 ? NOEMA_DV_TRUE : 0u;
  memset(&depth, 0, sizeof depth);
  depth.sType = NOEMA_DV_ST_PIPELINE_DEPTH_STENCIL;
  depth.depthTestEnable = pipeline->ds_present != 0 ? NOEMA_DV_TRUE : 0u;
  depth.depthWriteEnable = (pipeline->ds_present != 0 && pipeline->depth_write != 0) ? NOEMA_DV_TRUE : 0u;
  depth.depthCompareOp = pipeline->depth_compare == 0 ? 7u : pipeline->depth_compare - 1u;
  depth.maxDepthBounds = 1.0f;
  memset(attachments, 0, sizeof attachments);
  memset(color_formats, 0, sizeof color_formats);
  for (target = 0; target < pipeline->target_count; target += 1) {
    const noema_dv_target *item = &pipeline->targets[target];

    color_formats[target] = item->format == 0 ? 0u : noema_dv_formats[item->format].vk;
    attachments[target].colorWriteMask = item->format == 0 ? 0u : item->write_mask;
    attachments[target].blendEnable = item->blend_enable != 0 ? NOEMA_DV_TRUE : 0u;
    attachments[target].srcColorBlendFactor = noema_dv_blend_factors[item->color_src];
    attachments[target].dstColorBlendFactor = noema_dv_blend_factors[item->color_dst];
    attachments[target].colorBlendOp = item->color_op;
    attachments[target].srcAlphaBlendFactor = noema_dv_blend_factors[item->alpha_src];
    attachments[target].dstAlphaBlendFactor = noema_dv_blend_factors[item->alpha_dst];
    attachments[target].alphaBlendOp = item->alpha_op;
  }
  memset(&blend, 0, sizeof blend);
  blend.sType = NOEMA_DV_ST_PIPELINE_COLOR_BLEND;
  blend.attachmentCount = pipeline->target_count;
  blend.pAttachments = attachments;
  memset(&dynamic, 0, sizeof dynamic);
  dynamic.sType = NOEMA_DV_ST_PIPELINE_DYNAMIC_STATE;
  dynamic.dynamicStateCount = 4;
  dynamic.pDynamicStates = dynamic_states;
  memset(&rendering, 0, sizeof rendering);
  rendering.sType = NOEMA_DV_ST_PIPELINE_RENDERING_CREATE_INFO;
  rendering.colorAttachmentCount = pipeline->target_count;
  rendering.pColorAttachmentFormats = color_formats;
  rendering.depthAttachmentFormat = pipeline->ds_present != 0 ? noema_dv_formats[pipeline->ds_format].vk : 0u;
  memset(&info, 0, sizeof info);
  info.sType = NOEMA_DV_ST_GRAPHICS_PIPELINE_CREATE_INFO;
  info.pNext = &rendering;
  info.stageCount = stage_count;
  info.pStages = stages;
  info.pVertexInputState = &vertex;
  info.pInputAssemblyState = &assembly;
  info.pViewportState = &viewport;
  info.pRasterizationState = &raster;
  info.pMultisampleState = &multisample;
  info.pDepthStencilState = &depth;
  info.pColorBlendState = &blend;
  info.pDynamicState = &dynamic;
  info.layout = s->layouts[pipeline->layout].vk;
  info.basePipelineIndex = -1;
  if (failed == 0) {
    result = VKD(CreateGraphicsPipelines, 0, 1, &info, NULL, &pipeline->vk);
  }
  for (slot = 0; slot < 2u; slot += 1) {
    if (modules[slot] != 0) {
      (void)VKD(DestroyShaderModule, modules[slot], NULL);
    }
  }
  if (failed != 0) {
    return 1;
  }
  return result != NOEMA_DV_SUCCESS ? noema_dv_vkfail(error, phase, result, pipeline->id) : 0;
}

static int noema_dv_create_compute(noema_dv_session *s, noema_dv_pipeline *pipeline, noema_dv_error *error,
                                   uint32_t phase)
{
  noema_dv_compute_pipeline_create_info info;
  noema_dv_h module = 0;
  int32_t result;

  if (noema_dv_make_module(s, pipeline->spv[0], &module, error, phase, pipeline->id) != 0) {
    return 1;
  }
  memset(&info, 0, sizeof info);
  info.sType = NOEMA_DV_ST_COMPUTE_PIPELINE_CREATE_INFO;
  info.stage.sType = NOEMA_DV_ST_PIPELINE_SHADER_STAGE;
  info.stage.stage = NOEMA_DV_SHADER_COMPUTE;
  info.stage.module = module;
  info.stage.pName = pipeline->entry[0];
  info.layout = s->layouts[pipeline->layout].vk;
  info.basePipelineIndex = -1;
  result = VKD(CreateComputePipelines, 0, 1, &info, NULL, &pipeline->vk);
  (void)VKD(DestroyShaderModule, module, NULL);
  return result != NOEMA_DV_SUCCESS ? noema_dv_vkfail(error, phase, result, pipeline->id) : 0;
}

/* One row of the pipeline table (see FxDevData.lean `Pipe`). */
/* The check that refused the last pipeline table, named for the log (which pipeline, which condition). */
static char noema_dv_why[320];
static void noema_dv_why_set(const char *what, uint64_t a, uint64_t b2)
{
  snprintf(noema_dv_why, sizeof noema_dv_why, "%s %llu %llu", what, (unsigned long long)a, (unsigned long long)b2);
}

static void noema_dv_read_pipeline(noema_dv_cur *c, noema_dv_pipeline *p)
{
  uint64_t length;
  uint64_t at;
  uint32_t bits;

  p->id = noema_dv_w32(c); p->kind = noema_dv_w32(c); p->layout = noema_dv_w32(c);
  length = noema_dv_count(c, 1);
  p->spv[0] = noema_dv_str(c, length);
  length = noema_dv_count(c, 1);
  p->spv[1] = noema_dv_str(c, length);
  p->topology = noema_dv_w32(c); p->strip_index_format = noema_dv_w32(c); p->front_face = noema_dv_w32(c);
  p->cull_mode = noema_dv_w32(c); p->unclipped_depth = noema_dv_w32(c); p->conservative = noema_dv_w32(c);
  p->ds_present = noema_dv_w32(c); p->depth_write = noema_dv_w32(c); p->depth_compare = noema_dv_w32(c);
  p->ds_format = noema_dv_w32(c);
  p->bias_constant = (int32_t)noema_dv_w32(c);
  bits = noema_dv_w32(c); memcpy(&p->bias_slope, &bits, sizeof bits);
  bits = noema_dv_w32(c); memcpy(&p->bias_clamp, &bits, sizeof bits);
  p->sample_count = noema_dv_w32(c); p->sample_mask = noema_dv_w(c); p->alpha_to_coverage = noema_dv_w32(c);
  p->vertex_buffer_count = noema_dv_w32(c);
  length = noema_dv_count(c, 9);
  if (length > NOEMA_DV_MAX_TARGETS) {
    c->bad = 2;
    return;
  }
  p->target_count = (uint32_t)length;
  for (at = 0; at < length && c->bad == 0; at += 1) {
    noema_dv_target *t = &p->targets[at];

    t->format = noema_dv_w32(c); t->write_mask = noema_dv_w32(c); t->blend_enable = noema_dv_w32(c);
    t->color_src = noema_dv_w32(c); t->color_dst = noema_dv_w32(c); t->color_op = noema_dv_w32(c);
    t->alpha_src = noema_dv_w32(c); t->alpha_dst = noema_dv_w32(c); t->alpha_op = noema_dv_w32(c);
  }
}

/* What a pipeline row names that the machine indexes tables with. */
static int noema_dv_pipeline_sound(const noema_dv_session *s, const noema_dv_pipeline *p)
{
  uint32_t target;

  if (p->kind > 1u) { noema_dv_why_set("pipeline kind out of range: id kind", p->id, p->kind); return 0; }
  if (p->layout >= s->layout_count) { noema_dv_why_set("pipeline layout index out of range: id layout", p->id, p->layout); return 0; }
  if (p->spv[0] == NULL || p->spv[0][0] == '\0') { noema_dv_why_set("pipeline has no first module name: id", p->id, 0); return 0; }
  if (p->entry[0] == NULL || p->entry[0][0] == '\0') { noema_dv_why_set("pipeline has no first entry name: id", p->id, 0); return 0; }
  if (p->kind == 1u && p->spv[1] != NULL && p->spv[1][0] != '\0' && (p->entry[1] == NULL || p->entry[1][0] == '\0')) {
    noema_dv_why_set("pipeline second stage has no entry name: id", p->id, 0);
    return 0;
  }
  if (p->kind == 1u) {
    if (p->ds_present != 0 && noema_dv_format_of(p->ds_format) == NULL) {
      noema_dv_why_set("pipeline depth format unknown: id format", p->id, p->ds_format);
      return 0;
    }
    for (target = 0; target < p->target_count; target += 1) {
      const noema_dv_target *t = &p->targets[target];

      if (t->format > 12u || t->color_src > 12u || t->color_dst > 12u || t->alpha_src > 12u || t->alpha_dst > 12u) {
        noema_dv_why_set("pipeline target field out of range: id target", p->id, target);
        return 0;
      }
    }
  }
  return 1;
}

/*
 * args: image(Pipe[]) entries[]. `entries` carries, for each pipeline in table order and for each of its stage slots
 * (one for a compute pipeline, two otherwise), the entry-point name of that stage's module: a length then that many
 * bytes, one per word (length 0 for a stage with no module). Noema scans the SPIR-V; C reads the files by name.
 */
static int noema_dv_op_create_pipelines(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase,
                                        uint32_t op_index)
{
  uint64_t np, at, slot;
  noema_dv_pipeline *pipelines;
  uint32_t index;
  uint32_t set;
  uint32_t entry;

  if (s->have_pipelines != 0 || s->have_bgls == 0) {
    noema_dv_why_set("pipelines op in the wrong state: have_pipelines have_bgls", (uint64_t)s->have_pipelines, (uint64_t)s->have_bgls);
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, op_index);
  }
  np = noema_dv_count(c, 20);
  pipelines = (noema_dv_pipeline *)calloc((size_t)noema_dv_max1((uint32_t)np), sizeof *pipelines);
  for (at = 0; at < np && c->bad == 0 && pipelines != NULL; at += 1) {
    noema_dv_read_pipeline(c, &pipelines[at]);
  }
  for (at = 0; at < np && c->bad == 0 && pipelines != NULL; at += 1) {
    for (slot = 0; slot < (pipelines[at].kind == 0 ? 1u : 2u) && c->bad == 0; slot += 1) {
      uint64_t length = noema_dv_count(c, 1);

      pipelines[at].entry[slot] = noema_dv_str(c, length);
    }
  }
  if (pipelines == NULL || c->bad != 0) {
    uint32_t reason = c->bad == 2 ? NOEMA_DV_R_UNSUPPORTED_FEATURE
                                  : (pipelines == NULL ? NOEMA_DV_R_OUT_OF_MEMORY : NOEMA_DV_R_BAD_STATE);

    noema_dv_why_set(c->bad != 0 ? "pipeline table unreadable: words read, words in op" : "pipeline table allocation failed", c->at, c->n);

    for (at = 0; pipelines != NULL && at < np; at += 1) {
      free(pipelines[at].spv[0]); free(pipelines[at].spv[1]);
      free(pipelines[at].entry[0]); free(pipelines[at].entry[1]);
    }
    free(pipelines);
    return noema_dv_refuse(error, phase, reason, op_index);
  }
  s->pipelines = pipelines;
  s->pipeline_count = (uint32_t)np;
  s->have_pipelines = 1;
  for (index = 0; index < s->pipeline_count; index += 1) {
    if (noema_dv_pipeline_sound(s, &pipelines[index]) == 0) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, pipelines[index].id);
    }
  }
  /* A layout's push-constant stages are those of its entries plus those of every pipeline that uses it. */
  for (index = 0; index < s->layout_count; index += 1) {
    for (set = 0; set < s->layouts[index].set_count; set += 1) {
      const noema_dv_bgl *bgl = &s->bgls[s->layouts[index].bgl[set]];

      for (entry = 0; entry < bgl->entry_count; entry += 1) {
        s->layouts[index].stages |= noema_dv_stage_flags_of(bgl->entries[entry].visibility);
      }
    }
  }
  for (index = 0; index < s->pipeline_count; index += 1) {
    const noema_dv_pipeline *pipeline = &pipelines[index];

    s->layouts[pipeline->layout].stages |= noema_dv_stage_flag(pipeline, 0);
    s->layouts[pipeline->layout].stages |= pipeline->kind == 1u ? NOEMA_DV_SHADER_FRAGMENT : 0u;
  }
  for (index = 0; index < s->layout_count; index += 1) {
    noema_dv_playout *layout = &s->layouts[index];
    noema_dv_h sets[NOEMA_DV_MAX_SETS];
    noema_dv_push_range range;
    noema_dv_pipeline_layout_create_info info;
    int32_t result;

    for (set = 0; set < layout->set_count; set += 1) {
      sets[set] = s->bgls[layout->bgl[set]].vk;
    }
    range.stageFlags = layout->stages;
    range.offset = 0;
    range.size = layout->immediate_size;
    memset(&info, 0, sizeof info);
    info.sType = NOEMA_DV_ST_PIPELINE_LAYOUT_CREATE_INFO;
    info.setLayoutCount = layout->set_count;
    info.pSetLayouts = sets;
    info.pushConstantRangeCount = layout->immediate_size > 0 ? 1u : 0u;
    info.pPushConstantRanges = &range;
    result = VKD(CreatePipelineLayout, &info, NULL, &layout->vk);
    if (result != NOEMA_DV_SUCCESS) {
      layout->vk = 0;
      return noema_dv_vkfail(error, phase, result, layout->id);
    }
  }
  s->have_layouts = 1;
  for (index = 0; index < s->pipeline_count; index += 1) {
    noema_dv_pipeline *pipeline = &pipelines[index];
    int failed = pipeline->kind == 0 ? noema_dv_create_compute(s, pipeline, error, phase)
                                     : noema_dv_create_graphics(s, pipeline, error, phase);

    if (failed != 0) {
      return 1;
    }
  }
  return 0;
}

/* ------------------------------------------------------------------------ */
/* CREATE_GROUPS (13)                                                         */
/* ------------------------------------------------------------------------ */

typedef struct {
  uint32_t id; uint64_t offset, size;
  uint32_t format, dimension, aspect, base_mip, mip_count, base_layer, layer_count;
} noema_dv_pg_el;

typedef struct { uint32_t binding, kind, count; noema_dv_pg_el *els; } noema_dv_pg_entry;

typedef struct { uint32_t id, bgl_id, count; noema_dv_pg_entry *entries; } noema_dv_pg;

static void noema_dv_pg_free(noema_dv_pg *groups, uint64_t count)
{
  uint64_t group;
  uint32_t entry;

  for (group = 0; groups != NULL && group < count; group += 1) {
    for (entry = 0; groups[group].entries != NULL && entry < groups[group].count; entry += 1) {
      free(groups[group].entries[entry].els);
    }
    free(groups[group].entries);
  }
  free(groups);
}

static const noema_dv_bgl_entry *noema_dv_bgl_entry_of(const noema_dv_bgl *bgl, uint32_t binding)
{
  uint32_t at;

  for (at = 0; at < bgl->entry_count; at += 1) {
    if (bgl->entries[at].binding == binding) {
      return &bgl->entries[at];
    }
  }
  return NULL;
}

/* One entry of a bind group as a descriptor write. `storage` is released by the caller after the update. */
static int noema_dv_group_write(noema_dv_session *s, const noema_dv_group *group, const noema_dv_pg *source,
                                const noema_dv_pg_entry *entry, const noema_dv_bgl_entry *layout,
                                noema_dv_write_descriptor_set *write, void **storage, noema_dv_error *error,
                                uint32_t phase)
{
  uint32_t count = entry->count;
  uint32_t at;

  if (count == 0 || count > noema_dv_max1(layout->array_count)) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_LAYOUT_MISMATCH, source->id);
  }
  memset(write, 0, sizeof *write);
  write->sType = NOEMA_DV_ST_WRITE_DESCRIPTOR_SET;
  write->dstSet = group->vk;
  write->dstBinding = layout->rank;
  write->descriptorCount = count;
  write->descriptorType = noema_dv_descriptor_type_of(layout);
  if (layout->kind <= 2u) {
    noema_dv_descriptor_buffer_info *infos = (noema_dv_descriptor_buffer_info *)calloc(count, sizeof *infos);
    const noema_dv_pg_el *element = &entry->els[0];
    const noema_dv_buffer *buffer = noema_dv_buffer_of(s, element->id);

    *storage = infos;
    if (infos == NULL) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_OUT_OF_MEMORY, source->id);
    }
    if (buffer == NULL) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_UNKNOWN_RESOURCE, element->id);
    }
    if (element->size == 0 || element->offset > buffer->size || element->size > buffer->size - element->offset) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_RANGE_OUT_OF_BOUNDS, element->id);
    }
    infos[0].buffer = buffer->vk;
    infos[0].offset = element->offset;
    infos[0].range = element->size;
    write->pBufferInfo = infos;
    return 0;
  }
  {
    noema_dv_descriptor_image_info *infos = (noema_dv_descriptor_image_info *)calloc(count, sizeof *infos);

    *storage = infos;
    if (infos == NULL) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_OUT_OF_MEMORY, source->id);
    }
    for (at = 0; at < count; at += 1) {
      const noema_dv_pg_el *element = &entry->els[at];

      if (layout->kind == 5u) {
        if (element->id == 0 || element->id > s->sampler_count) {
          return noema_dv_refuse(error, phase, NOEMA_DV_R_UNKNOWN_RESOURCE, element->id);
        }
        infos[at].sampler = s->samplers[element->id - 1u].vk;
      } else {
        noema_dv_view_key key;

        if (noema_dv_texture_of(s, element->id) == NULL) {
          return noema_dv_refuse(error, phase, NOEMA_DV_R_UNKNOWN_RESOURCE, element->id);
        }
        key.texture = s->res[element->id].index;
        key.format = element->format;
        key.dimension = element->dimension;
        key.aspect = element->aspect;
        key.base_mip = element->base_mip;
        key.mip_count = element->mip_count;
        key.base_layer = element->base_layer;
        key.layer_count = element->layer_count;
        if (noema_dv_view_get(s, &key, &infos[at].imageView, error, phase, element->id) != 0) {
          return 1;
        }
        infos[at].imageLayout = NOEMA_DV_LAYOUT_GENERAL;
      }
    }
    write->pImageInfo = infos;
  }
  return 0;
}

/* args: image(Pg[]): id bglId entries(binding kind elements(id offset size format dimension aspect baseMip mipCount
 * baseLayer layerCount)). `bglId` is the 1-based id of the descriptor set layout. */
static int noema_dv_op_create_groups(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase,
                                     uint32_t op_index)
{
  uint64_t ng, at, entry, element;
  noema_dv_pg *sources;
  uint32_t totals[10];
  noema_dv_pool_size sizes[10];
  uint32_t size_count = 0;
  noema_dv_descriptor_pool_create_info pool;
  uint32_t index;
  int32_t result;
  int status = 0;

  if (s->have_groups != 0 || s->have_bgls == 0 || s->have_resources == 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, op_index);
  }
  ng = noema_dv_count(c, 3);
  sources = (noema_dv_pg *)calloc((size_t)noema_dv_max1((uint32_t)ng), sizeof *sources);
  for (at = 0; at < ng && c->bad == 0 && sources != NULL; at += 1) {
    noema_dv_pg *g = &sources[at];
    uint64_t ne;

    g->id = noema_dv_w32(c);
    g->bgl_id = noema_dv_w32(c);
    ne = noema_dv_count(c, 3);
    g->entries = (noema_dv_pg_entry *)calloc((size_t)noema_dv_max1((uint32_t)ne), sizeof *g->entries);
    if (g->entries == NULL) {
      c->bad = 1;
      break;
    }
    g->count = (uint32_t)ne;
    for (entry = 0; entry < ne && c->bad == 0; entry += 1) {
      noema_dv_pg_entry *e = &g->entries[entry];
      uint64_t nel;

      e->binding = noema_dv_w32(c);
      e->kind = noema_dv_w32(c);
      nel = noema_dv_count(c, 10);
      e->els = (noema_dv_pg_el *)calloc((size_t)noema_dv_max1((uint32_t)nel), sizeof *e->els);
      if (e->els == NULL) {
        c->bad = 1;
        break;
      }
      e->count = (uint32_t)nel;
      for (element = 0; element < nel && c->bad == 0; element += 1) {
        noema_dv_pg_el *el = &e->els[element];

        el->id = noema_dv_w32(c); el->offset = noema_dv_w(c); el->size = noema_dv_w(c);
        el->format = noema_dv_w32(c); el->dimension = noema_dv_w32(c); el->aspect = noema_dv_w32(c);
        el->base_mip = noema_dv_w32(c); el->mip_count = noema_dv_w32(c); el->base_layer = noema_dv_w32(c);
        el->layer_count = noema_dv_w32(c);
      }
    }
  }
  if (sources == NULL || c->bad != 0) {
    noema_dv_pg_free(sources, ng);
    return noema_dv_refuse(error, phase, sources == NULL ? NOEMA_DV_R_OUT_OF_MEMORY : NOEMA_DV_R_BAD_STATE, op_index);
  }
  s->groups = (noema_dv_group *)calloc((size_t)noema_dv_max1((uint32_t)ng), sizeof *s->groups);
  if (s->groups == NULL) {
    noema_dv_pg_free(sources, ng);
    return noema_dv_refuse(error, phase, NOEMA_DV_R_OUT_OF_MEMORY, op_index);
  }
  s->group_count = (uint32_t)ng;
  s->have_groups = 1;
  memset(totals, 0, sizeof totals);
  for (index = 0; index < s->group_count; index += 1) {
    const noema_dv_bgl *bgl;
    uint32_t at_entry;

    if (sources[index].bgl_id == 0 || sources[index].bgl_id > s->bgl_count) {
      noema_dv_pg_free(sources, ng);
      return noema_dv_refuse(error, phase, NOEMA_DV_R_LAYOUT_MISMATCH, sources[index].id);
    }
    bgl = &s->bgls[sources[index].bgl_id - 1u];
    for (at_entry = 0; at_entry < bgl->entry_count; at_entry += 1) {
      totals[noema_dv_descriptor_type_of(&bgl->entries[at_entry])] += noema_dv_max1(bgl->entries[at_entry].array_count);
    }
  }
  for (index = 0; index < 10u; index += 1) {
    if (totals[index] > 0) {
      sizes[size_count].type = index;
      sizes[size_count].descriptorCount = totals[index];
      size_count += 1;
    }
  }
  if (s->group_count == 0) {
    noema_dv_pg_free(sources, ng);
    return 0;
  }
  memset(&pool, 0, sizeof pool);
  pool.sType = NOEMA_DV_ST_DESCRIPTOR_POOL_CREATE_INFO;
  pool.maxSets = s->group_count;
  pool.poolSizeCount = size_count;
  pool.pPoolSizes = sizes;
  result = VKD(CreateDescriptorPool, &pool, NULL, &s->descriptor_pool);
  if (result != NOEMA_DV_SUCCESS) {
    noema_dv_pg_free(sources, ng);
    return noema_dv_vkfail(error, phase, result, op_index);
  }
  for (index = 0; index < s->group_count && status == 0; index += 1) {
    const noema_dv_pg *source = &sources[index];
    noema_dv_group *group = &s->groups[index];
    const noema_dv_bgl *bgl = &s->bgls[source->bgl_id - 1u];
    noema_dv_descriptor_set_allocate_info allocate;
    noema_dv_write_descriptor_set *writes;
    void **storage;
    uint32_t each;

    group->id = source->id;
    group->bgl = source->bgl_id - 1u;
    writes = (noema_dv_write_descriptor_set *)calloc(noema_dv_max1(source->count), sizeof *writes);
    storage = (void **)calloc(noema_dv_max1(source->count), sizeof *storage);
    if (writes == NULL || storage == NULL) {
      free(writes);
      free(storage);
      status = noema_dv_refuse(error, phase, NOEMA_DV_R_OUT_OF_MEMORY, source->id);
      break;
    }
    memset(&allocate, 0, sizeof allocate);
    allocate.sType = NOEMA_DV_ST_DESCRIPTOR_SET_ALLOCATE_INFO;
    allocate.descriptorPool = s->descriptor_pool;
    allocate.descriptorSetCount = 1;
    allocate.pSetLayouts = &bgl->vk;
    result = VKD(AllocateDescriptorSets, &allocate, &group->vk);
    if (result != NOEMA_DV_SUCCESS) {
      status = noema_dv_vkfail(error, phase, result, source->id);
    }
    for (each = 0; status == 0 && each < source->count; each += 1) {
      const noema_dv_bgl_entry *layout = noema_dv_bgl_entry_of(bgl, source->entries[each].binding);

      status = layout == NULL ? noema_dv_refuse(error, phase, NOEMA_DV_R_LAYOUT_MISMATCH, source->id)
                              : noema_dv_group_write(s, group, source, &source->entries[each], layout, &writes[each],
                                                     &storage[each], error, phase);
    }
    if (status == 0 && source->count > 0) {
      (void)VKD(UpdateDescriptorSets, source->count, writes, 0, NULL);
    }
    for (each = 0; each < source->count; each += 1) {
      free(storage[each]);
    }
    free(writes);
    free(storage);
  }
  noema_dv_pg_free(sources, ng);
  return status;
}

/* ------------------------------------------------------------------------ */
/* Host writes (20, 21) and FLUSH_WRITES (5)                                  */
/* ------------------------------------------------------------------------ */

/* Bytes a texel copy uses in a buffer laid out with `bpr` and `rpi` (0 = tight); 1 when they do not fit 64 bits. */
static int noema_dv_span_checked(uint32_t bpr, uint32_t rpi, const uint32_t size[3], uint32_t bytes, uint64_t *span)
{
  uint64_t row_bytes = (uint64_t)size[0] * bytes;
  uint64_t row_stride = bpr != 0 ? bpr : row_bytes;
  uint64_t image_rows = rpi != 0 ? rpi : size[1];
  uint64_t rows;
  uint64_t product;

  if (__builtin_mul_overflow((uint64_t)(size[2] - 1u), image_rows, &rows)
      || __builtin_add_overflow(rows, (uint64_t)(size[1] - 1u), &rows)
      || __builtin_mul_overflow(rows, row_stride, &product)
      || __builtin_add_overflow(product, row_bytes, span)) {
    return 1;
  }
  return 0;
}

/*
 * One texel copy into a texture, staged from `memory` (host) or from `file` at `file_offset`: the rows are packed
 * tight in the staging area and one copy is recorded. `available` is how many bytes the source holds; a layout that
 * uses more is refused (the host memory is never read past it). The staging area must have room for the span.
 */
static int noema_dv_texture_write(noema_dv_session *s, const noema_dv_texture *texture, uint32_t mip,
                                  const uint32_t origin[3], const uint32_t size[3], uint32_t bpr, uint32_t rpi,
                                  const uint8_t *memory, FILE *file, uint64_t file_offset, uint64_t available,
                                  noema_dv_error *error, uint32_t phase, uint32_t index)
{
  uint64_t span, row_bytes, row_stride, image_rows, at = 0;
  uint32_t plane, row;
  noema_dv_buffer_image_copy region;

  if (size[0] == 0 || size[1] == 0 || size[2] == 0) {
    return 0;
  }
  row_bytes = (uint64_t)size[0] * texture->bytes;
  row_stride = bpr != 0 ? bpr : row_bytes;
  image_rows = rpi != 0 ? rpi : size[1];
  if (row_stride < row_bytes || image_rows < size[1] || noema_dv_span_checked(bpr, rpi, size, texture->bytes, &span) != 0
      || span > available) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_RANGE_OUT_OF_BOUNDS, index);
  }
  if (noema_dv_stage(s, span, 0, &at, error, phase, index) != 0) {
    return 1;
  }
  if (memory != NULL) {
    uint64_t t0 = noema_dvc_us();
    memcpy(s->staging_ptr + at, memory, (size_t)span);
    noema_dv_us_stagecopy += noema_dvc_us() - t0;
    noema_dv_stagecopy_bytes += span;
  } else {
    uint64_t t0 = noema_dvc_us();
    int bad = noema_dv_read_at(file, file_offset, s->staging_ptr + at, span) != 0;
    noema_dv_us_readat += noema_dvc_us() - t0;
    noema_dv_readat_bytes += span;
    if (bad) return noema_dv_refuse(error, phase, NOEMA_DV_R_TRUNCATED_FILE, index);
  }
  /* Pack the rows tight, in place: a destination row never lies after its source row. */
  for (plane = 0; plane < size[2]; plane += 1) {
    for (row = 0; row < size[1]; row += 1) {
      uint64_t from = ((uint64_t)plane * image_rows + row) * row_stride;
      uint64_t to = ((uint64_t)plane * size[1] + row) * row_bytes;

      memmove(s->staging_ptr + at + to, s->staging_ptr + at + from, (size_t)row_bytes);
    }
  }
  noema_dv_region(texture, mip, origin, size, &region);
  region.bufferOffset = at;
  (void)VKC(CmdCopyBufferToImage, s->staging, texture->vk, NOEMA_DV_LAYOUT_GENERAL, 1, &region);
  return 0;
}

/* Ends a half-recorded command buffer so the next one starts clean. */
static void noema_dv_drop_open(noema_dv_session *s)
{
  if (s->open != 0) {
    (void)noema_vkEndCommandBuffer(s->cache, s->command);
    s->open = 0;
  }
  s->write_pending = 0;
}

/* FLUSH_WRITES: submits the host writes the open buffer holds (`nyn_dv_flush_writes`). */
static int noema_dv_op_flush_writes(noema_dv_session *s, noema_dv_error *error, uint32_t phase, uint32_t op_index)
{
  if (s->write_pending == 0) {
    return 0;
  }
  s->write_pending = 0;
  return noema_dv_cb_submit(s, error, phase, op_index);
}

/* args: buffer offset address length (`nyn_dv_write_bytes`): the copy is recorded and the buffer is left open. */
static int noema_dv_op_write_host(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase,
                                  uint32_t op_index)
{
  uint64_t id = noema_dv_w(c);
  uint64_t offset = noema_dv_w(c);
  uint64_t address = noema_dv_w(c);
  uint64_t length = noema_dv_w(c);
  const noema_dv_buffer *buffer = noema_dv_buffer_of(s, id);
  const uint8_t *data = (const uint8_t *)(uintptr_t)address;
  uint64_t done = 0;
  int failed;

  if (c->bad != 0 || buffer == NULL || (length > 0 && address == 0)) {
    snprintf(noema_dv_why, sizeof noema_dv_why, "write_host %s: id %llu offset %llu address %llx length %llu (words read %llu of %llu, buffer table %u, resources %u)",
             c->bad != 0 ? "plan words ran out" : (buffer == NULL ? "no buffer with that resource id" : "length without an address"),
             (unsigned long long)id, (unsigned long long)offset, (unsigned long long)address, (unsigned long long)length,
             (unsigned long long)c->at, (unsigned long long)c->n, (unsigned)s->buffer_count, (unsigned)s->res_count);
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, (uint32_t)id);
  }
  if (noema_dv_fits(offset, length, buffer->size) == 0) {
    snprintf(noema_dv_why, sizeof noema_dv_why, "write_host range: id %llu offset %llu length %llu buffer size %llu",
             (unsigned long long)id, (unsigned long long)offset, (unsigned long long)length, (unsigned long long)buffer->size);
    return noema_dv_refuse(error, phase, NOEMA_DV_R_RANGE_OUT_OF_BOUNDS, (uint32_t)id);
  }
  if (length == 0) {
    return 0;
  }
  (void)op_index;
  failed = s->write_pending != 0 ? 0 : noema_dv_cb_begin(s, error, phase, (uint32_t)id);
  while (failed == 0 && done < length) {
    uint64_t chunk = length - done < s->staging_capacity ? length - done : s->staging_capacity;
    uint64_t at = 0;
    noema_dv_buffer_copy region;

    failed = noema_dv_stage(s, chunk, 1, &at, error, phase, (uint32_t)id);
    if (failed == 0) {
      {
        uint64_t t0 = noema_dvc_us();
        memcpy(s->staging_ptr + at, data + done, (size_t)chunk);
        noema_dv_us_stagecopy += noema_dvc_us() - t0;
        noema_dv_stagecopy_bytes += chunk;
      }
      region.srcOffset = at;
      region.dstOffset = offset + done;
      region.size = chunk;
      (void)VKC(CmdCopyBuffer, s->staging, buffer->vk, 1, &region);
      noema_dv_barrier(s, NULL, 0); /* a later copy of the same batch may overlap this one */
      done += chunk;
    }
  }
  if (failed != 0) {
    noema_dv_drop_open(s);
    return 1;
  }
  s->write_pending = 1;
  return 0;
}

/* args: texture mip ox oy oz sx sy sz bpr rpi address length (`nyn_dv_write_texture_owned`): recorded, submitted
 * and waited for. */
static int noema_dv_op_write_texture_host(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error,
                                          uint32_t phase, uint32_t op_index)
{
  uint64_t id = noema_dv_w(c);
  uint32_t mip = noema_dv_w32(c);
  uint32_t origin[3];
  uint32_t size[3];
  uint32_t bpr, rpi;
  uint64_t address, length, span = 0;
  const noema_dv_texture *texture = noema_dv_texture_of(s, id);

  origin[0] = noema_dv_w32(c); origin[1] = noema_dv_w32(c); origin[2] = noema_dv_w32(c);
  size[0] = noema_dv_w32(c); size[1] = noema_dv_w32(c); size[2] = noema_dv_w32(c);
  bpr = noema_dv_w32(c);
  rpi = noema_dv_w32(c);
  address = noema_dv_w(c);
  length = noema_dv_w(c);
  if (c->bad != 0 || texture == NULL || (length > 0 && address == 0)) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, (uint32_t)id);
  }
  (void)op_index;
  if (noema_dv_settle(s, error, phase, (uint32_t)id) != 0) {
    return 1;
  }
  if (size[0] != 0 && size[1] != 0 && size[2] != 0) {
    if (noema_dv_span_checked(bpr, rpi, size, texture->bytes, &span) != 0 || span > length) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_RANGE_OUT_OF_BOUNDS, (uint32_t)id);
    }
    if (span > s->staging_capacity && noema_dv_staging_ensure(s, span, error, phase, (uint32_t)id) != 0) {
      return 1;
    }
  }
  if (noema_dv_cb_begin(s, error, phase, (uint32_t)id) != 0) {
    return 1;
  }
  if (noema_dv_texture_write(s, texture, mip, origin, size, bpr, rpi, (const uint8_t *)(uintptr_t)address, NULL, 0,
                             length, error, phase, (uint32_t)id) != 0) {
    noema_dv_drop_open(s);
    return 1;
  }
  return noema_dv_cb_submit(s, error, phase, (uint32_t)id);
}

/* ------------------------------------------------------------------------ */
/* Submit windows (30, 31, 32)                                                */
/* ------------------------------------------------------------------------ */

static uint64_t noema_dv_gpu_total; /* the GPU time of the windows of the plan being run */

/* args: stagingBytes. Staging ensured, the command buffer begun (it opens with the full barrier), the first stamp. */
/* Every 100 windows the log gets one line with the process's memory, so a growth shows in the next run. */
typedef struct {
  uint32_t cb; uint32_t page_faults; size_t peak_working_set, working_set, quota_peak_paged, quota_paged,
    quota_peak_nonpaged, quota_nonpaged, pagefile, peak_pagefile;
} noema_dv_pmc;
static uint64_t noema_dv_readbacks, noema_dv_readback_bytes, noema_dv_windows_seen;
uint64_t noema_dv_bytes_in, noema_dv_us_files, noema_dv_us_lean, noema_dv_us_machine, noema_dv_plan_words, noema_dv_steps;
void noema_fxc_log(void);
static void noema_dv_process_times(void)
{
  typedef int (__stdcall *fn_t)(void *, void *, void *, void *, void *);
  static fn_t fn;
  static int looked;
  uint64_t c, e, k, u;
  if (!looked) {
    void *module = (void *)GetModuleHandleA("kernel32.dll");
    looked = 1;
    fn = module == NULL ? NULL : (fn_t)(void *)GetProcAddress((HMODULE)module, "GetProcessTimes");
  }
  if (fn != NULL && fn(GetCurrentProcess(), &c, &e, &k, &u) != 0) {
    noema_dv_log(" process: user %llu us, kernel %llu us\n", u / 10, k / 10, 0, 0);
  }
}
static void noema_dv_memory_line(const noema_dv_session *s, uint64_t windows)
{
  typedef int (__stdcall *noema_dv_pmc_fn)(void *process, noema_dv_pmc *counters, uint32_t size);
  static noema_dv_pmc_fn fn;
  static int looked;
  noema_dv_pmc counters;
  if (!looked) {
    void *module = (void *)GetModuleHandleA("kernel32.dll");
    looked = 1;
    fn = module == NULL ? NULL : (noema_dv_pmc_fn)(void *)GetProcAddress((HMODULE)module, "K32GetProcessMemoryInfo");
  }
  memset(&counters, 0, sizeof counters);
  counters.cb = (uint32_t)sizeof counters;
  if (fn != NULL && fn(GetCurrentProcess(), &counters, (uint32_t)sizeof counters) != 0) {
    noema_dv_log("memory after %llu windows: working set %llu private %llu peak working set %llu", windows,
                 (uint64_t)counters.working_set, (uint64_t)counters.pagefile, (uint64_t)counters.peak_working_set);
  } else {
    noema_dv_log("memory after %llu windows: unavailable", windows, 0, 0, 0);
  }
  noema_dv_log(" staging capacity %llu views %llu readbacks %llu readback bytes %llu\n", s == NULL ? 0 : s->staging_capacity,
               s == NULL ? 0 : (uint64_t)s->view_count, noema_dv_readbacks, noema_dv_readback_bytes);
  noema_dv_log(" time: files %llu us for %llu bytes;",noema_dv_us_files, noema_dv_bytes_in, 0, 0);
  noema_dv_log(" lean %llu us, machine %llu us, plan words %llu, lean calls %llu\n", noema_dv_us_lean, noema_dv_us_machine, noema_dv_plan_words, noema_dv_steps);
  {
    uint64_t wall = noema_dv_first_us == 0 ? 0 : noema_dvc_us() - noema_dv_first_us;
    uint64_t cmd = noema_dv_us_command;
    noema_dv_log(" whole: wall %llu us since the first command, in commands %llu us, between commands %llu us, commands %llu\n", wall, cmd, wall > cmd ? wall - cmd : 0, noema_dv_commands);
    noema_dv_log(" glue: marshalling %llu us for %llu bytes (arrays to and from bytes, plan words)\n", noema_dv_us_marshal, noema_dv_marshal_bytes, 0, 0);
    noema_dv_log(" machine: fence waits %llu us over %llu waits, submits %llu us, staging copies %llu us", noema_dv_us_fence, noema_dv_fences, noema_dv_us_submit, noema_dv_us_stagecopy);
    noema_dv_log(" for %llu bytes, file reads %llu us for %llu bytes\n", noema_dv_stagecopy_bytes, noema_dv_us_readat, noema_dv_readat_bytes, 0);
  }
  noema_dv_log(" gc: mark %llu us over %llu bytes scanned, sweep %llu us over %llu slots,", st_mark_us, st_mark_bytes, st_sweep_us, st_sweep_slots);
  noema_dv_log(" allocated %llu bytes\n", st_alloc_bytes, 0, 0, 0);
  noema_dv_log(" copies: %llu bytes in %llu array/bytes copies, %llu array re-rootings over %llu steps\n", st_cp_bytes, st_cp_n, st_reroots, st_reroot_steps);
  noema_fxc_log();
  noema_dv_process_times();
  noema_dv_log(" collector: footprint %llu live after the last collection %llu, collections %llu, deepest stack met %llu\n", (uint64_t)gc_footprint(), (uint64_t)gc_live, (uint64_t)st_ncoll, (uint64_t)st_peak_stack);
}

static int noema_dv_op_window_begin(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase,
                                    uint32_t op_index)
{
  uint64_t bytes = noema_dv_w(c);

  if (c->bad != 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, op_index);
  }
  if (noema_dv_settle(s, error, phase, op_index) != 0
      || noema_dv_staging_ensure(s, bytes, error, phase, op_index) != 0
      || noema_dv_cb_begin(s, error, phase, op_index) != 0) {
    return 1;
  }
  s->window_timed = 0;
  {
    noema_dv_windows_seen += 1;
    if (noema_dv_windows_seen % 100u == 1u) noema_dv_memory_line(s, noema_dv_windows_seen);
  }
  if (s->query_pool != 0) {
    (void)VKC(CmdResetQueryPool, s->query_pool, 0, 2);
    (void)VKC(CmdWriteTimestamp, NOEMA_DV_STAGE_TOP_OF_PIPE, s->query_pool, 0);
    s->window_timed = 1;
  }
  return 0;
}

/* The last stamp, then submit and wait; the window's GPU span is added to the plan's. */
static int noema_dv_op_window_end(noema_dv_session *s, noema_dv_error *error, uint32_t phase, uint32_t op_index)
{
  int timed = s->window_timed;

  if (s->open == 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, op_index);
  }
  if (timed != 0) {
    (void)VKC(CmdWriteTimestamp, NOEMA_DV_STAGE_BOTTOM_OF_PIPE, s->query_pool, 1);
  }
  s->window_timed = 0;
  if (noema_dv_cb_submit(s, error, phase, op_index) != 0) {
    return 1;
  }
  if (timed != 0) {
    uint64_t stamps[2];
    uint64_t mask = s->timestamp_bits >= 64u ? ~0ull : ((1ull << s->timestamp_bits) - 1u);

    if (VKD(GetQueryPoolResults, s->query_pool, 0, 2, sizeof stamps, stamps, 8,
            NOEMA_DV_QUERY_RESULT_64 | NOEMA_DV_QUERY_RESULT_WAIT) == NOEMA_DV_SUCCESS) {
      noema_dv_gpu_total += (uint64_t)((double)((stamps[1] - stamps[0]) & mask) * s->timestamp_period);
    } /* a failed read leaves the span out: the plan itself succeeded */
  }
  return 0;
}

/* args: renderingOpen (`nyn_dv_abort`): closes a half-recorded command buffer so the next one starts clean. */
static int noema_dv_op_window_abort(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase,
                                    uint32_t op_index)
{
  uint64_t rendering = noema_dv_w(c);

  if (c->bad != 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, op_index);
  }
  if (s->open != 0 && rendering != 0) {
    (void)noema_vkCmdEndRendering(s->cache, s->command);
  }
  noema_dv_drop_open(s);
  s->window_timed = 0;
  return 0;
}

/* ------------------------------------------------------------------------ */
/* Recorded work (40 to 57): only the Vulkan calls and the handles            */
/* ------------------------------------------------------------------------ */

#define NOEMA_DV_LAYOUT_COLOR_ATTACHMENT 2u
#define NOEMA_DV_LAYOUT_DEPTH_ATTACHMENT 1000241000u
#define NOEMA_DV_LAYOUT_DEPTH_READ_ONLY 1000241001u

/* A table index out of range is a bug of the caller. */
#define NOEMA_DV_BAD(id) noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, (uint32_t)(id))

/* args: buffer offset blobOffset size: a staged copy from the blobs file. */
static int noema_dv_op_r_write_blob(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase,
                                    uint32_t op_index)
{
  uint64_t id = noema_dv_w(c);
  uint64_t offset = noema_dv_w(c);
  uint64_t blob_offset = noema_dv_w(c);
  uint64_t size = noema_dv_w(c);
  const noema_dv_buffer *buffer = noema_dv_buffer_of(s, id);
  uint64_t at = 0;
  noema_dv_buffer_copy region;

  if (c->bad != 0 || buffer == NULL || s->open == 0 || s->blobs == NULL) {
    return NOEMA_DV_BAD(id);
  }
  if (noema_dv_fits(offset, size, buffer->size) == 0 || blob_offset > s->blob_size || size > s->blob_size - blob_offset) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_RANGE_OUT_OF_BOUNDS, op_index);
  }
  if (size == 0) {
    return 0;
  }
  if (noema_dv_stage(s, size, 0, &at, error, phase, op_index) != 0) {
    return 1;
  }
  if (noema_dv_read_at(s->blobs, blob_offset, s->staging_ptr + at, size) != 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_TRUNCATED_FILE, op_index);
  }
  region.srcOffset = at;
  region.dstOffset = offset;
  region.size = size;
  (void)VKC(CmdCopyBuffer, s->staging, buffer->vk, 1, &region);
  return 0;
}

/* args: texture mip ox oy oz sx sy sz aspect bpr rpi blobOffset span: the texel copy from the blobs file. */
static int noema_dv_op_r_write_texture(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase,
                                       uint32_t op_index)
{
  uint64_t id = noema_dv_w(c);
  uint32_t mip = noema_dv_w32(c);
  uint32_t origin[3];
  uint32_t size[3];
  uint32_t bpr, rpi;
  uint64_t blob_offset, span;
  const noema_dv_texture *texture = noema_dv_texture_of(s, id);

  origin[0] = noema_dv_w32(c); origin[1] = noema_dv_w32(c); origin[2] = noema_dv_w32(c);
  size[0] = noema_dv_w32(c); size[1] = noema_dv_w32(c); size[2] = noema_dv_w32(c);
  (void)noema_dv_w(c); /* aspect: the copy takes the texture's own */
  bpr = noema_dv_w32(c);
  rpi = noema_dv_w32(c);
  blob_offset = noema_dv_w(c);
  span = noema_dv_w(c);
  if (c->bad != 0 || texture == NULL || s->open == 0 || s->blobs == NULL) {
    return NOEMA_DV_BAD(id);
  }
  if (blob_offset > s->blob_size || span > s->blob_size - blob_offset) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_RANGE_OUT_OF_BOUNDS, op_index);
  }
  return noema_dv_texture_write(s, texture, mip, origin, size, bpr, rpi, NULL, s->blobs, blob_offset, span, error, phase,
                                op_index);
}

/* args: src dst srcOffset dstOffset size. */
static int noema_dv_op_r_copy_b2b(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t src = noema_dv_w(c);
  uint64_t dst = noema_dv_w(c);
  noema_dv_buffer_copy region;
  const noema_dv_buffer *source = noema_dv_buffer_of(s, src);
  const noema_dv_buffer *target = noema_dv_buffer_of(s, dst);

  region.srcOffset = noema_dv_w(c);
  region.dstOffset = noema_dv_w(c);
  region.size = noema_dv_w(c);
  if (c->bad != 0 || source == NULL || target == NULL || s->open == 0) {
    return NOEMA_DV_BAD(c->bad != 0 || source == NULL ? src : dst);
  }
  (void)VKC(CmdCopyBuffer, source->vk, target->vk, 1, &region);
  return 0;
}

/* args: toImage buffer texture offset bpr rpi mip ox oy oz sx sy sz aspect. */
static int noema_dv_op_r_copy_bt(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t to_image = noema_dv_w(c);
  uint64_t buffer_id = noema_dv_w(c);
  uint64_t texture_id = noema_dv_w(c);
  uint64_t offset = noema_dv_w(c);
  uint32_t bpr = noema_dv_w32(c);
  uint32_t rpi = noema_dv_w32(c);
  uint32_t mip = noema_dv_w32(c);
  uint32_t origin[3];
  uint32_t size[3];
  const noema_dv_buffer *buffer = noema_dv_buffer_of(s, buffer_id);
  const noema_dv_texture *texture = noema_dv_texture_of(s, texture_id);
  noema_dv_buffer_image_copy region;

  origin[0] = noema_dv_w32(c); origin[1] = noema_dv_w32(c); origin[2] = noema_dv_w32(c);
  size[0] = noema_dv_w32(c); size[1] = noema_dv_w32(c); size[2] = noema_dv_w32(c);
  (void)noema_dv_w(c); /* aspect */
  if (c->bad != 0 || buffer == NULL || texture == NULL || s->open == 0) {
    return NOEMA_DV_BAD(buffer == NULL ? buffer_id : texture_id);
  }
  noema_dv_region(texture, mip, origin, size, &region);
  region.bufferOffset = offset;
  region.bufferRowLength = bpr / texture->bytes;
  region.bufferImageHeight = rpi;
  if (to_image != 0) {
    (void)VKC(CmdCopyBufferToImage, buffer->vk, texture->vk, NOEMA_DV_LAYOUT_GENERAL, 1, &region);
  } else {
    (void)VKC(CmdCopyImageToBuffer, texture->vk, NOEMA_DV_LAYOUT_GENERAL, buffer->vk, 1, &region);
  }
  return 0;
}

/* args: src dst srcMip dstMip sox soy soz dox doy doz sx sy sz srcAspect dstAspect. */
static int noema_dv_op_r_copy_t2t(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t src = noema_dv_w(c);
  uint64_t dst = noema_dv_w(c);
  uint32_t src_mip = noema_dv_w32(c);
  uint32_t dst_mip = noema_dv_w32(c);
  uint32_t src_origin[3], dst_origin[3], size[3];
  const noema_dv_texture *source = noema_dv_texture_of(s, src);
  const noema_dv_texture *target = noema_dv_texture_of(s, dst);
  noema_dv_buffer_image_copy from;
  noema_dv_buffer_image_copy to;
  noema_dv_image_copy region;

  src_origin[0] = noema_dv_w32(c); src_origin[1] = noema_dv_w32(c); src_origin[2] = noema_dv_w32(c);
  dst_origin[0] = noema_dv_w32(c); dst_origin[1] = noema_dv_w32(c); dst_origin[2] = noema_dv_w32(c);
  size[0] = noema_dv_w32(c); size[1] = noema_dv_w32(c); size[2] = noema_dv_w32(c);
  (void)noema_dv_w(c); (void)noema_dv_w(c); /* srcAspect dstAspect */
  if (c->bad != 0 || source == NULL || target == NULL || s->open == 0) {
    return NOEMA_DV_BAD(source == NULL ? src : dst);
  }
  noema_dv_region(source, src_mip, src_origin, size, &from);
  noema_dv_region(target, dst_mip, dst_origin, size, &to);
  memset(&region, 0, sizeof region);
  region.srcSubresource = from.imageSubresource;
  region.srcOffset = from.imageOffset;
  region.dstSubresource = to.imageSubresource;
  region.dstOffset = to.imageOffset;
  region.extent = from.imageExtent;
  (void)VKC(CmdCopyImage, source->vk, NOEMA_DV_LAYOUT_GENERAL, target->vk, NOEMA_DV_LAYOUT_GENERAL, 1, &region);
  return 0;
}

/* args: buffer offset size. */
static int noema_dv_op_r_clear_buffer(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t id = noema_dv_w(c);
  uint64_t offset = noema_dv_w(c);
  uint64_t size = noema_dv_w(c);
  const noema_dv_buffer *buffer = noema_dv_buffer_of(s, id);

  if (c->bad != 0 || buffer == NULL || s->open == 0) {
    return NOEMA_DV_BAD(id);
  }
  (void)VKC(CmdFillBuffer, buffer->vk, offset, size, 0);
  return 0;
}

/* args: texture baseMip levels baseLayer layers. */
static int noema_dv_op_r_clear_texture(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t id = noema_dv_w(c);
  const noema_dv_texture *texture = noema_dv_texture_of(s, id);
  noema_dv_subresource_range range;

  memset(&range, 0, sizeof range);
  range.baseMipLevel = noema_dv_w32(c);
  range.levelCount = noema_dv_w32(c);
  range.baseArrayLayer = noema_dv_w32(c);
  range.layerCount = noema_dv_w32(c);
  if (c->bad != 0 || texture == NULL || s->open == 0) {
    return NOEMA_DV_BAD(id);
  }
  range.aspectMask = texture->aspect;
  if (texture->aspect == NOEMA_DV_ASPECT_DEPTH) {
    noema_dv_clear_depth_stencil zero = { 0.0f, 0 };

    (void)VKC(CmdClearDepthStencilImage, texture->vk, NOEMA_DV_LAYOUT_GENERAL, &zero, 1, &range);
  } else {
    noema_dv_clear_color zero;

    memset(&zero, 0, sizeof zero);
    (void)VKC(CmdClearColorImage, texture->vk, NOEMA_DV_LAYOUT_GENERAL, &zero, 1, &range);
  }
  return 0;
}

/* args: n (texture from to)*: the full barrier, with a layout transition of each named texture. */
static int noema_dv_op_r_barrier(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t count = noema_dv_count(c, 3);
  noema_dv_image_barrier batch[64];
  uint32_t held = 0;
  uint64_t at;

  if (c->bad != 0 || s->open == 0) {
    return NOEMA_DV_BAD(0);
  }
  for (at = 0; at < count; at += 1) {
    uint64_t id = noema_dv_w(c);
    uint32_t from = noema_dv_w32(c);
    uint32_t to = noema_dv_w32(c);
    const noema_dv_texture *texture = noema_dv_texture_of(s, id);

    if (texture == NULL) {
      return NOEMA_DV_BAD(id);
    }
    batch[held] = noema_dv_transition(texture, from, to);
    held += 1;
    if (held == 64u) {
      noema_dv_barrier(s, batch, held);
      held = 0;
    }
  }
  if (held > 0 || count == 0) {
    noema_dv_barrier(s, batch, held);
  }
  return 0;
}

/* Reads a colour attachment record (14 words) or the head of a depth one into `info`, `key` and `resource`. */
static int noema_dv_attachment(noema_dv_session *s, noema_dv_cur *c, noema_dv_rendering_attachment *info,
                               uint64_t *resource, noema_dv_error *error, uint32_t phase)
{
  noema_dv_view_key key;
  const noema_dv_texture *texture;

  *resource = noema_dv_w(c);
  key.format = noema_dv_w32(c); key.dimension = noema_dv_w32(c); key.aspect = noema_dv_w32(c);
  key.base_mip = noema_dv_w32(c); key.mip_count = noema_dv_w32(c); key.base_layer = noema_dv_w32(c);
  key.layer_count = noema_dv_w32(c);
  info->loadOp = noema_dv_w32(c);
  info->storeOp = noema_dv_w32(c);
  if (c->bad != 0) {
    return NOEMA_DV_BAD(0);
  }
  texture = noema_dv_texture_of(s, *resource);
  if (texture == NULL) {
    return NOEMA_DV_BAD(*resource);
  }
  key.texture = s->res[*resource].index;
  return noema_dv_view_get(s, &key, &info->imageView, error, phase, (uint32_t)*resource);
}

/*
 * args: resume colorCount hasDepth width height layers, then colorCount colour records
 *   (resource format dimension aspect baseMip mipCount baseLayer layerCount loadOp storeOp clear0 clear1 clear2 clear3)
 * and, when hasDepth, a depth record (resource format dimension aspect baseMip mipCount baseLayer layerCount loadOp
 * storeOp readOnly clearDepth). `resource` 0 is an absent colour slot; loadOp and storeOp are Vulkan's values; the
 * clears are f32 bit patterns. The viewport (flipped, as wgpu's Vulkan backend does) and the scissor are the render
 * area width x height, the blend constants and the stencil reference are zero. `resume` 1 begins rendering again in
 * the middle of a pass: every present attachment is loaded and stored.
 */
static int noema_dv_op_r_begin_rendering(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t resume = noema_dv_w(c);
  uint64_t color_count = noema_dv_w(c);
  uint64_t has_depth = noema_dv_w(c);
  noema_dv_rendering_attachment colors[NOEMA_DV_MAX_TARGETS];
  noema_dv_rendering_attachment depth;
  noema_dv_rendering_info info;
  noema_dv_viewport viewport;
  noema_dv_rect2d scissor;
  float blend_constants[4] = { 0, 0, 0, 0 };
  uint32_t width = noema_dv_w32(c);
  uint32_t height = noema_dv_w32(c);
  uint32_t layers = noema_dv_w32(c);
  uint64_t at;
  uint64_t resource;

  if (c->bad != 0 || s->open == 0 || color_count > NOEMA_DV_MAX_TARGETS || has_depth > 1u) {
    return NOEMA_DV_BAD(0);
  }
  memset(colors, 0, sizeof colors);
  memset(&depth, 0, sizeof depth);
  for (at = 0; at < color_count; at += 1) {
    noema_dv_rendering_attachment *slot = &colors[at];
    uint32_t channel;

    slot->sType = NOEMA_DV_ST_RENDERING_ATTACHMENT_INFO;
    if (c->bad == 0 && c->at < c->n && c->w[c->at] == 0) { /* an absent slot: its record is still 14 words */
      uint64_t skip;

      for (skip = 0; skip < 14u; skip += 1) {
        (void)noema_dv_w(c);
      }
      slot->loadOp = 2u; /* DONT_CARE */
      slot->storeOp = 1u;
      continue;
    }
    if (noema_dv_attachment(s, c, slot, &resource, error, phase) != 0) {
      return 1;
    }
    slot->imageLayout = NOEMA_DV_LAYOUT_COLOR_ATTACHMENT;
    for (channel = 0; channel < 4u; channel += 1) {
      uint32_t bits = noema_dv_w32(c);

      memcpy(&slot->clearValue.color.f32[channel], &bits, sizeof bits);
    }
    if (resume != 0) {
      slot->loadOp = 0u;
      slot->storeOp = 0u;
    }
  }
  if (has_depth != 0) {
    uint32_t read_only;
    uint32_t bits;

    depth.sType = NOEMA_DV_ST_RENDERING_ATTACHMENT_INFO;
    if (noema_dv_attachment(s, c, &depth, &resource, error, phase) != 0) {
      return 1;
    }
    read_only = noema_dv_w32(c);
    bits = noema_dv_w32(c);
    memcpy(&depth.clearValue.depthStencil.depth, &bits, sizeof bits);
    depth.imageLayout = read_only != 0 ? NOEMA_DV_LAYOUT_DEPTH_READ_ONLY : NOEMA_DV_LAYOUT_DEPTH_ATTACHMENT;
    if (resume != 0) {
      depth.loadOp = 0u;
      depth.storeOp = 0u;
    }
  }
  if (c->bad != 0) {
    return NOEMA_DV_BAD(0);
  }
  memset(&info, 0, sizeof info);
  info.sType = NOEMA_DV_ST_RENDERING_INFO;
  info.renderArea.width = width;
  info.renderArea.height = height;
  info.layerCount = layers;
  info.colorAttachmentCount = (uint32_t)color_count;
  info.pColorAttachments = colors;
  info.pDepthAttachment = has_depth != 0 ? &depth : NULL;
  (void)noema_vkCmdBeginRendering(s->cache, s->command, &info);
  viewport.x = 0.0f;
  viewport.y = (float)height;
  viewport.width = (float)width;
  viewport.height = -(float)height;
  viewport.minDepth = 0.0f;
  viewport.maxDepth = 1.0f;
  scissor = info.renderArea;
  (void)VKC(CmdSetViewport, 0, 1, &viewport);
  (void)VKC(CmdSetScissor, 0, 1, &scissor);
  (void)noema_vkCmdSetBlendConstants(s->cache, s->command, blend_constants);
  (void)noema_vkCmdSetStencilReference(s->cache, s->command, 3u, 0);
  return 0;
}

/* args: kind index: `index` is the pipeline's id (1-based). */
static int noema_dv_op_r_bind_pipeline(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t kind = noema_dv_w(c);
  uint64_t id = noema_dv_w(c);

  if (c->bad != 0 || s->open == 0 || id == 0 || id > s->pipeline_count) {
    return NOEMA_DV_BAD(id);
  }
  (void)VKC(CmdBindPipeline, kind == 0 ? NOEMA_DV_BIND_COMPUTE : NOEMA_DV_BIND_GRAPHICS, s->pipelines[id - 1u].vk);
  return 0;
}

/* args: bindPoint layout set group dynN dyn[]: `layout` is the pipeline layout's table index, `group` the id. */
static int noema_dv_op_r_bind_set(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint32_t bind_point = noema_dv_w32(c);
  uint64_t layout = noema_dv_w(c);
  uint32_t set = noema_dv_w32(c);
  uint64_t group = noema_dv_w(c);
  uint64_t count = noema_dv_count(c, 1);
  uint32_t dynamic[NOEMA_DV_MAX_DYNAMIC];
  uint64_t at;

  if (c->bad != 0 || s->open == 0 || count > NOEMA_DV_MAX_DYNAMIC || layout >= s->layout_count || group == 0
      || group > s->group_count) {
    return NOEMA_DV_BAD(group);
  }
  for (at = 0; at < count; at += 1) {
    dynamic[at] = noema_dv_w32(c);
  }
  if (c->bad != 0) {
    return NOEMA_DV_BAD(group);
  }
  (void)VKC(CmdBindDescriptorSets, bind_point, s->layouts[layout].vk, set, 1, &s->groups[group - 1u].vk,
            (uint32_t)count, dynamic);
  return 0;
}

/* args: layout offset n bytes[]: the push constants, one byte per word. */
static int noema_dv_op_r_push(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t layout = noema_dv_w(c);
  uint32_t offset = noema_dv_w32(c);
  uint64_t count = noema_dv_count(c, 1);
  uint8_t bytes[NOEMA_DV_IMMEDIATE_BYTES];
  uint64_t at;

  if (c->bad != 0 || s->open == 0 || layout >= s->layout_count || count > NOEMA_DV_IMMEDIATE_BYTES
      || offset > NOEMA_DV_IMMEDIATE_BYTES - count) {
    return NOEMA_DV_BAD(layout);
  }
  for (at = 0; at < count; at += 1) {
    bytes[at] = (uint8_t)noema_dv_w(c);
  }
  if (count == 0) {
    return 0;
  }
  (void)noema_vkCmdPushConstants(s->cache, s->command, s->layouts[layout].vk, s->layouts[layout].stages, offset,
                                 (uint32_t)count, bytes);
  return 0;
}

/* args: buffer offset format. */
static int noema_dv_op_r_bind_index(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t id = noema_dv_w(c);
  uint64_t offset = noema_dv_w(c);
  uint32_t format = noema_dv_w32(c);
  const noema_dv_buffer *buffer = noema_dv_buffer_of(s, id);

  if (c->bad != 0 || buffer == NULL || s->open == 0) {
    return NOEMA_DV_BAD(id);
  }
  (void)VKC(CmdBindIndexBuffer, buffer->vk, offset, format);
  return 0;
}

/* args: x y z. */
static int noema_dv_op_r_dispatch(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint32_t x = noema_dv_w32(c);
  uint32_t y = noema_dv_w32(c);
  uint32_t z = noema_dv_w32(c);

  if (c->bad != 0 || s->open == 0) {
    return NOEMA_DV_BAD(0);
  }
  (void)noema_vkCmdDispatch(s->cache, s->command, x, y, z);
  return 0;
}

/* args: buffer offset. */
static int noema_dv_op_r_dispatch_indirect(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t id = noema_dv_w(c);
  uint64_t offset = noema_dv_w(c);
  const noema_dv_buffer *buffer = noema_dv_buffer_of(s, id);

  if (c->bad != 0 || buffer == NULL || s->open == 0) {
    return NOEMA_DV_BAD(id);
  }
  (void)noema_vkCmdDispatchIndirect(s->cache, s->command, buffer->vk, offset);
  return 0;
}

/* args: indexed v0 v1 v2 v3 v4: a draw takes the vertex or index count, the instance count, the first vertex or
 * first index, then (indexed) the base vertex as a signed value and the first instance. */
static int noema_dv_op_r_draw(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t indexed = noema_dv_w(c);
  uint32_t v[5];
  uint32_t word;

  for (word = 0; word < 5u; word += 1) {
    v[word] = noema_dv_w32(c);
  }
  if (c->bad != 0 || s->open == 0) {
    return NOEMA_DV_BAD(0);
  }
  if (indexed != 0) {
    (void)VKC(CmdDrawIndexed, v[0], v[1], v[2], (int32_t)v[3], v[4]);
  } else {
    (void)VKC(CmdDraw, v[0], v[1], v[2], v[3]);
  }
  return 0;
}

/* args: indexed buffer offset. */
static int noema_dv_op_r_draw_indirect(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t indexed = noema_dv_w(c);
  uint64_t id = noema_dv_w(c);
  uint64_t offset = noema_dv_w(c);
  const noema_dv_buffer *buffer = noema_dv_buffer_of(s, id);

  if (c->bad != 0 || buffer == NULL || s->open == 0) {
    return NOEMA_DV_BAD(id);
  }
  if (indexed != 0) {
    (void)VKC(CmdDrawIndexedIndirect, buffer->vk, offset, 1, 20);
  } else {
    (void)noema_vkCmdDrawIndirect(s->cache, s->command, buffer->vk, offset, 1, 16);
  }
  return 0;
}

/* ------------------------------------------------------------------------ */
/* Read back (60, 61)                                                         */
/* ------------------------------------------------------------------------ */

typedef struct {
  uint64_t window_start, window_end;
  uint8_t *into; /* READ_BACK: the result bytes */
  FILE *file;    /* READ_BACK_FILE */
  int write_failed;
} noema_dv_sink;

/* Hands the part of a chunk that lies inside the window to the sink. */
static int noema_dv_sink_take(noema_dv_sink *sink, uint64_t stream_offset, const uint8_t *bytes, uint64_t length)
{
  uint64_t from = stream_offset > sink->window_start ? stream_offset : sink->window_start;
  uint64_t to = stream_offset + length < sink->window_end ? stream_offset + length : sink->window_end;

  if (to <= from) {
    return 0;
  }
  if (sink->file != NULL) {
    if (fwrite(bytes + (from - stream_offset), 1, (size_t)(to - from), sink->file) != (size_t)(to - from)) {
      sink->write_failed = 1;
      return 1;
    }
    return 0;
  }
  memcpy(sink->into + (from - sink->window_start), bytes + (from - stream_offset), (size_t)(to - from));
  return 0;
}

/* The bytes of one subresource of a resource: a buffer's whole contents, or a texture's mip/layer tightly packed. */
static int noema_dv_subresource_bytes(const noema_dv_session *s, uint64_t resource, uint32_t mip, uint32_t layer,
                                      uint64_t *total, noema_dv_error *error, uint32_t phase)
{
  const noema_dv_buffer *buffer = noema_dv_buffer_of(s, resource);
  const noema_dv_texture *texture = noema_dv_texture_of(s, resource);
  uint32_t width, height, depth;

  if (buffer != NULL) {
    *total = buffer->size;
    return 0;
  }
  if (texture == NULL) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, (uint32_t)resource);
  }
  if (mip >= texture->mips || layer >= noema_dv_layers_of(texture)) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_RANGE_OUT_OF_BOUNDS, (uint32_t)resource);
  }
  noema_dv_mip_extent(texture, mip, &width, &height, &depth);
  *total = (uint64_t)width * height * depth * texture->bytes;
  return 0;
}

/* Copies the window [window_start, window_end) of one subresource to the host, chunk by chunk through the staging
 * buffer, and hands each chunk to the sink. */
static int noema_dv_read_back(noema_dv_session *s, uint64_t resource, uint32_t mip, uint32_t layer,
                              noema_dv_sink *sink, noema_dv_error *error, uint32_t phase)
{
  const noema_dv_buffer *buffer = noema_dv_buffer_of(s, resource);
  const noema_dv_texture *texture = noema_dv_texture_of(s, resource);
  uint64_t window_start = sink->window_start;
  uint64_t window_end = sink->window_end;

  if (buffer != NULL) {
    uint64_t at = window_start;

    while (at < window_end) {
      uint64_t chunk = window_end - at < s->staging_capacity ? window_end - at : s->staging_capacity;
      noema_dv_buffer_copy region;

      region.srcOffset = at;
      region.dstOffset = 0;
      region.size = chunk;
      if (noema_dv_cb_begin(s, error, phase, (uint32_t)resource) != 0) {
        return 1;
      }
      (void)VKC(CmdCopyBuffer, buffer->vk, s->staging, 1, &region);
      if (noema_dv_cb_submit(s, error, phase, (uint32_t)resource) != 0) {
        return 1;
      }
      if (noema_dv_sink_take(sink, at, s->staging_ptr, chunk) != 0) {
        return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_PATH, (uint32_t)resource);
      }
      at += chunk;
    }
    return 0;
  }
  if (texture != NULL) {
    uint32_t width, height, depth, plane, row;
    uint64_t row_bytes;
    uint64_t stream = 0;

    noema_dv_mip_extent(texture, mip, &width, &height, &depth);
    row_bytes = (uint64_t)width * texture->bytes;
    for (plane = 0; plane < depth; plane += 1) {
      for (row = 0; row < height;) {
        uint64_t rows = s->staging_capacity / row_bytes;
        uint64_t bytes;
        noema_dv_buffer_image_copy region;

        rows = rows > height - row ? height - row : rows;
        if (rows == 0) {
          return noema_dv_refuse(error, phase, NOEMA_DV_R_TOO_LARGE, (uint32_t)resource);
        }
        bytes = rows * row_bytes;
        if (stream + bytes > window_start && stream < window_end) {
          memset(&region, 0, sizeof region);
          region.imageSubresource.aspectMask = texture->aspect;
          region.imageSubresource.mipLevel = mip;
          region.imageSubresource.baseArrayLayer = layer;
          region.imageSubresource.layerCount = 1;
          region.imageOffset.y = (int32_t)row;
          region.imageOffset.z = (int32_t)plane;
          region.imageExtent.width = width;
          region.imageExtent.height = (uint32_t)rows;
          region.imageExtent.depth = 1;
          if (noema_dv_cb_begin(s, error, phase, (uint32_t)resource) != 0) {
            return 1;
          }
          (void)VKC(CmdCopyImageToBuffer, texture->vk, NOEMA_DV_LAYOUT_GENERAL, s->staging, 1, &region);
          if (noema_dv_cb_submit(s, error, phase, (uint32_t)resource) != 0) {
            return 1;
          }
          if (noema_dv_sink_take(sink, stream, s->staging_ptr, bytes) != 0) {
            return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_PATH, (uint32_t)resource);
          }
        }
        stream += bytes;
        row += (uint32_t)rows;
      }
    }
  }
  return 0;
}

/* args: resource aspect mip layer from to: the window of the subresource into the result bytes. */
static int noema_dv_op_read_back(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t resource = noema_dv_w(c);
  uint64_t total = 0;
  uint32_t mip, layer;
  noema_dv_sink sink;

  (void)noema_dv_w(c); /* aspect */
  mip = noema_dv_w32(c);
  layer = noema_dv_w32(c);
  memset(&sink, 0, sizeof sink);
  sink.window_start = noema_dv_w(c);
  sink.window_end = noema_dv_w(c);
  if (c->bad != 0) {
    return NOEMA_DV_BAD(resource);
  }
  if (noema_dv_settle(s, error, phase, (uint32_t)resource) != 0
      || noema_dv_subresource_bytes(s, resource, mip, layer, &total, error, phase) != 0) {
    return 1;
  }
  if (sink.window_start > sink.window_end || sink.window_end > total) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_RANGE_OUT_OF_BOUNDS, (uint32_t)resource);
  }
  noema_dv_readbacks += 1;
  noema_dv_readback_bytes += sink.window_end - sink.window_start;
  free(noema_dv_result_bytes);
  noema_dv_result_bytes = NULL;
  noema_dv_result_length = 0;
  noema_dv_result_bytes = (uint8_t *)malloc((size_t)(sink.window_end - sink.window_start) + 1u);
  if (noema_dv_result_bytes == NULL) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_OUT_OF_MEMORY, (uint32_t)resource);
  }
  sink.into = noema_dv_result_bytes;
  if (sink.window_end > sink.window_start
      && noema_dv_read_back(s, resource, mip, layer, &sink, error, phase) != 0) {
    return 1;
  }
  noema_dv_result_length = sink.window_end - sink.window_start;
  return 0;
}

/* args: resource aspect mip layer pathLen path[]: the whole subresource written to a file. */
static int noema_dv_op_read_back_file(noema_dv_session *s, noema_dv_cur *c, noema_dv_error *error, uint32_t phase)
{
  uint64_t resource = noema_dv_w(c);
  uint64_t total = 0;
  uint32_t mip, layer;
  uint64_t length;
  char *path;
  noema_dv_sink sink;
  int failed;

  (void)noema_dv_w(c); /* aspect */
  mip = noema_dv_w32(c);
  layer = noema_dv_w32(c);
  length = noema_dv_count(c, 1);
  path = noema_dv_str(c, length);
  if (c->bad != 0 || path == NULL) {
    free(path);
    return NOEMA_DV_BAD(resource);
  }
  memset(&sink, 0, sizeof sink);
  if (noema_dv_settle(s, error, phase, (uint32_t)resource) != 0
      || noema_dv_subresource_bytes(s, resource, mip, layer, &total, error, phase) != 0) {
    free(path);
    return 1;
  }
  sink.file = noema_dv_fopen(path, "wb");
  free(path);
  if (sink.file == NULL) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_PATH, (uint32_t)resource);
  }
  sink.window_start = 0;
  sink.window_end = total;
  failed = noema_dv_read_back(s, resource, mip, layer, &sink, error, phase);
  if (fclose(sink.file) != 0 && failed == 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_PATH, (uint32_t)resource);
  }
  return failed;
}

/* ------------------------------------------------------------------------ */
/* The plan                                                                   */
/* ------------------------------------------------------------------------ */

static int noema_dv_run_op(noema_dv_session *s, uint64_t code, noema_dv_cur *c, noema_dv_error *error, uint32_t phase,
                           uint32_t index)
{
  switch (code) {
  case NOEMA_DV_OP_CHECK_FEATURES: {
    uint64_t needed = noema_dv_w(c);

    if (c->bad != 0) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, index);
    }
    return (needed & ~s->features) != 0 ? noema_dv_refuse(error, phase, NOEMA_DV_R_UNSUPPORTED_FEATURE, index) : 0;
  }
  case NOEMA_DV_OP_CHECK_PUSH: {
    uint64_t size = noema_dv_w(c);

    if (c->bad != 0) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, index);
    }
    return size > s->push_limit ? noema_dv_refuse(error, phase, NOEMA_DV_R_UNSUPPORTED_FEATURE, index) : 0;
  }
  case NOEMA_DV_OP_FLUSH_WRITES: return noema_dv_op_flush_writes(s, error, phase, index);
  case NOEMA_DV_OP_CREATE_RESOURCES: return noema_dv_op_create_resources(s, c, error, phase, index);
  case NOEMA_DV_OP_CREATE_LAYOUTS: return noema_dv_op_create_layouts(s, c, error, phase, index);
  case NOEMA_DV_OP_CREATE_PIPELINES: return noema_dv_op_create_pipelines(s, c, error, phase, index);
  case NOEMA_DV_OP_CREATE_GROUPS: return noema_dv_op_create_groups(s, c, error, phase, index);
  case NOEMA_DV_OP_WRITE_HOST: return noema_dv_op_write_host(s, c, error, phase, index);
  case NOEMA_DV_OP_WRITE_TEXTURE_HOST: return noema_dv_op_write_texture_host(s, c, error, phase, index);
  case NOEMA_DV_OP_WINDOW_BEGIN: return noema_dv_op_window_begin(s, c, error, phase, index);
  case NOEMA_DV_OP_WINDOW_END: return noema_dv_op_window_end(s, error, phase, index);
  case NOEMA_DV_OP_WINDOW_ABORT: return noema_dv_op_window_abort(s, c, error, phase, index);
  case NOEMA_DV_OP_R_WRITE_BLOB: return noema_dv_op_r_write_blob(s, c, error, phase, index);
  case NOEMA_DV_OP_R_WRITE_TEXTURE: return noema_dv_op_r_write_texture(s, c, error, phase, index);
  case NOEMA_DV_OP_R_COPY_B2B: return noema_dv_op_r_copy_b2b(s, c, error, phase);
  case NOEMA_DV_OP_R_COPY_BT: return noema_dv_op_r_copy_bt(s, c, error, phase);
  case NOEMA_DV_OP_R_COPY_T2T: return noema_dv_op_r_copy_t2t(s, c, error, phase);
  case NOEMA_DV_OP_R_CLEAR_BUFFER: return noema_dv_op_r_clear_buffer(s, c, error, phase);
  case NOEMA_DV_OP_R_CLEAR_TEXTURE: return noema_dv_op_r_clear_texture(s, c, error, phase);
  case NOEMA_DV_OP_R_BARRIER: return noema_dv_op_r_barrier(s, c, error, phase);
  case NOEMA_DV_OP_R_BEGIN_RENDERING: return noema_dv_op_r_begin_rendering(s, c, error, phase);
  case NOEMA_DV_OP_R_END_RENDERING:
    if (s->open == 0) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, index);
    }
    (void)noema_vkCmdEndRendering(s->cache, s->command);
    return 0;
  case NOEMA_DV_OP_R_BIND_PIPELINE: return noema_dv_op_r_bind_pipeline(s, c, error, phase);
  case NOEMA_DV_OP_R_BIND_SET: return noema_dv_op_r_bind_set(s, c, error, phase);
  case NOEMA_DV_OP_R_PUSH: return noema_dv_op_r_push(s, c, error, phase);
  case NOEMA_DV_OP_R_BIND_INDEX: return noema_dv_op_r_bind_index(s, c, error, phase);
  case NOEMA_DV_OP_R_DISPATCH: return noema_dv_op_r_dispatch(s, c, error, phase);
  case NOEMA_DV_OP_R_DISPATCH_INDIRECT: return noema_dv_op_r_dispatch_indirect(s, c, error, phase);
  case NOEMA_DV_OP_R_DRAW: return noema_dv_op_r_draw(s, c, error, phase);
  case NOEMA_DV_OP_R_DRAW_INDIRECT: return noema_dv_op_r_draw_indirect(s, c, error, phase);
  case NOEMA_DV_OP_READ_BACK: return noema_dv_op_read_back(s, c, error, phase);
  case NOEMA_DV_OP_READ_BACK_FILE: return noema_dv_op_read_back_file(s, c, error, phase);
  default: return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, index);
  }
}

/* One op of a plan against session slot `sid`. */
static int noema_dv_one(noema_vk_cache *cache, uint64_t sid, uint64_t code, noema_dv_cur *c, noema_dv_error *error,
                        uint32_t phase, uint32_t index)
{
  noema_dv_session *s;

  if (sid >= NOEMA_DV_MAX_SESSIONS) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_UNKNOWN_SESSION, index);
  }
  s = &noema_dv_sessions[sid];
  if (code == NOEMA_DV_OP_MAKE_DEVICE) {
    if (s->live != 0) {
      return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, index);
    }
    memset(s, 0, sizeof *s);
    s->live = 1;
    s->cache = cache;
    return noema_dv_op_make_device(s, c, error, phase);
  }
  if (code == NOEMA_DV_OP_CLOSE_SESSION) {
    if (s->live != 0) {
      s->cache = cache;
      noema_dv_session_destroy(s);
    }
    return 0;
  }
  if (s->live == 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_UNKNOWN_SESSION, index);
  }
  s->cache = cache;
  if (s->ready == 0) {
    return noema_dv_refuse(error, phase, NOEMA_DV_R_BAD_STATE, index);
  }
  return noema_dv_run_op(s, code, c, error, phase, index);
}

/* With NOEMA_DEV_LOG set to a file name, every plan op outside the recorded run (codes below 40, and 60, 61)
 * is logged before it runs and, when it fails, with its result: a crash inside a Vulkan call leaves the op
 * that was entered as the last line. Appended and flushed per line. */
void noema_dv_log(const char *format, uint64_t a, uint64_t b, uint64_t c, uint64_t d)
{
  static FILE *file;
  static int tried;
  if (!tried) {
    const char *name = getenv("NOEMA_DEV_LOG");
    char path[1024];
    tried = 1;
    if (name != NULL && name[0] != 0) {
      file = fopen(name, "wb");
    } else {
      /* the directory after "--serve" on the command line (the instance directory, granted writable) */
      const char *line = GetCommandLineA();
      const char *at = line == NULL ? NULL : strstr(line, "--serve");
      if (at != NULL) {
        size_t k = 0;
        at += 7;
        /* skip the closing quote of a quoted "--serve", the spaces, and the opening quote of the path */
        while (*at == ' ' || *at == 34) at += 1;
        while (at[k] != 0 && at[k] != 34 && at[k] != 32 && k < 900u) { path[k] = at[k]; k += 1; }
        path[k] = 0;
        strcat(path, "/nemora_dev.log");
        file = fopen(path, "wb");
      }
      if (file == NULL) {
        /* the instance directory did not open: say why on stderr, then try the process's own LOCALAPPDATA and the working directory */
        const char *local = getenv("LOCALAPPDATA");
        fprintf(stderr, "noema device executor: cannot open the log under --serve (errno %d); command line: %.200s\n", errno, line == NULL ? "" : line);
        if (local != NULL && strlen(local) < 900u) {
          strcpy(path, local);
          strcat(path, "/nemora_dev.log");
          file = fopen(path, "wb");
        }
      }
      if (file == NULL) file = fopen("nemora_dev.log", "wb");
    }
  }
  if (file == NULL) return;
  fprintf(file, format, (unsigned long long)a, (unsigned long long)b, (unsigned long long)c, (unsigned long long)d);
  fflush(file);
}

/* Per-op and per-command lines are kept for the setup and the failures; every owned write of every frame is
 * logged only when the environment variable NOEMA_DEV_LOG_VERBOSE is set. */
int noema_dv_verbose(void)
{
  static int known = -1;
  if (known < 0) known = getenv("NOEMA_DEV_LOG_VERBOSE") != NULL ? 1 : 0;
  return known;
}

/* One line of text (no format) in the op log. */
void noema_dv_log_text(const char *text)
{
  noema_dv_log("  why: ", 0, 0, 0, 0);
  while (*text != 0) {
    char one[2];
    one[0] = *text;
    one[1] = 0;
    noema_dv_log(one[0] == '%' ? "%%" : one, 0, 0, 0, 0);
    text += 1;
  }
  noema_dv_log("\n", 0, 0, 0, 0);
}

/* A native crash or an abort names itself in the op log. */
static long __stdcall noema_dv_crash(void *info)
{
  void **record = *(void ***)info; /* EXCEPTION_POINTERS.ExceptionRecord */
  noema_dv_log("CRASH exception code %llx at address %llx\n", (uint64_t)*(uint32_t *)record, (uint64_t)(uintptr_t)record[2], 0, 0);
  noema_dv_memory_line(NULL, noema_dv_windows_seen);
  return 0;
}
static void noema_dv_abort_note(int signal_number)
{
  noema_dv_log("ABORT signal %llu\n", (uint64_t)signal_number, 0, 0, 0);
  noema_dv_memory_line(NULL, noema_dv_windows_seen);
  _exit(3);
}
static void noema_dv_exit_note(void)
{
  noema_dv_log("process exit\n", 0, 0, 0, 0);
  noema_dv_memory_line(NULL, noema_dv_windows_seen);
}
static void __attribute__((constructor)) noema_dv_handlers(void)
{
  SetUnhandledExceptionFilter((LPTOP_LEVEL_EXCEPTION_FILTER)noema_dv_crash);
  signal(SIGABRT, noema_dv_abort_note);
  atexit(noema_dv_exit_note);
  noema_dv_log("executor loaded\n", 0, 0, 0, 0);
}

void noema_dev_exec(noema_vk_cache *cache, const uint64_t *plan, uint64_t n, noema_dev_result *out)
{
  uint64_t at = 1;

  memset(out, 0, sizeof *out);
  out->ok = 1;
  free(noema_dv_result_bytes);
  noema_dv_result_bytes = NULL;
  noema_dv_result_length = 0;
  noema_dv_gpu_total = 0;
  if (plan == NULL || n < 1u) {
    out->ok = 0;
    out->reason = NOEMA_DV_R_BAD_STATE;
    return;
  }
  while (at < n) {
    noema_dv_error error;
    noema_dv_cur cursor;
    uint64_t code, length;
    uint32_t phase, index;

    memset(&error, 0, sizeof error);
    if (n - at < 4u || plan[at + 3u] > n - at - 4u) {
      out->ok = 0;
      out->reason = NOEMA_DV_R_BAD_STATE;
      out->index = (uint32_t)(at < n ? plan[at + (n - at > 2u ? 2u : 0u)] : 0u);
      out->phase = n - at > 1u ? (uint32_t)plan[at + 1u] : 0u;
      break;
    }
    code = plan[at];
    phase = (uint32_t)plan[at + 1u];
    index = (uint32_t)plan[at + 2u];
    length = plan[at + 3u];
    cursor.w = plan + at + 4u;
    cursor.n = length;
    cursor.at = 0;
    cursor.bad = 0;
    if ((code != NOEMA_DV_OP_WRITE_HOST && code != NOEMA_DV_OP_WRITE_TEXTURE_HOST && (code < 40u || code >= 60u)) || noema_dv_verbose()) noema_dv_log("session %llu op %llu begins (%llu words)\n", plan[0], code, length, 0);
    noema_dv_why[0] = 0;
    if (noema_dv_one(cache, plan[0], code, &cursor, &error, phase, index) != 0) {
      noema_dv_log("session %llu op %llu failed: reason %llu native %llu\n", plan[0], code, error.reason, (uint64_t)(uint32_t)error.native);
      noema_dv_log_text(noema_dv_refused_in == NULL ? "" : noema_dv_refused_in);
      noema_dv_log_text(noema_dv_why);
      out->ok = 0;
      out->phase = error.phase;
      out->reason = error.reason;
      out->index = error.index;
      out->native = error.native;
      break;
    }
    at += 4u + length;
  }
  out->gpu_ns = noema_dv_gpu_total;
}

const uint8_t *noema_dev_bytes(uint64_t *n)
{
  if (n != NULL) {
    *n = noema_dv_result_length;
  }
  return noema_dv_result_bytes;
}
