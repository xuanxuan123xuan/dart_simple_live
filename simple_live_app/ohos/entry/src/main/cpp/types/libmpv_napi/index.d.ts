export interface MpvEvent {
  playerId: number;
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
export const init: (playerId: number, surfaceId: string, width: number, height: number) => boolean;
export const loadFile: {
  (playerId: number, url: string, headers: string, generation: number): void;
  (playerId: number, url: string, headers: string, generation: number, localPlayback: boolean): Promise<void>;
};
export const activateGeneration: (playerId: number, generation: number) => void;
export const setPropertyString: (playerId: number, name: string, value: string, generation?: number) => Promise<void>;
export const getPropertyString: (playerId: number, name: string) => string;
export const probeStreamRecord: (playerId: number) => boolean;
export const setStreamRecord: (playerId: number, path: string, generation: number) => Promise<void>;
export const getStreamRecordError: (playerId: number, generation: number) => number;
export const releaseStreamRecord: (playerId: number, generation: number) => void;
export const commandStringAsync: (playerId: number, command: string, generation: number) => Promise<void>;
export const commandString: (playerId: number, cmd: string) => void;
export const setGeometry: (playerId: number, width: number, height: number, generation?: number) => Promise<void>;
export const reconfigureSurface: (playerId: number, width: number, height: number, generation: number) => Promise<void>;
export const switchSurface: (playerId: number, surfaceId: string, generation: number, width?: number, height?: number) => Promise<void>;
export const getSurfaceSize: (playerId: number) => { width: number; height: number };
export const destroy: (playerId: number) => Promise<void>;
