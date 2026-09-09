import { fileIo } from '@kit.CoreFileKit';
import { media } from '@kit.MediaKit';

export interface RecordedMediaInfo {
  path: string;
  width: number;
  height: number;
  encodedWidth: number;
  encodedHeight: number;
  rotation: number;
  durationMs: number;
  hasAudio: boolean;
}

function isPresent(value?: string): boolean {
  const normalized: string = (value ?? '').toLowerCase();
  return normalized === 'yes' || normalized === 'true' || normalized === '1';
}

/** Checks actual metadata and decodes a frame; does not certify full-duration playback or camera authenticity. */
export async function validateRecordedFiles(paths: string[]): Promise<RecordedMediaInfo[]> {
  if (paths.length === 0 || !canIUse('SystemCapability.Multimedia.Media.AVMetadataExtractor') ||
    !canIUse('SystemCapability.Multimedia.Media.AVImageGenerator')) {
    throw new Error('无法检查录像文件，本次录像未保存');
  }
  const results: RecordedMediaInfo[] = [];
  for (const path of paths) {
    const result: RecordedMediaInfo = await readMetadata(path);
    await verifyDecodableFrame(path);
    results.push(result);
  }
  return results;
}

async function readMetadata(path: string): Promise<RecordedMediaInfo> {
  let file: fileIo.File | undefined = undefined;
  let extractor: media.AVMetadataExtractor | undefined = undefined;
  try {
    const size: number = (await fileIo.stat(path)).size;
    if (size <= 0) {
      throw new Error('录像文件为空');
    }
    file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY);
    extractor = await media.createAVMetadataExtractor();
    extractor.fdSrc = { fd: file.fd, offset: 0, length: size };
    const metadata: media.AVMetadata = await extractor.fetchMetadata();
    const width: number = Number(metadata.videoWidth);
    const height: number = Number(metadata.videoHeight);
    const duration: number = Number(metadata.duration);
    const rotation: number = Number(metadata.videoOrientation ?? '0');
    if (!isPresent(metadata.hasVideo) || !Number.isInteger(width) || !Number.isInteger(height) ||
      width <= 0 || height <= 0 || !Number.isFinite(duration) || duration <= 0 ||
      !Number.isFinite(rotation)) {
      throw new Error('未收到完整的视频画面，本次录像未保存');
    }
    const normalizedRotation: number = ((rotation % 360) + 360) % 360;
    const sideways: boolean = normalizedRotation === 90 || normalizedRotation === 270;
    return {
      path: path, width: sideways ? height : width, height: sideways ? width : height,
      encodedWidth: width, encodedHeight: height, rotation: normalizedRotation,
      durationMs: duration, hasAudio: isPresent(metadata.hasAudio)
    };
  } finally {
    if (extractor) {
      try { await extractor.release(); } catch (error) { /* Close the owned fd even if the media service died. */ }
    }
    if (file) {
      try { await fileIo.close(file); } catch (error) { /* A failed media service may have invalidated the descriptor. */ }
    }
  }
}

async function verifyDecodableFrame(path: string): Promise<void> {
  let file: fileIo.File | undefined = undefined;
  let generator: media.AVImageGenerator | undefined = undefined;
  try {
    // A new descriptor avoids sharing extractor file state with the decoder.
    file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY);
    generator = await media.createAVImageGenerator();
    generator.fdSrc = { fd: file.fd, offset: 0, length: (await fileIo.stat(path)).size };
    const frame = await generator.fetchFrameByTime(0, media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST_SYNC,
      { width: 64, height: 64 });
    try {
      const info = await frame.getImageInfo();
      if (info.size.width <= 0 || info.size.height <= 0) {
        throw new Error('录像画面无法读取，本次录像未保存');
      }
    } finally {
      await frame.release();
    }
  } finally {
    if (generator) {
      try { await generator.release(); } catch (error) { /* Release the fd independently. */ }
    }
    if (file) {
      try { await fileIo.close(file); } catch (error) { /* The descriptor may already be invalidated. */ }
    }
  }
}
