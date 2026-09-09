# Native frame compositor

Updated: 2026-09-10

`libsplitlens.so` owns one EGL worker thread and two `OH_NativeImage` inputs. CameraKit must stop its producers before `release()`. All OpenGL, NativeImage and NativeWindow operations run serially on this thread. Frame callbacks only mark pending work; API calls are forbidden inside NativeImage callbacks. API invocations enter the queue in JavaScript call order, while Promise completion uses `napi_async_work`.

The module requires API 17, matching the app installation minimum. `OH_NativeImage_SetDropBufferMode` (17) selects the latest frame when notifications coalesce. It does not depend on the CameraKit concurrency APIs introduced in 18; those are checked by the ArkTS service.

## Integration contract

The authoritative declaration is `types/libsplitlens/Index.d.ts`; both default object import and named imports are declared. The native module name is `splitlens`.

1. Get an XComponent **SURFACE** ID and call `initialize(id, canvasWidth, canvasHeight)`.
2. Call `setInputSize` with the unrotated CameraKit profile sizes, and `setSourceTransform` with clockwise multiples of 90 as needed. Producer buffer transforms from `OH_NativeImage_GetTransformMatrixV2` are also applied. Do not apply the same orientation again in CameraKit. Actual sensor orientation still needs target-device verification.
3. Create CameraKit PreviewOutputs using the returned front/back input surface IDs. NativeImage owns their producer windows; callers must not destroy them.
4. Apply `setLayout`. Split modes 0/1/4/5 put the back camera in the first region and front camera in the second; PiP modes 2/3 put front in the inset. `swapped` exchanges camera roles. Images are centered and cropped to cover their region.
5. `resize` changes output dimensions without replacing camera inputs; it rejects while recording. PiP coordinates are normalized top-left, its width is `pipSize × canvasWidth`, a rectangular inset has 3:4 aspect, and a circular inset has equal pixel width/height. PiP positions and size are clamped inside the canvas. Border color is ARGB and border width is in output pixels.
6. Prepare and start AVRecorder before `setRecordingSurface`; output dimensions must equal the canvas. Always await `clearRecordingSurface` before stopping/releasing AVRecorder. A composed recording frame requires both inputs to advance, avoiding duplicate 60 fps output from two asynchronous 30 fps sources.
7. `snapshot(0)` captures composition; `snapshot(1/2)` captures the upright individual camera at its input dimensions, transposed for 90/270 degrees. `snapshotPair()` updates both textures once and reads both without further camera updates. Buffers are tightly packed top-left RGBA8888 suitable for ImageKit. These are preview-frame photos, not hardware still captures.
8. Stop/release CameraKit and await native `release` before removing/replacing the preview surface.

Both source frames must be younger than 2 seconds; combined photos reject when source arrival times differ by more than 500 ms. This enforces a practical freshness bound, not hardware synchronized exposure. The recording worker pauses output when this condition is not met. The ViewModel must monitor source age and frame progression and stop a failed recording instead of publishing an empty clip.

`getStatus` exposes actual input counts, frame age, emitted recording frames, a synthetic-input marker and the most recent error. An error is retained for diagnostics until reinitialization or successful recorder attachment; input counts/ages remain the readiness source. Native output count confirms submitted buffers, not successful encoding. Validate completed media before adding it to the library.

## Recording surface validation

Production recording uses the public `SURFACE_YUV` source and explicit **NV12** buffers (`NATIVEBUFFER_PIXEL_FMT_YCBCR_420_SP`), not an RGBA surface or an undocumented recorder enum. The worker renders the same composition to a reusable RGBA FBO, reads it back, converts to BT.601 limited-range NV12, and flushes it through NativeWindow. `pixel_conversion.cpp` performs 2×2 chroma averaging and handles OpenGL's bottom-up rows without a separate image flip.

The output window requests CPU-writable DMA buffers. Before every buffer request it sets the camera timestamp (nanoseconds). It waits at most 250 ms on a producer release fence, checks the actual format and allocation dimensions, maps documented plane metadata, validates Y/UV pixel strides and plane bounds/overlap, writes only active pixels, unmaps and flushes. Unsupported plane descriptions, buffer/fence failures and color metadata failures produce explicit errors; an unflushed buffer is aborted. The conversion never guesses alignment or UV offsets from width alone.

This compatibility path adds GPU readback and CPU conversion to every combined recording frame. The conversion source is compiled with `-O2` in debug and release builds; 4K readback still entails roughly 33 MB of RGBA per frame plus NV12 output and buffer queues. Sustained frame rate, thermals, memory and microphone synchronization require real-device tests. Combined 4K is not declared validated solely because profiles permit it. Individual-camera recording in the ArkTS service avoids this conversion path.

