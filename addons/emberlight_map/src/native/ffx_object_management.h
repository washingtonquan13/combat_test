// Small replacement for AMD's sdk/src/shared/ffx_object_management.h (not part of the source subset used).
#pragma once
#include <FidelityFX/host/ffx_interface.h>
#include <string.h>
static inline FfxErrorCode ffxSafeReleasePipeline(FfxInterface *i, FfxPipelineState *p, FfxUInt32 ctx) {
	return i->fpDestroyPipeline(i, p, ctx);
}
static inline FfxErrorCode ffxSafeReleaseResource(FfxInterface *i, FfxResourceInternal r, FfxUInt32 ctx) {
	return i->fpDestroyResource(i, r, ctx);
}
