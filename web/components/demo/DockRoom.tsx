import { SOMEBODYS } from "@/lib/demo/config";

// The demo's bar often arrives a moment after the page it stands on. Its room is kept free from the first paint on, or the
// whole page would jump down by its height.
const SCRIPT = `if(${SOMEBODYS}.test(location.pathname))document.currentScript.parentElement.dataset.dock=""`;

export const DockRoom = () => (
  <div className="print:hidden bg-[#161a17] data-dock:h-[calc(var(--dock)+env(safe-area-inset-top))]">
    <script dangerouslySetInnerHTML={{ __html: SCRIPT }} />
  </div>
);
