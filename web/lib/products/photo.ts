// Makes a picture from a phone small enough to load at once on another.
const SIDE = 1000;
const MOST = 380_000;
export const PHOTO_TYPES = "image/jpeg,image/png,image/webp,image/heic";

export async function shrink(file: File): Promise<Blob> {
  const picture = await createImageBitmap(file).catch(() => {
    throw new Error("This browser cannot open that picture. Try a JPEG or PNG.");
  });
  const scale = Math.min(1, SIDE / Math.max(picture.width, picture.height));
  const canvas = document.createElement("canvas");
  canvas.width = Math.max(1, Math.round(picture.width * scale));
  canvas.height = Math.max(1, Math.round(picture.height * scale));
  const context = canvas.getContext("2d")!;
  // A see-through picture turns black as a JPEG without something behind it.
  context.fillStyle = "#fff";
  context.fillRect(0, 0, canvas.width, canvas.height);
  context.drawImage(picture, 0, 0, canvas.width, canvas.height);
  picture.close();
  for (const quality of [0.82, 0.7, 0.55, 0.4]) {
    const blob = await encode(canvas, quality);
    if (blob.size <= MOST) return blob;
  }
  throw new Error("That picture is too detailed. Try another one.");
}

// Safari cannot write WebP and answers with a PNG instead, so it gets a JPEG.
async function encode(canvas: HTMLCanvasElement, quality: number): Promise<Blob> {
  const as = (type: string) => new Promise<Blob | null>((done) => canvas.toBlob(done, type, quality));
  const webp = await as("image/webp");
  const blob = webp?.type === "image/webp" ? webp : await as("image/jpeg");
  if (!blob) throw new Error("That picture could not be used. Try another one.");
  return blob;
}

export async function toBase64(blob: Blob): Promise<string> {
  const bytes = new Uint8Array(await blob.arrayBuffer());
  let text = "";
  for (let i = 0; i < bytes.length; i += 0x8000) text += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(text);
}
