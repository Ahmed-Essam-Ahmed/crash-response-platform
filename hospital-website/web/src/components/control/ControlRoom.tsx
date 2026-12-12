import { useEffect, useMemo, useRef, useState } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { Activity, Building2, LogOut, Search, Siren } from 'lucide-react';
import * as api from '../../api';
import type { DemoHospital } from '../../api';
import { useAuth } from '../../auth';
import { LogoMark } from '../Logo';

const POLL_MS = 3000;

/** DEMO ONLY: every hospital in the registry with its live case counts.
 *  One click opens that hospital's console (and the bar there brings you back). */
export function ControlRoom() {
  const { openAsHospital, signOut, session } = useAuth();
  const [rows, setRows] = useState<DemoHospital[] | null>(null);
  const [summary, setSummary] = useState({ active_cases: 0, waiting_cases: 0 });
  const [error, setError] = useState<string | null>(null);
  const [query, setQuery] = useState('');
  const [gov, setGov] = useState('');
  const [busyOnly, setBusyOnly] = useState(false);
  const [opening, setOpening] = useState<string | null>(null);

  useEffect(() => {
    let alive = true;
    const load = async () => {
      try {
        const [next, sum] = await Promise.all([api.demoHospitals(), api.demoSummary()]);
        if (alive) {
          setRows(next);
          setSummary(sum);
          setError(null);
        }
      } catch (e) {
        if (alive) setError(e instanceof Error ? e.message : 'Cannot load hospitals');
      }
    };
    void load();
    const timer = window.setInterval(load, POLL_MS);
    return () => {
      alive = false;
      window.clearInterval(timer);
    };
  }, []);

  const governorates = useMemo(
    () => Array.from(new Set((rows ?? []).map((r) => r.governorate).filter(Boolean))).sort(),
    [rows],
  );

  const shown = useMemo(() => {
    const q = query.trim().toLowerCase();
    return (rows ?? []).filter(
      (r) =>
        (!q || r.name.toLowerCase().includes(q) || r.code.toLowerCase().includes(q)) &&
        (!gov || r.governorate === gov) &&
        (!busyOnly || r.active_cases + r.pending_offers > 0),
    );
  }, [rows, query, gov, busyOnly]);

  const totals = useMemo(() => {
    const all = rows ?? [];
    return {
      hospitals: all.length,
      active: summary.active_cases,
      waiting: summary.waiting_cases,
      busy: all.filter((r) => r.active_cases + r.pending_offers > 0).length,
    };
  }, [rows, summary]);

  const open = async (code: string) => {
    setOpening(code);
    try {
      await openAsHospital(code);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not open that hospital');
      setOpening(null);
    }
  };

  return (
    <div className="min-h-dvh bg-bg">
      <header className="sticky top-0 z-30 border-b border-line bg-surface/85 backdrop-blur-2xl">
        <div className="mx-auto flex max-w-[100rem] flex-wrap items-center gap-3 px-4 py-3 sm:px-6">
          <LogoMark className="size-10 shrink-0" />
          <div className="min-w-0 leading-tight">
            <p className="font-display text-[length:var(--text-lg)] font-extrabold tracking-tight">
              Control room
            </p>
            <p className="truncate text-xs text-muted">
              Every hospital, live · {session?.user.email}
            </p>
          </div>
          <span className="rounded-[0.375rem] bg-ink px-2 py-1 text-2xs font-black tracking-widest text-bg">
            DEMO
          </span>
          <button
            type="button"
            onClick={() => void signOut()}
            className="ml-auto inline-flex h-10 items-center gap-2 rounded-[0.625rem] border border-line bg-surface px-3 text-sm font-medium text-muted transition-colors hover:text-ink"
          >
            <LogOut className="size-4" aria-hidden /> Sign out
          </button>
        </div>
      </header>

      <main className="mx-auto max-w-[100rem] px-4 py-5 sm:px-6">
        <section className="grid grid-cols-2 gap-3 md:grid-cols-4" aria-label="Totals">
          <Stat label="Hospitals" value={totals.hospitals} />
          <Stat label="Active cases" value={totals.active} hot={totals.active > 0} />
          <Stat label="Waiting for a hospital" value={totals.waiting} hot={totals.waiting > 0} />
          <Stat label="Hospitals with cases" value={totals.busy} />
        </section>

        <section className="mt-5 flex flex-wrap items-center gap-2" aria-label="Filters">
          <label className="relative min-w-[14rem] flex-1">
            <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted" aria-hidden />
            <input
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder="Search hospital or code"
              className="h-11 w-full rounded-[0.625rem] border border-line bg-surface pl-9 pr-3 text-sm outline-none focus:border-[var(--ink)]"
            />
          </label>
          <select
            value={gov}
            onChange={(e) => setGov(e.target.value)}
            aria-label="Governorate"
            className="h-11 rounded-[0.625rem] border border-line bg-surface px-3 text-sm"
          >
            <option value="">All governorates</option>
            {governorates.map((g) => (
              <option key={g} value={g}>
                {g}
              </option>
            ))}
          </select>
          <button
            type="button"
            aria-pressed={busyOnly}
            onClick={() => setBusyOnly((v) => !v)}
            className={`inline-flex h-11 items-center gap-2 rounded-[0.625rem] border px-3 text-sm font-semibold transition-colors ${
              busyOnly ? 'border-transparent bg-signal text-signal-fg' : 'border-line bg-surface text-ink-soft'
            }`}
          >
            <Activity className="size-4" aria-hidden /> With cases only
          </button>
        </section>

        {error && (
          <p role="alert" className="mt-4 rounded-[0.625rem] bg-signal-soft px-4 py-3 text-sm text-signal-ink">
            {error}
          </p>
        )}

        {rows === null ? (
          <p className="mt-10 text-center text-sm text-muted">Loading hospitals…</p>
        ) : (
          <>
            <p className="mt-4 text-xs text-muted">
              {shown.length} of {rows.length} · busiest first · updates every {POLL_MS / 1000} s
            </p>
            <ul className="mt-2 grid grid-cols-1 gap-2.5 sm:grid-cols-2 lg:grid-cols-3 2xl:grid-cols-4">
              {shown.map((h) => (
                <HospitalTile key={h.code} h={h} opening={opening === h.code} onOpen={() => void open(h.code)} />
              ))}
            </ul>
            {shown.length === 0 && <p className="mt-10 text-center text-sm text-muted">No hospital matches.</p>}
          </>
        )}
      </main>
    </div>
  );
}

