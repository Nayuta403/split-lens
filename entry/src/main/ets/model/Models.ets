export class CameraSettings {
  layout: number = 0;
  swapped: boolean = false;
  zoom: number = 1;
  ratio: number = 0.5;
  aspect: string = '9:16';
  saveMode: string = 'merged';
  border: number = 2;
  borderColor: string = '#FFFFFF';
  mirror: boolean = true;
  audio: boolean = true;
  pipX: number = 0.60;
  pipY: number = 0.07;
  pipSize: number = 0.32;
  quality: number = 720;
}

export class PresetRecord {
  id: string = '';
  name: string = '';
  settings: CameraSettings = new CameraSettings();
}

export class WorkRecord {
  id: string = '';
  createdAt: number = 0;
  kind: string = 'photo';
  mode: string = 'merged';
  paths: string[] = [];
  thumbnail: string = '';
  width: number = 0;
  height: number = 0;
  duration: number = 0;
  note: string = '';
  dimensions: number[][] = [];
}

export function normalizeSettings(value: CameraSettings): CameraSettings {
  const result = new CameraSettings();
  result.swapped = value.swapped === true;
  result.zoom = Number.isFinite(value.zoom) ? Math.max(0.5, Math.min(20, value.zoom)) : 1;
  result.layout = Number.isFinite(value.layout) ? Math.max(0, Math.min(5, Math.round(value.layout))) : 0;
  result.ratio = Number.isFinite(value.ratio) ? Math.max(0.2, Math.min(0.8, value.ratio)) : 0.5;
  result.aspect = ['9:16', '3:4', '1:1', '16:9'].includes(value.aspect) ? value.aspect : '9:16';
  result.saveMode = value.saveMode === 'separate' ? 'separate' : 'merged';
  result.border = Number.isFinite(value.border) ? Math.max(0, Math.min(12, value.border)) : 2;
  result.borderColor = ['#FFFFFF', '#FFD44A', '#242424'].includes(value.borderColor) ? value.borderColor : '#FFFFFF';
  result.mirror = value.mirror !== false;
  result.audio = value.audio !== false;
  result.pipX = Number.isFinite(value.pipX) ? Math.max(0, Math.min(0.75, value.pipX)) : 0.60;
  result.pipY = Number.isFinite(value.pipY) ? Math.max(0, Math.min(0.75, value.pipY)) : 0.07;
  result.pipSize = Number.isFinite(value.pipSize) ? Math.max(0.2, Math.min(0.55, value.pipSize)) : 0.32;
  result.quality = [720, 1080, 2160].includes(value.quality) ? value.quality : 720;
  return result;
}

export function outputSize(settings: CameraSettings): number[] {
  const parts = settings.aspect.split(':');
  const ratio = Number(parts[0]) / Number(parts[1]);
  const short = settings.quality;
  const width = ratio > 1 ? Math.round(short * ratio / 2) * 2 : short;
  const height = ratio > 1 ? short : Math.round(short / ratio / 2) * 2;
  return [width, height];
}
