// What was paid, as plain lines on the page. The printed receipt, to keep or show, is ReceiptPaper.
export function ReceiptLines({ rows, total, reference }: { rows: [string, React.ReactNode][]; total: [string, string]; reference: string }) {
  return (
    <div>
      <dl className="border-t pt-4">
        {rows.map(([label, value]) => (
          <div key={label} className="flex justify-between gap-6 py-1.5 big-text:flex-wrap big-text:gap-x-3 big-text:gap-y-0">
            <dt className="shrink-0 big-text:shrink">{label}</dt>
            <dd className="ml-auto min-w-0 text-right break-words">{value}</dd>
          </div>
        ))}
        <div className="mt-3 flex justify-between gap-6 border-t pt-4 font-semibold">
          <dt>{total[0]}</dt>
          <dd className="tabular">{total[1]}</dd>
        </div>
      </dl>
      <p className="text-muted-foreground mt-1.5 text-sm break-all">Reference {reference}</p>
    </div>
  );
}