function Stat({ label, value, hot = false }: { label: string; value: number; hot?: boolean }) {
  return (
    <div className={`rounded-[0.625rem] border p-4 ${hot ? 'border-transparent bg-signal text-signal-fg' : 'border-line bg-surface'}`}>
      <p className={`text-xs font-medium ${hot ? 'opacity-90' : 'text-muted'}`}>{label}</p>
      <Count value={value} className="mt-1 block font-display text-[length:var(--text-2xl)] font-extrabold tnum" />
    </div>
  );
}

/** A number that pops when it changes. */
function Count({ value, className }: { value: number; className?: string }) {
  const reduce = useReducedMotion();
  return (
    <span className={`relative inline-block overflow-hidden ${className ?? ''}`} aria-live="polite">
      <AnimatePresence mode="popLayout" initial={false}>
        <motion.span
          key={value}
          className="inline-block"
          initial={reduce ? false : { y: '-70%', opacity: 0 }}
          animate={{ y: 0, opacity: 1 }}
          exit={reduce ? undefined : { y: '70%', opacity: 0 }}
          transition={{ duration: 0.35, ease: [0.22, 1, 0.36, 1] }}
        >
          {value}
        </motion.span>
      </AnimatePresence>
    </span>
  );
}

function HospitalTile({ h, opening, onOpen }: { h: DemoHospital; opening: boolean; onOpen: () => void }) {
  const busy = h.active_cases + h.pending_offers > 0;
  const prev = useRef(h.active_cases + h.pending_offers);
  const [flash, setFlash] = useState(false);
  useEffect(() => {
    const now = h.active_cases + h.pending_offers;
    if (now > prev.current) {
      setFlash(true);
      const t = window.setTimeout(() => setFlash(false), 1600);
      prev.current = now;
      return () => window.clearTimeout(t);
    }
    prev.current = now;
    return undefined;
  }, [h.active_cases, h.pending_offers]);

  return (
    <li>
      <button
        type="button"
        onClick={onOpen}
        disabled={opening}
        className={`group flex w-full items-center gap-3 rounded-[0.625rem] border p-3 text-left transition-[border-color,box-shadow,transform] duration-200 hover:-translate-y-0.5 hover:shadow-[var(--shadow-lift)] ${
          busy ? 'border-[var(--signal)] bg-signal-soft' : 'border-line bg-surface'
        } ${flash ? 'ring-4 ring-[var(--signal)]/40' : ''}`}
      >
        <span
          className={`grid size-12 shrink-0 place-items-center rounded-[0.5rem] ${
            busy ? 'bg-signal text-signal-fg' : 'bg-surface-3 text-muted'
          }`}
        >
          {busy ? (
            <Count value={h.active_cases + h.pending_offers} className="font-display text-xl font-extrabold tnum" />
          ) : (
            <Building2 className="size-5" aria-hidden />
          )}
        </span>
        <span className="min-w-0 flex-1">
          <span className="block truncate text-sm font-semibold">{h.name}</span>
          <span className="block truncate text-xs text-muted">
            {h.governorate || '—'} · Level {h.trauma_level} · {h.code}
          </span>
          {busy && (
            <span className="mt-0.5 block text-xs font-semibold text-signal-ink">
              {h.active_cases} active{h.pending_offers ? ` · ${h.pending_offers} waiting` : ''}
            </span>
          )}
        </span>
        <span className="shrink-0 text-xs font-semibold text-muted group-hover:text-ink">
          {opening ? 'Opening…' : 'Open →'}
        </span>
      </button>
    </li>
  );
}

/** Sign-in page entry, rendered only when the backend says demo mode is on. */
export function ControlRoomEntry() {
  const { signIn } = useAuth();
  const [email, setEmail] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let alive = true;
    void api.demoStatus().then((e) => alive && setEmail(e));
    return () => {
      alive = false;
    };
  }, []);

  if (!email) return null;
  return (
    <div className="mt-5">
      <button
        type="button"
        disabled={busy}
        onClick={async () => {
          setBusy(true);
          setError(null);
          try {
            await signIn(email, api.DEMO_CONTROL_PASSWORD);
          } catch (e) {
            setError(e instanceof Error ? e.message : 'Sign in failed');
            setBusy(false);
          }
        }}
        className="flex w-full items-center justify-center gap-2 rounded-[0.625rem] bg-ink px-4 py-3 text-sm font-bold text-bg transition-opacity hover:opacity-90"
      >
        <Siren className="size-4" aria-hidden />
        {busy ? 'Opening…' : 'Open demo control room'}
      </button>
      {error && <p role="alert" className="mt-2 text-center text-xs text-signal-ink">{error}</p>}
    </div>
  );
}
