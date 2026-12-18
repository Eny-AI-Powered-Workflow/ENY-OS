// /home/obed/Documents/Eny_consulting/Eny_consulting/frontend/components/StudentPayments.tsx
'use client'

import { useEffect, useState } from 'react'
import { CalendarDays, Check, Copy, CreditCard } from 'lucide-react'
import { API_TIMEOUTS, describeHttpError, fetchWithTimeout, getProviderErrorMessage } from '@/lib/api'
import { usePermissions } from '@/lib/permissions'
import { supabase } from '@/lib/supabaseClient'

type Provider = 'ghl' | 'paystack'
type PaymentRecord = {
  transaction_id: string | null
  customer_id: string | null
  provider: Provider
  amount_minor: number | null
  currency: string
  status: string
  action: string | null
  transaction_date: string | null
  reference: string | null
  customer_name: string | null
  customer_email: string | null
}
type PaymentVerification = {
  reference: string
  verification_status: 'verified' | 'not_confirmed'
  provider_status: string
  reviewer_id: string
  created_at: string | null
}
type StudentPaymentsProps = {
  enableVerification?: boolean
}
type ProviderState = {
  records: PaymentRecord[]
  page: number
  hasMore: boolean
  loading: boolean
  message: string | null
}

const initialProviderState: ProviderState = {
  records: [],
  page: 0,
  hasMore: false,
  loading: true,
  message: null,
}

async function loadPaymentVerifications(references: string[], accessToken?: string): Promise<Record<string, PaymentVerification>> {
  if (references.length === 0) return {}
  const params = new URLSearchParams()
  references.forEach((reference) => params.append('references', reference))
  const response = await fetchWithTimeout(
    `${process.env.NEXT_PUBLIC_API_URL}/api/v1/business-support/payments/verification-status?${params}`,
    {
      headers: accessToken ? { Authorization: `Bearer ${accessToken}` } : {},
      credentials: 'include',
    },
    API_TIMEOUTS.standard,
  )
  if (!response.ok) throw new Error(await describeHttpError(response, 'Payment verification history is unavailable.'))
  const payload = await response.json() as { verifications: Record<string, PaymentVerification> }
  return payload.verifications ?? {}
}

function formatCurrencyAmount(amountMinor: number | null, currency: string) {
  if (amountMinor === null) return 'Unavailable'
  const value = amountMinor / 100
  try {
    return new Intl.NumberFormat('en-US', {
      style: 'currency',
      currency,
    }).format(value)
  } catch {
    return `${currency} ${value.toFixed(2)}`
  }
}

function formatAmount(record: PaymentRecord) {
  return formatCurrencyAmount(record.amount_minor, record.currency)
}

function formatDate(value: string | null) {
  if (!value) return 'Date unavailable'
  const date = new Date(value)
  return Number.isNaN(date.getTime()) ? 'Date unavailable' : date.toLocaleString()
}

