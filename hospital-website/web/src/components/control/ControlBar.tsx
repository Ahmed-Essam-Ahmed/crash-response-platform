import { ArrowLeft } from 'lucide-react';
import { useAuth } from '../../auth';

/** DEMO ONLY: shown on a hospital console opened from the control room. */
export function ControlBar() {
  const { fromControl, backToControl, session } = useAuth();
  if (!fromControl) return null;
  return (
    <div className="fixed bottom-4 left-1/2 z-[1000] flex -translate-x-1/2 items-center gap-3 rounded-[0.75rem] bg-[#141414] py-2 pl-3 pr-2 text-white shadow-[var(--shadow-pop)]">
      <span className="rounded-[0.25rem] bg-white px-1.5 py-0.5 text-[0.6875rem] font-black tracking-widest text-[#141414]">
        DEMO
      </span>
      <span className="max-w-[40vw] truncate text-sm font-medium">{session?.hospital?.name ?? 'Hospital'}</span>
      <button
        type="button"
        onClick={() => void backToControl()}
        className="inline-flex h-9 items-center gap-1.5 rounded-[0.5rem] bg-[#E5322D] px-3 text-sm font-bold text-white transition-colors hover:bg-[#c92823]"
      >
        <ArrowLeft className="size-4" aria-hidden /> Control room
      </button>
    </div>
  );
}
