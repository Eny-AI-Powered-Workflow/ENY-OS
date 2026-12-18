// /home/obed/Documents/Eny_consulting/Eny_consulting/frontend/app/dashboard/student-success/page.tsx
'use client'

import { useCallback, useEffect, useState } from 'react'
import {
  AlertCircle,
  ArrowDown,
  BookOpenCheck,
  CircleDollarSign,
  GraduationCap,
  RefreshCw,
  UsersRound,
} from 'lucide-react'
import type { ReactNode } from 'react'
import StudentSuccessMetrics from '@/components/StudentSuccessMetrics'
import StudentList from '@/components/StudentList'
import StudentProgress from '@/components/StudentProgress'
import StudentPayments from '@/components/StudentPayments'
import StudentLifecycleQueue from '@/components/StudentLifecycleQueue'
import { API_TIMEOUTS, describeHttpError, fetchWithTimeout, getProviderErrorMessage } from '@/lib/api'
import { usePermissions } from '@/lib/permissions'
import { supabase } from '@/lib/supabaseClient'

type GHLOffer = { id: string; title: string; currency: string }

export default function StudentSuccessDashboard() {
  const { can } = usePermissions()
  const [offers, setOffers] = useState<GHLOffer[]>([])
  const [selectedOfferId, setSelectedOfferId] = useState('')
  const [loadingOffers, setLoadingOffers] = useState(true)
  const [offerError, setOfferError] = useState<string | null>(null)
  const [programSheetStatus, setProgramSheetStatus] = useState<string | null>(null)

  const loadOffers = useCallback(async () => {
    setLoadingOffers(true)
    setOfferError(null)
    try {
      const { data: { session } } = await supabase.auth.getSession()
      const response = await fetchWithTimeout(
        `${process.env.NEXT_PUBLIC_API_URL}/api/v1/student-success/offers?page=1&per_page=100`,
        {
          headers: session?.access_token
            ? { Authorization: `Bearer ${session.access_token}` }
            : {},
          credentials: 'include',
          cache: 'no-store',
        },
        API_TIMEOUTS.standard,
      )
      if (!response.ok) {
        if (response.status === 401) throw new Error('Your session has expired. Please log in again.')
        if (response.status === 403) throw new Error('You do not have permission to view GHL offers.')
        const providerError = getProviderErrorMessage(await response.json().catch(() => ({})), 'ghl')
        if (providerError) throw new Error(providerError)
        throw new Error(await describeHttpError(response, 'GHL enrollment pipelines are unavailable.'))
      }
      const payload = await response.json() as { offers?: GHLOffer[] }
      const availableOffers = payload.offers ?? []
      setOffers(availableOffers)
      setSelectedOfferId((current) => availableOffers.some((offer) => offer.id === current)
        ? current
        : availableOffers[0]?.id ?? '')
    } catch (error) {
      setOfferError(error instanceof Error ? error.message : 'GHL offers are unavailable.')
    } finally {
      setLoadingOffers(false)
    }
  }, [])

  useEffect(() => {
    void loadOffers()
  }, [loadOffers])

  const selectedOffer = offers.find((offer) => offer.id === selectedOfferId)

  return (
    <main className="min-h-full space-y-7 rounded-3xl bg-[#F8FAFC] px-4 py-5 text-slate-950 sm:px-6 sm:py-7 lg:px-7">
      <header className="relative overflow-hidden rounded-3xl border border-slate-200 bg-white px-5 py-6 shadow-sm sm:px-8 sm:py-8">
        <div className="pointer-events-none absolute -right-10 -top-20 h-72 w-72 rounded-full bg-indigo-100/70 blur-3xl" />
        <div className="relative flex flex-col gap-7 xl:flex-row xl:items-end xl:justify-between">
          <div className="max-w-2xl">
            <div className="flex flex-wrap items-center gap-2.5">
              <span className="inline-flex items-center gap-2 rounded-full border border-indigo-200 bg-indigo-50 px-3 py-1.5 text-xs font-semibold text-indigo-950">
                <GraduationCap aria-hidden="true" className="h-4 w-4" />
                Student Success · Operations
              </span>
              <span className="inline-flex items-center gap-2 rounded-full border border-emerald-200 bg-emerald-50 px-3 py-1.5 text-xs font-semibold text-emerald-950">
                <span aria-hidden="true" className="relative flex h-2 w-2">
                  <span className="absolute inline-flex h-full w-full animate-ping rounded-full bg-emerald-700 opacity-40" />
                  <span className="relative inline-flex h-2 w-2 rounded-full bg-emerald-800" />
                </span>
                Live operations
              </span>
            </div>
            <h1 className="mt-4 text-3xl font-semibold tracking-tight text-slate-950 sm:text-4xl">Learner success, at a glance.</h1>
            <p className="mt-3 max-w-xl text-sm leading-6 text-slate-700">
              Review active enrollment, learner progress and service workflows across the connected student sources.
            </p>
            <div className="mt-5 flex flex-wrap gap-2">
              <SourceBadge
                href="#student-roster"
                icon={<UsersRound className="h-3.5 w-3.5" />}
                label="Roster · GHL"
                status={loadingOffers ? 'loading' : offers.length > 0 && !offerError ? 'live' : 'unavailable'}
              />
              <SourceBadge
                href="#student-progress"
                icon={<BookOpenCheck className="h-3.5 w-3.5" />}
                label="Learning progress · Program Sheet"
                status={programSheetStatus === 'connected' ? 'live' : programSheetStatus ? 'unavailable' : 'loading'}
              />
              <SourceBadge
                href="#student-payments"
                icon={<CircleDollarSign className="h-3.5 w-3.5" />}
                label="Payments · GHL / Paystack"
                status="live"
              />
            </div>
          </div>

          <div className="w-full rounded-2xl border border-slate-200 bg-slate-50 p-4 sm:p-5 xl:max-w-sm">
            <div className="flex items-center justify-between gap-3">
              <label htmlFor="active-offer" className="text-xs font-semibold uppercase tracking-wide text-slate-700">
                Active offer
              </label>
              <button
                type="button"
                onClick={() => void loadOffers()}
                disabled={loadingOffers}
                aria-label="Refresh GHL offers"
                className="rounded-lg p-2 text-slate-700 transition hover:bg-white hover:text-slate-950 focus-visible:outline focus-visible:outline-2 focus-visible:outline-indigo-700 disabled:opacity-50"
              >
                <RefreshCw className={`h-4 w-4 ${loadingOffers ? 'animate-spin' : ''}`} />
              </button>
            </div>
            {loadingOffers ? (
              <div role="status" className="mt-3 h-11 animate-pulse rounded-lg border border-slate-200 bg-white" />
            ) : offers.length > 0 ? (
              <select
                id="active-offer"
                value={selectedOfferId}
                onChange={(event) => setSelectedOfferId(event.target.value)}
                className="mt-2 h-11 w-full rounded-lg border border-slate-300 bg-white px-3 text-sm font-medium text-slate-950 shadow-sm outline-none transition focus:border-indigo-700 focus:ring-2 focus:ring-indigo-100"
              >
                {offers.map((offer) => <option key={offer.id} value={offer.id}>{offer.title}</option>)}
              </select>
            ) : (
              <div role={offerError ? 'alert' : 'status'} className="mt-3 rounded-lg border border-amber-200 bg-amber-50 p-3">
                <p className="text-sm text-amber-950">{offerError || 'No active GHL enrollment pipelines were returned.'}</p>
                <button type="button" onClick={() => void loadOffers()} className="mt-2 text-xs font-semibold text-indigo-900 underline-offset-2 hover:underline">
                  Retry offer connection
                </button>
              </div>
            )}
            {selectedOffer && (
              <p className="mt-2 text-xs text-slate-700">
                Reporting on <span className="font-semibold text-slate-950">{selectedOffer.title}</span>
              </p>
            )}
          </div>
        </div>
        <a href="#student-roster" className="relative mt-6 inline-flex items-center gap-1.5 text-xs font-semibold text-indigo-900 hover:text-indigo-700">
          Open learner workspace <ArrowDown className="h-3.5 w-3.5" />
        </a>
      </header>

      {selectedOfferId ? (
        <section aria-label="Selected offer overview" className="space-y-3">
          <SectionHeading eyebrow="Enrollment overview" title="The current learner picture" />
          <StudentSuccessMetrics offerId={selectedOfferId} onProgramSheetStatus={setProgramSheetStatus} />
        </section>
      ) : (
        <section className="flex items-start gap-3 rounded-2xl border border-amber-200 bg-amber-50 p-4">
          <AlertCircle className="mt-0.5 h-5 w-5 shrink-0 text-amber-700" />
          <div>
            <h2 className="text-sm font-semibold text-amber-950">Offer data is not available yet</h2>
            <p className="mt-1 text-xs leading-5 text-amber-900">
              The lifecycle playbook and payment records remain available below. Retry GHL enrollment pipelines to load learner roster and progress data.
            </p>
          </div>
        </section>
      )}

      <section id="student-roster" className="space-y-3 scroll-mt-6">
        <SectionHeading eyebrow="Learner workspace" title="Students and program progress" />
        {selectedOfferId ? (
          <div className="grid items-start gap-5 xl:grid-cols-[1.12fr_0.88fr]">
            <StudentList offerId={selectedOfferId} />
            <div id="student-progress" className="scroll-mt-6">
              <StudentProgress offerId={selectedOfferId} />
            </div>
          </div>
        ) : (
          <div className="rounded-2xl border border-dashed border-slate-300 bg-white px-5 py-8 text-center">
            <UsersRound className="mx-auto h-6 w-6 text-slate-400" />
            <p className="mt-3 text-sm font-semibold text-slate-800">Learner roster is waiting for an active offer</p>
            <p className="mt-1 text-xs text-slate-500">Once GHL enrollment pipelines load, select one to see enrolled learners and progress.</p>
          </div>
        )}
      </section>

      <StudentLifecycleQueue />

      <section id="student-payments" className="scroll-mt-6">
        <StudentPayments />
      </section>
    </main>
  )
}

function SourceBadge({
  href,
  icon,
  label,
  status,
}: {
  href: string
  icon: ReactNode
  label: string
  status: 'live' | 'loading' | 'unavailable'
}) {
  const indicatorClass = status === 'live'
    ? 'bg-emerald-800'
    : status === 'loading'
      ? 'bg-sky-800'
      : 'bg-amber-800'

  return (
    <a
      href={href}
      className="inline-flex items-center gap-2 rounded-full border border-slate-200 bg-white px-3 py-1.5 text-[11px] font-medium text-slate-800 shadow-sm transition hover:border-slate-300 hover:bg-slate-50 focus-visible:outline focus-visible:outline-2 focus-visible:outline-indigo-700"
    >
      <span className="text-slate-700">{icon}</span>
      {label}
      <span aria-label={status} title={status} className={`h-1.5 w-1.5 rounded-full ${indicatorClass}`} />
    </a>
  )
}

function SectionHeading({ eyebrow, title }: { eyebrow: string; title: string }) {
  return (
    <div>
      <p className="text-[10px] font-semibold uppercase tracking-[0.16em] text-indigo-700">{eyebrow}</p>
      <h2 className="mt-1 text-xl font-semibold tracking-tight text-slate-950">{title}</h2>
    </div>
  )
}
