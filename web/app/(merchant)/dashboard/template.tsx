// Re-mounts on every navigation inside this section, so each page settles in with the same short lift and fade.
export default function Template({ children }: { children: React.ReactNode }) {
  return <div className="view-in space-y-8">{children}</div>;
}
