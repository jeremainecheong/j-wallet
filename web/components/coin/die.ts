// What stands up from the coin's face, drawn flat: the name round the rim, the first letter, two rings and the beads. White is
// metal, black is not. The waves between the rings are cut by the shader itself (metal.ts), so they stay sharp at any size.
export function drawDie(canvas: HTMLCanvasElement, name: string, size: number, font: string) {
  canvas.width = canvas.height = size;
  const c = canvas.getContext("2d")!;
  const R = size / 2;
  const label = name.trim() || "Your shop";
  c.fillStyle = "#000";
  c.fillRect(0, 0, size, size);
  c.translate(R, R);
  c.fillStyle = c.strokeStyle = "#fff";

  const ring = (radius: number, width: number) => {
    c.lineWidth = R * width;
    c.beginPath();
    c.arc(0, 0, R * radius, 0, Math.PI * 2);
    c.stroke();
  };
  const beads = 150;
  for (let i = 0; i < beads; i++) {
    const a = (i / beads) * Math.PI * 2;
    c.beginPath();
    c.arc(Math.cos(a) * R * 0.912, Math.sin(a) * R * 0.912, R * 0.0125, 0, Math.PI * 2);
    c.fill();
  }
  ring(0.722, 0.012);
  ring(0.7, 0.005);
  ring(0.288, 0.014);

  // The name, as often as it fits, stretched a little to close the circle. Long names are set smaller.
  let px = R * 0.108;
  const at = R * 0.772;
  const lap = 2 * Math.PI * at;
  const letters = Array.from(`${label}  ·  `.toUpperCase());
  const measure = () => {
    c.font = `600 ${px}px ${font}`;
    return letters.map((letter) => c.measureText(letter).width + px * 0.24);
  };
  let wide = measure();
  const total = (of: number[]) => of.reduce((sum, w) => sum + w, 0);
  if (total(wide) > lap) {
    px *= lap / total(wide);
    wide = measure();
  }
  const times = Math.max(1, Math.round(lap / total(wide)));
  const stretch = lap / (total(wide) * times);
  let along = -(total(wide.slice(0, -5)) * stretch) / 2 + (wide[0] * stretch) / 2;
  c.textAlign = "center";
  for (let n = 0; n < times; n++) {
    letters.forEach((letter, i) => {
      c.save();
      c.rotate(along / at);
      c.fillText(letter, 0, -at);
      c.restore();
      along += ((wide[i] + wide[(i + 1) % wide.length]) / 2) * stretch;
    });
  }

  c.textAlign = "left";
  c.font = `600 ${R * 0.36}px ${font}`;
  const first = Array.from(label)[0].toUpperCase();
  const box = c.measureText(first);
  c.fillText(first, (box.actualBoundingBoxLeft - box.actualBoundingBoxRight) / 2, (box.actualBoundingBoxAscent - box.actualBoundingBoxDescent) / 2);
  c.setTransform(1, 0, 0, 1, 0, 0);
}
