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

The current recording target requests an RGBA NativeWindow and presents EGL frames with NativeImage timestamps through `SET_UI_TIMESTAMP`. It must never feed raw pixels into the public `SURFACE_ES` option. The public `SURFACE_YUV` option describes raw surface data, but internal platform recorder code distinguishes YUV and RGBA sources. Therefore RGBA acceptance is **not assumed from the enum name**: the app's separate media self-test must encode and decode known colors on the current device. Physical camera capture and sustained recording remain separate checks. If this path fails, record failure/unavailability rather than successful capture.

## Build and verification

`CMakeLists.txt` links the SDK's NAPI, EGL, GLESv3, NativeImage, NativeWindow and HiLog libraries. It enables C++17, exceptions and `-Wall -Wextra -Werror`; the SDK-generated unused `--gcc-toolchain` argument is the only suppressed diagnostic.

2026-09-10: standalone arm64-v8a and x86_64 cross-compilation passed with DevEco's bundled native SDK. This validates the actual SDK signatures and link libraries. It is not GPU or device validation.

For an independent on-device GPU test, configure `-DSPLITLENS_BUILD_TESTS=ON` and build `splitlens_gpu_test`. Push the executable and the matching SDK `libc++_shared.so` to one writable device directory and set `LD_LIBRARY_PATH` to that directory. The test requires no camera permission and emits a final JSON summary with `scope: synthetic-offscreen-gpu-only`.

The test covers six layout modes, divider clamping, swapping, borders, circle clipping, resizing, source orientation, mirroring, 90-degree rotation, atomic source pairs, missing/stale-frame refusal, explicit synthetic provenance and release/reinitialization. `injectTestFrame` is restricted to `initialize('', width, height)` offscreen sessions; a production preview session rejects it. Test imagery is never a fallback for an unavailable camera.

## Official evidence

- [NativeImage development guide](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/graphics/native-image-guidelines.md): external textures, worker context, matrices and resource ownership.
- [NativeImage C APIs](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-arkgraphics2d/capi-native-image-h.md): API versions, listener callback restrictions, latest-buffer mode.
- [NativeWindow C APIs](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-arkgraphics2d/capi-external-window-h.md): surface-ID windows, buffer geometry/format, timestamp and release.
- [Recorder source types](https://github.com/openharmony/multimedia_player_framework/blob/master/interfaces/inner_api/native/recorder.h) and [HiRecorder implementation](https://github.com/openharmony/multimedia_player_framework/blob/master/services/engine/histreamer/recorder/hirecorder_impl.cpp): internal YUV/RGBA distinction, requiring device media verification.
- Installed headers inspected: `native_image/native_image.h`, `native_window/external_window.h`, `native_buffer/buffer_common.h`, `napi/native_api.h`, EGL/GLES headers under DevEco Studio's bundled OpenHarmony SDK.
