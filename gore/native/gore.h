// The C boundary of the blood simulation (`gore.Host` in gore.blood). One simulation per handle;
// call it from the UI thread. Every call takes 0 or a closed handle and answers 0 / does nothing.
#ifndef GORE_H
#define GORE_H
#include <stddef.h>
#include <stdint.h>

#define GORE_DROPS 4096u    // droplets in flight at once; the oldest make room
#define GORE_MAX_SIDE 4096u // of the target, in pixels

// `Params` in gore.wgsl. gore.Params in gore.blood has the same 128 bytes.
typedef struct {
    float size[4], clock[4], force[4], life[4], pointer[4], touch[4], look[4], tone[4];
} GoreParams;

// `Drop` in gore.wgsl.
typedef struct {
    float at[4], body[4];
} GoreDrop;

// Opens a simulation of `w` by `h` film cells drawn into `tw` by `th` pixels; 0 without a GPU.
uint64_t gore_open(uint32_t w, uint32_t h, uint32_t tw, uint32_t th);
void gore_close(uint64_t handle);
// Resizes, keeping the film where it is (top left). Returns 1, or 0 when it could not.
uint64_t gore_resize(uint64_t handle, uint32_t w, uint32_t h, uint32_t tw, uint32_t th);
// Queues droplets for the next frame.
void gore_emit(uint64_t handle, const GoreDrop *drops, size_t n);
// Replaces the text mask: `w * h` coverage bytes, one per film cell.
uint64_t gore_mask(uint64_t handle, const uint8_t *mask, size_t n);
// Empties the film, the pool and the air.
void gore_clear(uint64_t handle);
// Runs `substeps` of the film and draws the result.
uint64_t gore_frame(uint64_t handle, const GoreParams *params, uint32_t substeps);
// The result as an `id<MTLTexture>` in sRGB with straight alpha (macOS), or 0.
uint64_t gore_texture(uint64_t handle);
// Copies the result out as `tw * th` RGBA8 texels, sRGB with straight alpha. Waits for the GPU.
uint64_t gore_read(uint64_t handle, uint8_t *out, size_t n);
// The last error, for logs and tests; returns its length.
size_t gore_error(uint8_t *out, size_t n);
#endif
