// A line in a list of things to open: a drawing, two lines of words and an arrow.
export const Row = {
  box: "group focus-visible:ring-ring/60 flex min-h-22 w-full items-center gap-4 rounded-lg py-4 text-left outline-none focus-visible:ring-[3px] disabled:opacity-60 sm:gap-5",
  picture: "size-12 shrink-0",
  arrow: "text-muted-foreground size-5 shrink-0 transition-transform group-hover:translate-x-1 motion-reduce:transition-none",
  Words: ({ title, text }: { title: string; text: string }) => (
    <span className="min-w-0 flex-1">
      <span className="block text-lg leading-snug font-semibold tracking-tight text-balance">{title}</span>
      <span className="text-muted-foreground mt-0.5 block text-[0.95rem] leading-snug text-pretty">{text}</span>
    </span>
  ),
};
