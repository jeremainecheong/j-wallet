import type { Frame } from "./scan.worker";

type Detector = { detect: (source: ImageBitmapSource) => Promise<{ rawValue: string }[]> };
type DetectorClass = { new (options: { formats: string[] }): Detector; getSupportedFormats: () => Promise<string[]> };

export type Reader = { read: (source: HTMLVideoElement | ImageBitmap) => Promise<string[]>; close: () => void };

// The longest side given to our own reader. Enough for a code filling a third of the picture, and quick on an old phone.
const LONGEST = 800;

// The phone's own reader where there is one (Android), else ours.
export async function openReader(): Promise<Reader> {
  const Native = (globalThis as { BarcodeDetector?: DetectorClass }).BarcodeDetector;
  if (Native && (await Native.getSupportedFormats().catch((): string[] => [])).includes("qr_code")) {
    const detector = new Native({ formats: ["qr_code"] });
    return { read: async (source) => (await detector.detect(source)).map((code) => code.rawValue), close: () => {} };
  }

  const worker = new Worker(new URL("./scan.worker.ts", import.meta.url), { type: "module" });
  const canvas = document.createElement("canvas");
  const context = canvas.getContext("2d", { willReadFrequently: true })!;
  return {
    read: (source) => {
      const [wide, high] = source instanceof HTMLVideoElement ? [source.videoWidth, source.videoHeight] : [source.width, source.height];
      const scale = Math.min(1, LONGEST / Math.max(wide, high));
      const width = Math.round(wide * scale);
      const height = Math.round(high * scale);
      canvas.width = width;
      canvas.height = height;
      context.drawImage(source, 0, 0, width, height);
      const pixels = context.getImageData(0, 0, width, height).data;
      return new Promise((resolve, reject) => {
        worker.onmessage = ({ data }: MessageEvent<string | null>) => resolve(data ? [data] : []);
        worker.onerror = () => reject(new Error("The code reader stopped."));
        worker.postMessage({ pixels, width, height } satisfies Frame, [pixels.buffer]);
      });
    },
    close: () => worker.terminate(),
  };
}
