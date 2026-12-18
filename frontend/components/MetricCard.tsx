import type { ReactNode } from 'react'

const accentStyles = {
  violet: {
    ring: 'border-violet-500/20 bg-violet-500/10 text-violet-200',
    lightRing: 'border-violet-200 bg-violet-50 text-violet-800',
    glow: 'from-violet-500/20 via-violet-500/5 to-transparent',
  },
  emerald: {
    ring: 'border-emerald-500/20 bg-emerald-500/10 text-emerald-200',
    lightRing: 'border-emerald-200 bg-emerald-50 text-emerald-800',
    glow: 'from-emerald-500/20 via-emerald-500/5 to-transparent',
  },
  amber: {
    ring: 'border-amber-500/20 bg-amber-500/10 text-amber-200',
    lightRing: 'border-amber-200 bg-amber-50 text-amber-900',
    glow: 'from-amber-500/20 via-amber-500/5 to-transparent',
  },
  sky: {
    ring: 'border-sky-500/20 bg-sky-500/10 text-sky-200',
    lightRing: 'border-sky-200 bg-sky-50 text-sky-800',
    glow: 'from-sky-500/20 via-sky-500/5 to-transparent',
  },
  rose: {
    ring: 'border-rose-500/20 bg-rose-500/10 text-rose-200',
    lightRing: 'border-rose-200 bg-rose-50 text-rose-800',
    glow: 'from-rose-500/20 via-rose-500/5 to-transparent',
  },
} as const

type MetricCardProps = {
  title: string
  value: string | number | null
  helper?: string
  icon: ReactNode
  accent?: keyof typeof accentStyles
  appearance?: 'dark' | 'light'
  status?: 'live' | 'loading' | 'unavailable'
}

export function MetricCard({
  title,
  value,
  helper,
  icon,
  accent = 'violet',
  appearance = 'dark',
  status,
}: MetricCardProps) {
  const palette = accentStyles[accent]
  const displayValue = value === null || value === undefined ? 'Not tracked' : value
  const isLight = appearance === 'light'
  const isUnavailable = status === 'unavailable'
    || String(displayValue).toLowerCase() === 'unavailable'
    || String(displayValue).toLowerCase() === 'not tracked'
  const statusLabel = status ?? (isUnavailable ? 'pending' : 'live')

  return (
    <div className={`group relative flex h-full min-h-[160px] flex-col overflow-hidden rounded-2xl border p-4 transition-all duration-200 hover:-translate-y-0.5 sm:p-5 ${
      isLight
        ? 'border-slate-200 bg-white shadow-sm hover:border-slate-300 hover:shadow-md'
        : 'border-slate-800/90 bg-slate-900/80 shadow-[0_18px_38px_rgba(15,23,42,0.3)] hover:border-slate-600 hover:bg-slate-900/95'
    }`}>
      {!isLight && <div className={`absolute inset-x-0 top-0 h-20 bg-gradient-to-br ${palette.glow}`} />}

      <div className="relative flex h-full flex-col">
        <div className="flex items-start justify-between gap-3">
          <div className="min-w-0 flex-1">
            <p className={`truncate text-[0.68rem] font-semibold uppercase tracking-[0.16em] ${isLight ? 'text-slate-700' : 'text-slate-400'}`}>{title}</p>
            {isLight && isUnavailable ? (
              <span className="mt-3 inline-flex max-w-full items-center gap-1.5 rounded-full border border-amber-200 bg-amber-50 px-3 py-1.5 text-sm font-semibold text-amber-950">
                <span aria-hidden="true" className="h-1.5 w-1.5 shrink-0 rounded-full bg-amber-800" />
                <span className="truncate">{displayValue}</span>
              </span>
            ) : (
              <p className={`mt-3 break-words font-semibold tracking-tight ${
                isLight
                  ? `text-slate-950 ${typeof displayValue === 'number' ? 'text-3xl tabular-nums' : 'text-xl sm:text-2xl'}`
                  : `font-black tracking-[-0.06em] ${displayValue === 'Not tracked' ? 'text-lg text-slate-500' : 'text-2xl text-white sm:text-[2rem]'}`
              }`}>
                {displayValue}
              </p>
            )}
          </div>

          <div className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-xl border ${
            isLight ? palette.lightRing : palette.ring
          }`}>
            <span className="text-base leading-none sm:text-lg">{icon}</span>
          </div>
        </div>

        {helper && (
          <div className={`mt-auto flex items-center justify-between gap-2 border-t pt-3 text-[11px] ${
            isLight ? 'border-slate-200 text-slate-700' : 'border-slate-800/90 text-slate-400'
          }`}>
            <span className="truncate">{helper}</span>
            <span className={`inline-flex shrink-0 items-center gap-1.5 rounded-full border px-2 py-1 text-[9px] font-semibold uppercase tracking-[0.14em] ${
              isLight
                ? statusLabel === 'live'
                  ? 'border-emerald-200 bg-emerald-50 text-emerald-950'
                  : statusLabel === 'loading'
                    ? 'border-sky-200 bg-sky-50 text-sky-950'
                    : 'border-amber-200 bg-amber-50 text-amber-950'
                : 'border-slate-700 bg-slate-800/70 text-slate-300'
            }`}>
              {isLight && <span aria-hidden="true" className={`h-1.5 w-1.5 rounded-full ${
                statusLabel === 'live' ? 'bg-emerald-800' : statusLabel === 'loading' ? 'bg-sky-800' : 'bg-amber-800'
              }`} />}
              {isLight ? statusLabel : displayValue === 'Not tracked' ? 'Pending' : 'Live'}
            </span>
          </div>
        )}
      </div>
    </div>
  )
}
