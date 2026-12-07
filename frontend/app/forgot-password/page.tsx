// C:\Users\Melody\Documents\ENY-OS\frontend\app\forgot-password\page.tsx
'use client'

import { useState, type FormEvent } from 'react'
import Link from 'next/link'
import { supabase } from '@/lib/supabaseClient'

export default function ForgotPasswordPage() {
  const [email, setEmail] = useState('')
  const [sending, setSending] = useState(false)
  const [submitted, setSubmitted] = useState(false)
  const [error, setError] = useState<string | null>(null)

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setSending(true)
    setError(null)

    try {
      const siteUrl = process.env.NEXT_PUBLIC_SITE_URL || window.location.origin
      const redirectTo = `${siteUrl.replace(/\/+$/, '')}/auth/callback?flow=recovery`
      const { error: resetError } = await supabase.auth.resetPasswordForEmail(email.trim(), { redirectTo })
      if (resetError) throw resetError
      setSubmitted(true)
    } catch (cause) {
      console.error('Unable to request a password reset:', cause)
      setError('We could not send a reset link right now. Please try again later or contact your administrator.')
    } finally {
      setSending(false)
    }
  }

  return (
    <main className="flex min-h-screen items-center justify-center bg-[#142238] px-4 py-10 text-white">
      <section className="w-full max-w-md rounded-2xl border border-white/10 bg-[#101b2d] p-6 shadow-2xl sm:p-8">
        <p className="text-xs font-semibold uppercase tracking-[0.2em] text-[#f0ca79]">ENY OS account</p>
        <h1 className="mt-3 text-2xl font-bold">Reset your password</h1>

        {submitted ? (
          <div role="status" aria-live="polite">
            <p className="mt-4 text-sm leading-6 text-slate-300">
              If an account exists for that email, we&apos;ve sent a password reset link. Check your inbox and spam folder.
            </p>
            <Link
              href="/login"
              className="mt-6 inline-flex min-h-11 w-full items-center justify-center rounded-xl bg-[#e2b75e] px-4 text-sm font-semibold text-[#142238] hover:bg-[#f0ca79]"
            >
              Return to sign in
            </Link>
          </div>
        ) : (
          <>
            <p className="mt-3 text-sm leading-6 text-slate-300">
              Enter the email address for your ENY OS account. We&apos;ll email you a secure link to choose a new password.
            </p>
            <form onSubmit={handleSubmit} className="mt-6 space-y-4">
              <label htmlFor="reset-email" className="block text-sm font-medium text-slate-200">
                Email address
              </label>
              <input
                id="reset-email"
                type="email"
                autoComplete="email"
                required
                maxLength={254}
                value={email}
                onChange={(event) => setEmail(event.target.value)}
                className="w-full rounded-xl border border-white/15 bg-slate-950/70 px-4 py-3 text-sm text-white focus:border-[#e2b75e] focus:outline-none focus:ring-2 focus:ring-[#e2b75e]/30"
                placeholder="you@enyconsulting.com"
              />
              {error && <p role="alert" className="text-sm text-rose-200">{error}</p>}
              <button
                type="submit"
                disabled={sending}
                className="min-h-11 w-full rounded-xl bg-[#e2b75e] px-4 text-sm font-semibold text-[#142238] hover:bg-[#f0ca79] disabled:cursor-not-allowed disabled:opacity-60"
              >
                {sending ? 'Sending link...' : 'Send reset link'}
              </button>
            </form>
            <Link href="/login" className="mt-5 inline-block text-sm font-medium text-[#f0ca79] hover:text-white">
              Back to sign in
            </Link>
          </>
        )}
      </section>
    </main>
  )
}
