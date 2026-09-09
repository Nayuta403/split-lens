/** Pixel buffers are tightly packed, top-left origin, upright RGBA8888. */
export interface FrameSnapshot {
  data: ArrayBuffer;
  width: number;
  height: number;
}

export interface CameraSurfaces {
  frontSurfaceId: string;
  backSurfaceId: string;
}

export interface FramePair {
  front: FrameSnapshot;
  back: FrameSnapshot;
}

export interface CompositorStatus {
  initialized: boolean;
  frontFrames: number;
  backFrames: number;
  recordedFrames: number;
  frontAgeMs: number;
  backAgeMs: number;
  testFrames: boolean;
  error: string;
}

/** Call on an XComponent SURFACE ID. Empty ID is reserved for offscreen tests. */
export const initialize: (previewSurfaceId: string, width: number, height: number) => Promise<CameraSurfaces>;
/** Change composition dimensions without recreating camera surfaces. Rejects during recording. */
export const resize: (width: number, height: number) => Promise<void>;
/** modes: 0 top/bottom, 1 left/right, 2 rectangular PiP, 3 circular PiP, 4/5 diagonals.
 * PiP x/y are normalized top-left. Size is a width fraction; rectangular PiP is 3:4.
 * Default split: back first, front second. Default PiP: front inset, back background.
 * border is output pixels; borderColor is unsigned ARGB. All changes are queued in call order.
 */
export const setLayout: (mode: number, ratio: number, swapped: boolean, pipX: number, pipY: number,
  pipSize: number, border: number, borderColor: number, mirrorFront: boolean) => void;
/** Clockwise rotations. Apply only once: do not also rotate CameraKit output. */
export const setSourceTransform: (frontRotation: number, backRotation: number) => void;
/** Unrotated CameraKit profile dimensions. Must precede the first camera frame. */
export const setInputSize: (frontWidth: number, frontHeight: number, backWidth: number, backHeight: number) => void;
/** Attach after AVRecorder.start(). Recorder source must accept raw surface buffers, never SURFACE_ES. */
export const setRecordingSurface: (surfaceId: string, width: number, height: number) => Promise<void>;
/** Await before stopping or releasing AVRecorder. */
export const clearRecordingSurface: () => Promise<void>;
/** source 0 = composition, 1 = front, 2 = back. Rejects missing/stale frames. */
export const snapshot: (source: number) => Promise<FrameSnapshot>;
/** Both snapshots use textures captured in the same EGL worker operation. */
export const snapshotPair: () => Promise<FramePair>;
export const getStatus: () => Promise<CompositorStatus>;
/** Stop CameraKit producers before release; await before destroying the XComponent. */
export const release: () => Promise<void>;
/** Explicit test-only injection. Marks status.testFrames; never called by production camera UI. */
export const injectTestFrame: (source: number, rgba: ArrayBuffer, width: number, height: number) => Promise<void>;
/** Debug-only GPU diagnostics. Resets an offscreen session, runs 19 synthetic-input checks, releases it.
 * Rejects production preview/recording sessions; callers must additionally guard with app.DEBUG.
 * Returns a JSON report; no result proves physical camera support.
 */
export const runGpuTests: () => Promise<string>;

export interface NativeCompositor {
  initialize(previewSurfaceId: string, width: number, height: number): Promise<CameraSurfaces>;
  resize(width: number, height: number): Promise<void>;
  setLayout(mode: number, ratio: number, swapped: boolean, pipX: number, pipY: number,
    pipSize: number, border: number, borderColor: number, mirrorFront: boolean): void;
  setSourceTransform(frontRotation: number, backRotation: number): void;
  setInputSize(frontWidth: number, frontHeight: number, backWidth: number, backHeight: number): void;
  setRecordingSurface(surfaceId: string, width: number, height: number): Promise<void>;
  clearRecordingSurface(): Promise<void>;
  snapshot(source: number): Promise<FrameSnapshot>;
  snapshotPair(): Promise<FramePair>;
  getStatus(): Promise<CompositorStatus>;
  release(): Promise<void>;
  injectTestFrame(source: number, rgba: ArrayBuffer, width: number, height: number): Promise<void>;
  runGpuTests(): Promise<string>;
}
declare const compositor: NativeCompositor;
export default compositor;