function parsePaymentStatus(status: string, action: string | null) {
  const details = `${status} ${action ?? ''}`
  const statusText = status.split('{', 1)[0].trim().replace(/[_-]+/g, ' ').toLowerCase()
  const brand = details.match(/["']?brand["']?\s*:\s*["']([^"']+)["']/i)?.[1]?.trim()
  const last4 = details.match(/["']?last4["']?\s*:\s*["']?(\d{4})["']?/i)?.[1]
  const actionText = action && !action.includes('{')
    ? action.trim().replace(/[_-]+/g, ' ').replace(/\s+/g, ' ')
    : null

  if (/^(succeeded|success|successful|paid|completed|captured)$/.test(statusText)) {
    return { label: 'Succeeded', tone: 'success' as const, brand, last4, actionText }
  }
  if (/pending|processing|in progress|queued/.test(statusText)) {
    return { label: 'Pending', tone: 'pending' as const, brand, last4, actionText }
  }
  if (/failed|failure|declined|reversed|cancelled|canceled|voided/.test(statusText)) {
    return { label: 'Failed', tone: 'failed' as const, brand, last4, actionText }
  }
  if (/refunded/.test(statusText)) {
    return { label: 'Refunded', tone: 'neutral' as const, brand, last4, actionText }
  }

  const label = statusText
    ? statusText.replace(/\b\w/g, (letter) => letter.toUpperCase())
    : 'Unknown'
  return { label, tone: 'neutral' as const, brand, last4, actionText }
}

export default function StudentPayments({ enableVerification = false }: StudentPaymentsProps) {
  const { can } = usePermissions()
  const canReadGHL = can('payments:ghl:read')
  const canReadPaystack = can('payments:paystack:read')
  const canVerify = enableVerification && can('payments:verify')
  const [fromDate, setFromDate] = useState('')
  const [toDate, setToDate] = useState('')
  const [appliedRange, setAppliedRange] = useState({ from: '', to: '' })
  const [providers, setProviders] = useState<Record<Provider, ProviderState>>({
    ghl: initialProviderState,
    paystack: initialProviderState,
  })
  const [verifications, setVerifications] = useState<Record<string, PaymentVerification>>({})
  const [verificationErrors, setVerificationErrors] = useState<Record<string, string>>({})
  const [verifyingReferences, setVerifyingReferences] = useState<string[]>([])
  const [retryKeys, setRetryKeys] = useState<Record<string, string>>({})
  const [copiedReference, setCopiedReference] = useState<string | null>(null)
  const [copyErrorReference, setCopyErrorReference] = useState<string | null>(null)

  useEffect(() => {
    let cancelled = false

    async function load(provider: Provider, page: number, append: boolean) {
      setProviders((current) => ({
        ...current,
        [provider]: { ...current[provider], loading: true, message: null },
      }))
      try {
        const { data: { session } } = await supabase.auth.getSession()
        const params = new URLSearchParams({ page: String(page), per_page: '25' })
        if (appliedRange.from) params.set('from_date', appliedRange.from)
        if (appliedRange.to) params.set('to_date', appliedRange.to)
        const response = await fetchWithTimeout(
          `${process.env.NEXT_PUBLIC_API_URL}/api/v1/student-success/payments/${provider}?${params}`,
          {
            headers: session?.access_token ? { Authorization: `Bearer ${session.access_token}` } : {},
            credentials: 'include',
          },
          API_TIMEOUTS.standard,
        )
        const payload = await response.json()
        if (!response.ok) {
          const message = response.status === 403
            ? 'Permission not granted'
            : getProviderErrorMessage(payload, provider) || 'Payment data is unavailable'
          throw new Error(message)
        }
        if (cancelled) return
        setProviders((current) => ({
          ...current,
          [provider]: {
            records: append ? [...current[provider].records, ...(payload.records ?? [])] : (payload.records ?? []),
            page: payload.page ?? page,
            hasMore: Boolean(payload.has_more),
            loading: false,
            message: null,
          },
        }))
        if (provider === 'paystack' && canVerify) {
          try {
            const statuses = await loadPaymentVerifications(
              (payload.records ?? []).map((record: PaymentRecord) => record.reference).filter((reference: string | null): reference is string => Boolean(reference)),
              session?.access_token,
            )
            if (!cancelled) setVerifications((current) => ({ ...current, ...statuses }))
          } catch {
            if (!cancelled) setVerificationErrors((current) => ({ ...current, _list: 'Verification history is unavailable.' }))
          }
        }
      } catch (error) {
        if (cancelled) return
        setProviders((current) => ({
          ...current,
          [provider]: {
            ...current[provider],
            loading: false,
            message: error instanceof Error ? error.message : 'Payment data is unavailable',
          },
        }))
      }
    }

    setProviders({
      ghl: { ...initialProviderState, records: [], page: 0 },
      paystack: { ...initialProviderState, records: [], page: 0 },
    })
    if (canReadGHL) void load('ghl', 1, false)
    if (canReadPaystack) void load('paystack', 1, false)

    return () => {
      cancelled = true
    }
  }, [appliedRange, canReadGHL, canReadPaystack, canVerify])

  async function confirmPaystackPayment(reference: string) {
    if (!canVerify) return
    setVerifyingReferences((current) => [...current, reference])
    setVerificationErrors((current) => ({ ...current, [reference]: '' }))
    const idempotencyKey = retryKeys[reference] ?? crypto.randomUUID()
    setRetryKeys((current) => ({ ...current, [reference]: idempotencyKey }))
    try {
      const { data: { session } } = await supabase.auth.getSession()
      const response = await fetchWithTimeout(
        `${process.env.NEXT_PUBLIC_API_URL}/api/v1/business-support/payments/verify`,
        {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            ...(session?.access_token ? { Authorization: `Bearer ${session.access_token}` } : {}),
          },
          credentials: 'include',
          body: JSON.stringify({ reference, idempotency_key: idempotencyKey }),
        },
        API_TIMEOUTS.standard,
      )
      if (!response.ok) throw new Error(await describeHttpError(response, 'Paystack could not confirm this payment.'))
      const payload = await response.json() as { verification: PaymentVerification }
      setVerifications((current) => ({ ...current, [reference]: payload.verification }))
      setRetryKeys((current) => {
        const next = { ...current }
        delete next[reference]
        return next
      })
    } catch (error) {
      setVerificationErrors((current) => ({
        ...current,
        [reference]: error instanceof Error ? error.message : 'Paystack could not confirm this payment.',
      }))
    } finally {
      setVerifyingReferences((current) => current.filter((item) => item !== reference))
    }
  }

  async function copyPaymentReference(reference: string) {
    try {
      if (!navigator.clipboard?.writeText) throw new Error('Clipboard access is unavailable.')
      await navigator.clipboard.writeText(reference)
      setCopiedReference(reference)
      setCopyErrorReference(null)
    } catch {
      setCopiedReference(null)
      setCopyErrorReference(reference)
    }
  }

  const loadedRecords = [...providers.ghl.records, ...providers.paystack.records]
  const successfulCount = loadedRecords.filter(
    (record) => parsePaymentStatus(record.status, record.action).tone === 'success',
  ).length
  const volumeByProviderCurrency = loadedRecords.reduce<Record<string, { provider: Provider; currency: string; amountMinor: number }>>((totals, record) => {
    if (record.amount_minor !== null) {
      const key = `${record.provider}:${record.currency}`
      const current = totals[key]
      totals[key] = {
        provider: record.provider,
        currency: record.currency,
        amountMinor: (current?.amountMinor ?? 0) + record.amount_minor,
      }
    }
    return totals
  }, {})

  function renderProvider(provider: Provider, title: string, note: string) {
    const state = providers[provider]
    return (
      <section className="mt-5 min-w-0 overflow-hidden rounded-xl border border-[#E2E8F0] bg-white shadow-sm" aria-labelledby={`${provider}-payments-title`}>
        <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-200 px-4 py-4 sm:px-5">
          <div>
            <h3 id={`${provider}-payments-title`} className="text-base font-semibold tracking-tight text-slate-950">{title}</h3>
            <p className="mt-1 text-xs text-slate-600">{note}</p>
          </div>
          {state.loading && state.records.length > 0 && (
            <span role="status" className="text-xs font-medium text-slate-600">Updating records...</span>
          )}
        </div>
        {state.loading && state.records.length === 0 ? (
          <p role="status" className="px-5 py-8 text-sm text-slate-700">Loading provider records...</p>
        ) : state.message ? (
          <p role="alert" className="px-5 py-8 text-sm font-medium text-rose-900">{state.message}</p>
        ) : state.records.length === 0 ? (
          <p role="status" className="px-5 py-8 text-sm text-slate-700">No provider records in this date range.</p>
        ) : (
          <div className="overflow-x-auto">
            <table aria-label={`${title} payment records`} className={`w-full ${canVerify ? 'min-w-[920px]' : 'min-w-[760px]'} border-collapse text-left text-sm`}>
              <thead className="bg-[#F8FAFC]">
                <tr className="border-b border-slate-200 text-[11px] uppercase tracking-[0.12em] text-slate-700">
                  <th scope="col" className="px-4 py-3 font-semibold sm:px-5">Date</th>
                  <th scope="col" className="px-4 py-3 font-semibold">Customer</th>
                  <th scope="col" className="px-4 py-3 font-semibold">Reference</th>
                  <th scope="col" className="px-4 py-3 font-semibold">Status</th>
                  <th scope="col" className="px-4 py-3 text-right font-semibold">Amount</th>
                  {canVerify && <th scope="col" className="px-4 py-3 font-semibold">Payment review</th>}
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {state.records.map((record, index) => {
                  const status = parsePaymentStatus(record.status, record.action)
                  const reference = record.reference || record.transaction_id
                  const statusClass = status.tone === 'success'
                    ? 'bg-emerald-100 text-emerald-950'
                    : status.tone === 'pending'
                      ? 'bg-amber-100 text-amber-950'
                      : status.tone === 'failed'
                        ? 'bg-rose-100 text-rose-950'
                        : 'bg-slate-100 text-slate-800'

                  return (
                    <tr
                      key={`${provider}-${record.transaction_id ?? record.reference ?? index}`}
                      className="transition-colors hover:bg-slate-50"
                    >
                      <td className="whitespace-nowrap px-4 py-4 text-sm tabular-nums text-slate-700 sm:px-5">
                        {formatDate(record.transaction_date)}
                      </td>
                      <td className="px-4 py-4">
                        <span className="block font-medium text-slate-950">
                          {record.customer_name || (record.customer_id ? `Customer ${record.customer_id}` : 'Name unavailable')}
                        </span>
                        <span className="mt-1 block text-xs text-slate-600">{record.customer_email || 'Email unavailable'}</span>
                      </td>
                      <td className="px-4 py-4">
                        <div className="flex max-w-[260px] items-center gap-2">
                          <span className="truncate font-mono text-xs text-slate-700">{reference || 'Unavailable'}</span>
                          {reference && (
                            <button
                              type="button"
                              onClick={() => void copyPaymentReference(reference)}
                              aria-label={copiedReference === reference ? 'Payment reference copied' : 'Copy payment reference'}
                              title={copiedReference === reference ? 'Copied' : 'Copy reference'}
                              className="inline-flex h-7 w-7 shrink-0 items-center justify-center rounded-md text-slate-600 transition-colors hover:bg-slate-100 hover:text-slate-950 focus-visible:outline focus-visible:outline-2 focus-visible:outline-indigo-700"
                            >
                              {copiedReference === reference
                                ? <Check aria-hidden="true" className="h-4 w-4 text-emerald-800" />
                                : <Copy aria-hidden="true" className="h-4 w-4" />}
                            </button>
                          )}
                        </div>
                      </td>
                      <td className="px-4 py-4">
                        <div className="flex min-w-[170px] flex-col items-start gap-1.5">
                          <span className={`inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 text-xs font-semibold ${statusClass}`}>
                            <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full bg-current" />
                            {status.label}
                          </span>
                          {(status.brand || status.last4 || status.actionText) && (
                            <span className="inline-flex items-center gap-1.5 text-xs text-slate-700">
                              <CreditCard aria-hidden="true" className="h-3.5 w-3.5 text-slate-500" />
                              {status.brand && <span className="capitalize">{status.brand}</span>}
                              {status.last4 && <span className="font-mono tabular-nums">•••• {status.last4}</span>}
                              {!status.brand && !status.last4 && status.actionText && <span className="capitalize">{status.actionText}</span>}
                            </span>
                          )}
                        </div>
                      </td>
                      <td className="whitespace-nowrap px-4 py-4 text-right font-semibold tabular-nums text-slate-950">
                        {formatAmount(record)} <span className="text-xs font-medium text-slate-600">{record.currency}</span>
                      </td>
                      {canVerify && (
                        <td className="px-4 py-4 text-xs text-slate-700">
                          {provider === 'paystack' && record.reference ? (
                            <div className="grid justify-items-start gap-1.5">
                              <span className="font-medium text-slate-800">
                                {verifications[record.reference]
                                  ? `${verifications[record.reference].verification_status === 'verified' ? 'Confirmed paid' : 'Not confirmed'} by Paystack (${verifications[record.reference].provider_status})`
                                  : 'Not yet verified'}
                              </span>
                              {verifications[record.reference]?.created_at && (
                                <span className="text-[11px] text-slate-600">
                                  Reviewed {formatDate(verifications[record.reference].created_at)}
                                </span>
                              )}
                              <button
                                type="button"
                                disabled={verifyingReferences.includes(record.reference)}
                                onClick={() => void confirmPaystackPayment(record.reference as string)}
                                className="rounded-lg border border-emerald-800 px-2.5 py-1.5 text-xs font-semibold text-emerald-950 transition-colors hover:bg-emerald-50 disabled:cursor-not-allowed disabled:opacity-60"
                              >
                                {verifyingReferences.includes(record.reference) ? 'Checking...' : 'Confirm with Paystack'}
                              </button>
                              {verificationErrors[record.reference] && <span role="alert" className="max-w-48 text-rose-900">{verificationErrors[record.reference]}</span>}
                            </div>
                          ) : provider === 'ghl' ? 'GHL payment record · read-only' : 'Provider reference unavailable'}
                        </td>
                      )}
                    </tr>
                  )
                })}
              </tbody>
            </table>
          </div>
        )}
        {state.hasMore && !state.message && (
          <button
            type="button"
            disabled={state.loading}
            onClick={() => {
              setProviders((current) => ({
                ...current,
                [provider]: { ...current[provider], loading: true },
              }))
              const nextPage = state.page + 1
              const params = new URLSearchParams({ page: String(nextPage), per_page: '25' })
              if (appliedRange.from) params.set('from_date', appliedRange.from)
              if (appliedRange.to) params.set('to_date', appliedRange.to)
              void supabase.auth.getSession().then(async ({ data: { session } }) => {
                const response = await fetch(
                  `${process.env.NEXT_PUBLIC_API_URL}/api/v1/student-success/payments/${provider}?${params}`,
                  { headers: session?.access_token ? { Authorization: `Bearer ${session.access_token}` } : {}, credentials: 'include' },
                )
                const payload = await response.json()
                if (!response.ok) {
                  throw new Error(
                    response.status === 403
                      ? 'Permission not granted'
                      : getProviderErrorMessage(payload, provider) || 'Payment data is unavailable',
                  )
                }
                setProviders((current) => ({
                  ...current,
                  [provider]: {
                    records: [...current[provider].records, ...(payload.records ?? [])],
                    page: payload.page ?? nextPage,
                    hasMore: Boolean(payload.has_more),
                    loading: false,
                    message: null,
                  },
                }))
                if (provider === 'paystack' && canVerify) {
                  const statuses = await loadPaymentVerifications(
                    (payload.records ?? []).map((record: PaymentRecord) => record.reference).filter((reference: string | null): reference is string => Boolean(reference)),
                    session?.access_token,
                  )
                  setVerifications((current) => ({ ...current, ...statuses }))
                }
              }).catch((error: unknown) => setProviders((current) => ({
                ...current,
                [provider]: {
                  ...current[provider],
                  loading: false,
                  message: error instanceof Error ? error.message : 'Payment data is unavailable',
                },
              })))
            }}
            className="mx-4 mb-4 mt-3 rounded-lg border border-slate-300 bg-white px-3.5 py-2 text-sm font-semibold text-slate-800 transition-colors hover:bg-slate-50 disabled:cursor-not-allowed disabled:opacity-60 sm:mx-5"
          >
            {state.loading ? 'Loading...' : 'Load more'}
          </button>
        )}
      </section>
    )
  }

  function applyDateRange(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setAppliedRange({ from: fromDate, to: toDate })
  }

  if (!canReadGHL && !canReadPaystack) return null

  return (
    <section
      aria-labelledby="student-payments-title"
      className="student-payments space-y-5 rounded-2xl border border-[#E2E8F0] bg-[#F8FAFC] p-4 text-slate-950 shadow-sm sm:p-6"
    >
      <header className="border-b border-slate-200 pb-5">
        <div className="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between">
          <div>
            <p className="text-[11px] font-semibold uppercase tracking-[0.16em] text-indigo-800">Revenue operations</p>
            <h2 id="student-payments-title" className="mt-1 text-2xl font-semibold tracking-tight text-slate-950 sm:text-3xl">
              Provider Payment Records
            </h2>
            <p className="mt-2 max-w-2xl text-sm leading-6 text-slate-700">
              Provider-reported transactions. Business Support remains responsible for payment verification.
            </p>
          </div>
          <span className="inline-flex shrink-0 items-center gap-2 self-start rounded-full border border-slate-300 bg-white px-3 py-1.5 text-xs font-semibold text-slate-800 shadow-sm">
            <span aria-hidden="true" className="h-2 w-2 rounded-full bg-emerald-700" />
            Live operations
          </span>
        </div>

        <div className="mt-5 grid gap-3 sm:grid-cols-3">
          <article className="rounded-xl border border-slate-200 bg-white px-4 py-3.5">
            <p className="text-xs font-medium text-slate-700">Total volume</p>
            <div className="mt-2 flex min-h-7 flex-wrap items-center gap-x-3 gap-y-1 text-base font-semibold tabular-nums text-slate-950">
              {Object.values(volumeByProviderCurrency).length > 0
                ? Object.values(volumeByProviderCurrency).map(({ provider, currency, amountMinor }) => (
                  <span key={`${provider}-${currency}`}>
                    <span className="text-xs font-medium text-slate-700">{provider.toUpperCase()} · </span>
                    {formatCurrencyAmount(amountMinor, currency)} <span className="text-xs font-medium text-slate-600">{currency}</span>
                  </span>
                ))
                : '—'}
            </div>
            <p className="mt-1 text-xs text-slate-600">Loaded records; grouped by provider and currency</p>
          </article>
          <article className="rounded-xl border border-slate-200 bg-white px-4 py-3.5">
            <p className="text-xs font-medium text-slate-700">Successful transactions</p>
            <p className="mt-2 text-2xl font-semibold tabular-nums text-slate-950">{successfulCount}</p>
            <p className="mt-1 text-xs text-slate-600">Of {loadedRecords.length} loaded records</p>
          </article>
          <article className="rounded-xl border border-slate-200 bg-white px-4 py-3.5">
            <p className="text-xs font-medium text-slate-700">Transactions loaded</p>
            <p className="mt-2 text-2xl font-semibold tabular-nums text-slate-950">{loadedRecords.length}</p>
            <p className="mt-1 text-xs text-slate-600">Provider records in this view</p>
          </article>
        </div>

        <form
          onSubmit={applyDateRange}
          className="mt-5 flex flex-col gap-3 rounded-xl border border-slate-200 bg-white p-3 sm:flex-row sm:items-end sm:justify-between sm:p-4"
        >
          <div className="flex items-center gap-2 text-sm font-semibold text-slate-800 sm:self-start">
            <CalendarDays aria-hidden="true" className="h-4 w-4 text-slate-600" />
            Filter by date
          </div>
          <div className="grid flex-1 gap-3 sm:max-w-2xl sm:grid-cols-[1fr_1fr_auto]">
            <label className="grid gap-1.5 text-xs font-semibold text-slate-700">
              From
              <input
                type="date"
                value={fromDate}
                onChange={(event) => setFromDate(event.target.value)}
                className="h-10 w-full rounded-lg border border-slate-300 bg-white px-3 text-sm font-normal text-slate-950 shadow-sm focus:border-indigo-700 focus:outline-none focus:ring-2 focus:ring-indigo-100"
              />
            </label>
            <label className="grid gap-1.5 text-xs font-semibold text-slate-700">
              To
              <input
                type="date"
                value={toDate}
                onChange={(event) => setToDate(event.target.value)}
                className="h-10 w-full rounded-lg border border-slate-300 bg-white px-3 text-sm font-normal text-slate-950 shadow-sm focus:border-indigo-700 focus:outline-none focus:ring-2 focus:ring-indigo-100"
              />
            </label>
            <button
              type="submit"
              className="h-10 self-end rounded-lg bg-slate-950 px-5 text-sm font-semibold text-white shadow-sm transition-colors hover:bg-slate-800 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-indigo-700"
            >
              Apply
            </button>
          </div>
        </form>
        {copyErrorReference && (
          <p role="status" className="mt-3 text-xs font-medium text-rose-900">
            Clipboard access failed. Select and copy the reference manually.
          </p>
        )}
      </header>
      {canReadGHL && renderProvider('ghl', 'GHL transactions', 'Original provider currency shown.')}
      {canReadPaystack && renderProvider('paystack', 'Paystack transactions', 'Only NGN transactions shown; amounts are not combined.')}
    </section>
  )
}
