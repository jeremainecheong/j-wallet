// A line in a list of things to open: a picture, two lines of words and an arrow.
export const Row = {
  box: "group focus-visible:ring-gold/60 flex min-h-24 w-full items-center gap-4 rounded-lg py-4 text-left outline-none focus-visible:ring-[3px] disabled:opacity-60 sm:gap-5",
  picture: "size-13 shrink-0 text-white/75 transition-colors group-hover:text-white",
  arrow: "size-5 shrink-0 transition-transform group-hover:translate-x-1 motion-reduce:transition-none",
  Words: ({ title, text }: { title: string; text: string }) => (
    <span className="min-w-0 flex-1">
      <span className="block text-lg leading-snug font-medium text-balance">{title}</span>
      <span className="text-vault-muted mt-0.5 block text-[0.95rem] leading-snug text-pretty">{text}</span>
    </span>
  ),
};
