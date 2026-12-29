// Finds a QR code in a camera frame, for browsers without a reader of their own (every one on an iPhone). In a worker,
// so the camera picture never stutters.
import jsQR from "jsqr";

export type Frame = { pixels: Uint8ClampedArray; width: number; height: number };

self.onmessage = ({ data }: MessageEvent<Frame>) => {
  const found = jsQR(data.pixels, data.width, data.height, { inversionAttempts: "dontInvert" });
  self.postMessage(found?.data ?? null);
};
