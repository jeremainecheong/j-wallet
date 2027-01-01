// What was paid, on paper that comes out of a printer: the paid screens. The receipt to keep or show is ReceiptPaper. Paper is
// white in either theme.
export function ReceiptLines({ rows, total, reference }: { rows: [string, React.ReactNode][]; total: [string, string]; reference: string }) {
  return (
    <div>
      <PaperSlot />
      <div className="-mx-4 -mt-2 overflow-clip px-4 pb-7">
        <div className="feed drop-shadow-[0_12px_14px_#161a1726]">
          <div className="receipt-edge bg-[#fdfcf7] px-5 pt-7 pb-8 text-[#161a17]">
            <dl>
              {rows.map(([label, value]) => (
                <div key={label} className="flex justify-between gap-6 py-1.5 big-text:flex-wrap big-text:gap-x-3 big-text:gap-y-0">
                  <dt className="shrink-0 big-text:shrink">{label}</dt>
                  <dd className="ml-auto min-w-0 text-right break-words">{value}</dd>
                </div>
              ))}
              <div className="mt-3 flex items-baseline justify-between gap-6 border-t border-dashed border-[#161a1766] pt-4 font-semibold">
                <dt>{total[0]}</dt>
                <dd className="font-figure text-2xl big-text:text-xl">{total[1]}</dd>
              </div>
            </dl>
            <p className="mt-1.5 text-sm break-all text-[#535a54]">Reference {reference}</p>
          </div>
        </div>
      </div>
    </div>
  );
}

/** The dark slot of a printer, for paper to come out from behind. */
export const PaperSlot = ({ className }: { className?: string }) => (
  <div aria-hidden className={`relative z-1 h-4 rounded-full bg-[#161a17] shadow-[inset_0_-2px_0_#ffffff24,0_1px_0_#ffffff2e] ${className ?? "-mx-1"}`} />
);