The 2026-09-10 emulator media test failed in `AVRecorder.prepare`, before any native recording surface was attached: the platform reported no AVC encoder library and an empty codec capability list. That prevents testing video encoding on this emulator. See [raw media logs](../../../../artifacts/verification/media-selftest-second/hilog.log). This is distinct from the successful Ability-hosted offscreen GPU reference image and repository save tests reported by the parent integration task. Physical dual-camera input and completed encoded video remain unverified.

## Build and verification

`CMakeLists.txt` links the SDK's NAPI, EGL, GLESv3, NativeImage, NativeWindow, NativeBuffer and HiLog libraries. It enables C++17, exceptions and `-Wall -Wextra -Werror`; the SDK-generated unused `--gcc-toolchain` argument is the only suppressed diagnostic.

2026-09-10: standalone arm64-v8a and x86_64 cross-compilation passed with DevEco's bundled native SDK, including the final NV12 path. Host CPU conversion tests passed 237 assertions under AddressSanitizer and UndefinedBehaviorSanitizer: known colors, NV12 chroma order, 2×2 averaging, flipped input, padded planes, unchanged padding and invalid size/stride/overlap/overflow refusal. [Build logs, CPU result and source-hash manifest](../../../../artifacts/verification/native-host-20260910/manifest.json). These checks do not prove device camera/encoder support.

For a GPU test in an Ability, guard access with `app.DEBUG`, await `release()`, then call `runGpuTests(): Promise<string>`. It returns a JSON report with `scope: synthetic-offscreen-gpu-only`, resets an offscreen session and releases it afterward. It refuses to replace a production preview or recording session and is disabled when the native library is compiled with `NDEBUG`. The runner executes on libuv and queues individual operations to the EGL worker, avoiding self-wait deadlocks.

The optional `-DSPLITLENS_BUILD_TESTS=ON` executable `splitlens_gpu_test` runs the same tests. Its first shell-hosted emulator invocation could not initialize EGL, while the later Ability-hosted compositor did initialize and render. A shell EGL failure is therefore retained as an execution-environment limitation rather than reported as a failure of the app's GPU path. Further testing should use the Ability entry point.

The 19 tests cover six layout modes, divider clamping, swapping, borders, circle clipping, resizing, source orientation, mirroring, 90-degree rotation, atomic source pairs, missing/stale-frame refusal, explicit synthetic provenance and release/reinitialization. The additional NV12 test sends actual converted GPU pixels through NativeWindow allocation/map/flush into a NativeImage consumer and checks returned luma/chroma bytes; it needs no video codec and does not establish video encoding. `injectTestFrame` is restricted to `initialize('', width, height)` offscreen sessions; a production preview session rejects it. Test imagery is never a fallback for an unavailable camera.

**Observed Ability result on the API 26 emulator: 18 passed, 1 failed.** All layout, transform, source-pair, freshness and lifecycle checks passed. The NV12 native-buffer test failed at allocation before mapping or conversion. [Result JSON](../../../../artifacts/verification/media-final/gpu-result.json); [raw graphics log](../../../../artifacts/verification/media-final/hilog.log), line 4017: the allocator reports `ExpressAllocMem: format 24 can not support`, followed by allocator error -5, surface-buffer error 50007000, and NativeWindow request error 50002000. Format 24 is the requested NV12 enum. This directly identifies unsupported NV12 allocation in that tested allocator; it is not inferred merely from the generic NativeWindow error. The NV12 buffer path is **not marked passed**. Production error messages now include the actual requested format, dimensions and usage; the test consumer also explicitly declares its default dimensions and CPU/DMA usage.

## Official evidence

- [NativeImage development guide](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/graphics/native-image-guidelines.md): external textures, worker context, matrices and resource ownership.
- [NativeImage C APIs](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-arkgraphics2d/capi-native-image-h.md): API versions, listener callback restrictions, latest-buffer mode.
- [NativeWindow C APIs](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-arkgraphics2d/capi-external-window-h.md): surface-ID windows, buffer geometry/format, timestamp and release.
- [NativeBuffer C APIs](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-arkgraphics2d/capi-native-buffer-h.md): mapping image planes, offsets/strides and color-space metadata.
- [Recorder source types](https://github.com/openharmony/multimedia_player_framework/blob/master/interfaces/inner_api/native/recorder.h) and [HiRecorder implementation](https://github.com/openharmony/multimedia_player_framework/blob/master/services/engine/histreamer/recorder/hirecorder_impl.cpp): internal YUV/RGBA distinction, requiring device media verification.
- Installed headers inspected: `native_image/native_image.h`, `native_window/external_window.h`, `native_buffer/buffer_common.h`, `napi/native_api.h`, EGL/GLES headers under DevEco Studio's bundled OpenHarmony SDK.
