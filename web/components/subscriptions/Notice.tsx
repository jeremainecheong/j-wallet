export function Notice({ title, body, heading: Heading = "h2", children }: { title: string; body: string; heading?: "h1" | "h2"; children: React.ReactNode }) {
  return (
    <div className="py-2" role="status">
      <Heading className="font-display text-[2rem] leading-[1.06] text-balance">{title}</Heading>
      <p className="text-muted-foreground mt-3 mb-7 max-w-md text-lg text-pretty">{body}</p>
      {children}
    </div>
  );
}
