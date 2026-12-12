/** SafeDrive shield-with-pulse mark (brand/logo-mark.svg). */
export function LogoMark({ className = 'size-9' }: { className?: string }) {
  return (
    <svg viewBox="0 0 64 64" className={className} role="img" aria-label="SafeDrive">
      <path
        d="M32 3 55 11.5v18.2c0 14.6-9.7 25.6-23 31.3C18.7 55.3 9 44.3 9 29.7V11.5Z"
        fill="#E5322D"
      />
      <path
        d="M15.5 33.5h9l3.6-9.5 6.2 19 4.2-12.5 2.6 3h7.4"
        fill="none"
        stroke="#fff"
        strokeWidth="4.4"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

/** Mark + "SafeDrive" wordmark (Archivo Black). */
export function Wordmark({ sub, className = '' }: { sub?: string; className?: string }) {
  return (
    <span className={`flex items-center gap-2.5 ${className}`}>
      <LogoMark className="size-9 shrink-0" />
      <span className="leading-none">
        <span className="block font-display text-[1.3rem] font-black tracking-[-0.03em] text-ink">
          Safe<span className="text-signal">Drive</span>
        </span>
        {sub && <span className="mt-1 block text-2xs font-medium text-muted">{sub}</span>}
      </span>
    </span>
  );
}
