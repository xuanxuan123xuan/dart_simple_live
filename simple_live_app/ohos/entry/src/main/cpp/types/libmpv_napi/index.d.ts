export interface MpvEvent {
  kind: string;
  name: string;
  value: string;
  text: string;
  level: string;
  category: string;
  code: number;
  gen: number;
}

export const setEventCallback: (callback: (event: MpvEvent) => void) => void;
export const init: (surfaceId: string, width: number, height: number) => boolean;
export const loadFile: {
  (url: string, headers: string, generation: number): void;
  (url: string, headers: string, generation: number, localPlayback: boolean): Promise<void>;
};
export const activateGeneration: (generation: number) => void;
export const setPropertyString: (name: string, value: string, generation?: number) => Promise<void>;
export const getPropertyString: (name: string) => string;
export const probeStreamRecord: () => boolean;
export const setStreamRecord: (path: string, generation: number) => Promise<void>;
export const getStreamRecordError: (generation: number) => number;
export const releaseStreamRecord: (generation: number) => void;
export const commandStringAsync: (command: string, generation: number) => Promise<void>;
export const commandString: (cmd: string) => void;
export const setGeometry: (width: number, height: number, generation?: number) => Promise<void>;
export const reconfigureSurface: (width: number, height: number, generation: number) => Promise<void>;
export const switchSurface: (surfaceId: string, generation: number, width?: number, height?: number) => Promise<void>;
export const getSurfaceSize: () => { width: number; height: number };
export const destroy: () => void;
