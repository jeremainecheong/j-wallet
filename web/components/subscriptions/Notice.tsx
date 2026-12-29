export function Notice({ title, body, heading: Heading = "h2", children }: { title: string; body: string; heading?: "h1" | "h2"; children: React.ReactNode }) {
  return (
    <div className="surface flex flex-col items-center px-6 py-9 text-center" role="status">
      <Heading className="font-display text-2xl">{title}</Heading>
      <p className="text-muted-foreground mt-2 mb-6 max-w-xs text-sm text-pretty">{body}</p>
      {children}
    </div>
  );
}
