// /home/obed/Documents/Eny_consulting/Eny_consulting/frontend/app/auth/callback/page.tsx
'use client'

import { useEffect, useState } from 'react'
import { useRouter } from 'next/navigation'
import { supabase } from '@/lib/supabaseClient'

export default function AuthCallbackPage() {
  const router = useRouter()
  const [error, setError] = useState<string | null>(null)
  const [passwordFlow, setPasswordFlow] = useState<'invite' | 'recovery' | null>(null)
  const [passwordFlowReady, setPasswordFlowReady] = useState(false)
  const [password, setPassword] = useState('')
  const [confirmPassword, setConfirmPassword] = useState('')
  const [savingPassword, setSavingPassword] = useState(false)
  const [passwordSaved, setPasswordSaved] = useState(false)

  useEffect(() => {
    let active = true

    const redirectByRole = async (accessToken: string) => {
      const response = await fetch(`${process.env.NEXT_PUBLIC_API_URL}/api/v1/auth/me`, {
        headers: { Authorization: `Bearer ${accessToken}` },
      })
      if (!response.ok) {
        throw new Error(`Unable to verify account access (${response.status})`)
      }

      const data = await response.json()
      if (!Array.isArray(data.roles)) {
        throw new Error('The account roles response was invalid')
      }
      router.replace(data.roles.length > 0 ? '/dashboard' : '/pending-approval')
    }

    const completeSignIn = async () => {
      const url = new URL(window.location.href)
      const hashParams = new URLSearchParams(url.hash.slice(1))
      const linkType = url.searchParams.get('type') ?? hashParams.get('type')
      const flowParameter = url.searchParams.get('flow')
      const requestedFlow = flowParameter === 'invite' || flowParameter === 'recovery'
        ? flowParameter
        : linkType === 'invite' || linkType === 'recovery'
          ? linkType
          : null
      const tokenHash = url.searchParams.get('token_hash')

      if (requestedFlow && active) setPasswordFlow(requestedFlow)

      if (tokenHash && (linkType === 'invite' || linkType === 'recovery')) {
        window.history.replaceState(null, '', `/auth/callback?flow=${linkType}`)
        const { error: verifyError } = await supabase.auth.verifyOtp({
          token_hash: tokenHash,
          type: linkType,
        })
        if (verifyError) throw verifyError
      }

      const { data: { session }, error: sessionError } = await supabase.auth.getSession()
      if (sessionError) throw sessionError
      if (!session) {
        if (requestedFlow) {
          throw new Error(requestedFlow === 'invite'
            ? 'This invitation link is invalid or expired. Ask the administrator to send a new invitation.'
            : 'This reset link is invalid or expired. Request another from Forgot password.')
        }
        router.replace('/login')
        return
      }

      if (requestedFlow) {
        window.history.replaceState(null, '', `/auth/callback?flow=${requestedFlow}`)
        if (active) setPasswordFlowReady(true)
        return
      }

      await redirectByRole(session.access_token)
    }

    completeSignIn().catch((cause: unknown) => {
      console.error('Unable to complete sign-in:', cause)
      if (active) {
        setError(cause instanceof Error ? cause.message : 'Unable to complete sign-in')
      }
    })

    return () => {
      active = false
    }
  }, [router])

  async function handleSetPassword(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setError(null)
    if (password !== confirmPassword) {
      setError('The passwords do not match.')
      return
    }

    setSavingPassword(true)
    try {
      const { error: updateError } = await supabase.auth.updateUser({ password })
      if (updateError) throw updateError
      setPasswordSaved(true)

      const { data: { session }, error: sessionError } = await supabase.auth.getSession()
      if (sessionError) throw sessionError
      if (!session) {
        throw new Error(passwordFlow === 'invite'
          ? 'Your invitation session expired. Ask the administrator to send a new invitation.'
          : 'Your reset session expired. Request another link from Forgot password.')
      }

      const response = await fetch(`${process.env.NEXT_PUBLIC_API_URL}/api/v1/auth/me`, {
        headers: { Authorization: `Bearer ${session.access_token}` },
      })
      if (!response.ok) {
        throw new Error(`Unable to verify account access (${response.status})`)
      }

      const data = await response.json()
      if (!Array.isArray(data.roles)) {
        throw new Error('The account roles response was invalid')
      }
      router.replace(data.roles.length > 0 ? '/dashboard' : '/pending-approval')
    } catch (cause) {
      console.error('Unable to complete password setup:', cause)
      setError(cause instanceof Error ? cause.message : 'Unable to complete password setup')
    } finally {
      setSavingPassword(false)
    }
  }

  return (
    <main className="flex min-h-screen items-center justify-center bg-[#050816] px-4 text-white">
      <div className="w-full max-w-md rounded-3xl border border-white/10 bg-white/5 p-8 text-center shadow-2xl">
        {passwordSaved && error ? (
          <>
            <h1 className="text-xl font-semibold">Your password was updated</h1>
            <p role="status" className="mt-3 text-sm text-slate-300">
              We couldn&apos;t verify workspace access right now. Sign in with your new password; your account may still be pending CEO role approval.
            </p>
            <button
              type="button"
              onClick={() => router.replace('/login')}
              className="mt-6 rounded-xl bg-violet-600 px-5 py-3 text-sm font-semibold hover:bg-violet-500"
            >
              Return to sign in
            </button>
          </>
        ) : passwordFlow && passwordFlowReady && !passwordSaved ? (
          <>
            <h1 className="text-xl font-semibold">
              {passwordFlow === 'invite' ? 'Set your ENY OS password' : 'Reset your ENY OS password'}
            </h1>
            <p className="mt-3 text-sm text-slate-300">
              {passwordFlow === 'invite'
                ? 'Your invitation is verified. Choose a password to finish setting up your account.'
                : 'Choose a new password for your account.'}
            </p>
            {error && <p role="alert" className="mt-4 text-sm text-rose-200">{error}</p>}
            <form onSubmit={handleSetPassword} className="mt-6 space-y-4 text-left">
              <label className="block text-sm font-medium text-slate-200">
                New password (at least 12 characters)
                <input
                  type="password"
                  autoComplete="new-password"
                  required
                  minLength={12}
                  value={password}
                  onChange={(event) => setPassword(event.target.value)}
                  className="mt-2 w-full rounded-xl border border-white/15 bg-slate-950/70 px-4 py-3 text-white focus:border-violet-400 focus:outline-none"
                />
              </label>
              <label className="block text-sm font-medium text-slate-200">
                Confirm password
                <input
                  type="password"
                  autoComplete="new-password"
                  required
                  minLength={12}
                  value={confirmPassword}
                  onChange={(event) => setConfirmPassword(event.target.value)}
                  className="mt-2 w-full rounded-xl border border-white/15 bg-slate-950/70 px-4 py-3 text-white focus:border-violet-400 focus:outline-none"
                />
              </label>
              <button
                type="submit"
                disabled={savingPassword}
                className="w-full rounded-xl bg-violet-600 px-5 py-3 text-sm font-semibold hover:bg-violet-500 disabled:cursor-not-allowed disabled:opacity-60"
              >
                {savingPassword
                  ? 'Saving password...'
                  : passwordFlow === 'invite'
                    ? 'Set password and continue'
                    : 'Save new password'}
              </button>
            </form>
          </>
        ) : error ? (
          <>
            <h1 className="text-xl font-semibold">
              {passwordFlow === 'recovery'
                ? 'Password reset link could not be verified'
                : passwordFlow === 'invite'
                  ? 'Invitation could not be verified'
                  : 'Sign-in could not be completed'}
            </h1>
            <p className="mt-3 text-sm text-rose-200">{error}</p>
            <button
              type="button"
              onClick={() => router.replace('/login')}
              className="mt-6 rounded-xl bg-violet-600 px-5 py-3 text-sm font-semibold hover:bg-violet-500"
            >
              Return to sign in
            </button>
          </>
        ) : (
          <>
            <div className="mx-auto mb-4 h-8 w-8 animate-spin rounded-full border-2 border-violet-300 border-t-transparent" />
            <h1 className="text-xl font-semibold">
              {passwordFlow === 'recovery'
                ? 'Verifying your password reset'
                : passwordFlow === 'invite'
                  ? 'Verifying your invitation'
                  : 'Signing you in'}
            </h1>
            <p className="mt-2 text-sm text-slate-300">
              {passwordFlow ? 'Please wait while we verify your secure link...' : 'Verifying your account access...'}
            </p>
          </>
        )}
      </div>
    </main>
  )
}
