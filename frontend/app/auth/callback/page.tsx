// /home/obed/Documents/Eny_consulting/Eny_consulting/frontend/app/auth/callback/page.tsx
'use client'

import { useEffect, useState } from 'react'
import { useRouter } from 'next/navigation'
import { supabase } from '@/lib/supabaseClient'

export default function AuthCallbackPage() {
  const router = useRouter()
  const [error, setError] = useState<string | null>(null)
  const [isInvite, setIsInvite] = useState(false)
  const [password, setPassword] = useState('')
  const [confirmPassword, setConfirmPassword] = useState('')
  const [savingPassword, setSavingPassword] = useState(false)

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
      const isInvitation = url.searchParams.get('flow') === 'invite'
        || hashParams.get('type') === 'invite'
      const tokenHash = url.searchParams.get('token_hash')

      if (tokenHash && url.searchParams.get('type') === 'invite') {
        window.history.replaceState(null, '', '/auth/callback?flow=invite')
        const { error: verifyError } = await supabase.auth.verifyOtp({
          token_hash: tokenHash,
          type: 'invite',
        })
        if (verifyError) throw verifyError
      }

      const { data: { session }, error: sessionError } = await supabase.auth.getSession()
      if (sessionError) throw sessionError
      if (!session) {
        router.replace('/login')
        return
      }

      if (isInvitation) {
        window.history.replaceState(null, '', '/auth/callback?flow=invite')
        if (active) setIsInvite(true)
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

      const { data: { session }, error: sessionError } = await supabase.auth.getSession()
      if (sessionError) throw sessionError
      if (!session) throw new Error('Your invitation session expired. Ask the administrator to send a new invitation.')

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
      console.error('Unable to set invitation password:', cause)
      setError(cause instanceof Error ? cause.message : 'Unable to set invitation password')
    } finally {
      setSavingPassword(false)
    }
  }

  return (
    <main className="flex min-h-screen items-center justify-center bg-[#050816] px-4 text-white">
      <div className="w-full max-w-md rounded-3xl border border-white/10 bg-white/5 p-8 text-center shadow-2xl">
        {isInvite ? (
          <>
            <h1 className="text-xl font-semibold">Set your ENY OS password</h1>
            <p className="mt-3 text-sm text-slate-300">
              Your invitation is verified. Choose a password to finish setting up your account.
            </p>
            {error && <p role="alert" className="mt-4 text-sm text-rose-200">{error}</p>}
            <form onSubmit={handleSetPassword} className="mt-6 space-y-4 text-left">
              <label className="block text-sm font-medium text-slate-200">
                New password
                <input
                  type="password"
                  autoComplete="new-password"
                  required
                  minLength={8}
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
                  minLength={8}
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
                {savingPassword ? 'Setting password...' : 'Set password and continue'}
              </button>
            </form>
          </>
        ) : error ? (
          <>
            <h1 className="text-xl font-semibold">Sign-in could not be completed</h1>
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
            <h1 className="text-xl font-semibold">Signing you in</h1>
            <p className="mt-2 text-sm text-slate-300">Verifying your account access...</p>
          </>
        )}
      </div>
    </main>
  )
}
