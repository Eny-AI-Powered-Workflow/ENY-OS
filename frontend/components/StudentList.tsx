'use client';

import { useEffect, useState } from 'react';
import { Card, CardHeader, CardTitle, CardContent } from '@/components/ui/card';
import { Check, Copy, GraduationCap, Search } from 'lucide-react';
import { API_TIMEOUTS, describeHttpError, fetchWithTimeout, getProviderErrorMessage } from '@/lib/api';
import { supabase } from '@/lib/supabaseClient';

type Student = {
  id: string
  name: string
  email: string | null
  external_user_id: string | null
  offer_title: string
  offer_status: string
  program_sheet_status: string
  program: string | null
  cohort: string | null
  attendance: string | null
  assignment_status: string | null
  capstone_status: string | null
}

export default function StudentList({ offerId }: { offerId: string }) {
  const [students, setStudents] = useState<Student[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [searchTerm, setSearchTerm] = useState('');
  const [page, setPage] = useState(1);
  const [hasMore, setHasMore] = useState(false);
  const [copiedExternalId, setCopiedExternalId] = useState<string | null>(null);
  const [copyErrorExternalId, setCopyErrorExternalId] = useState<string | null>(null);

  const fetchStudents = async (requestedPage: number, append = false) => {
    try {
      setLoading(true);
      setError(null);

      const { data: { session } } = await supabase.auth.getSession();
      const headers: HeadersInit = { 'Content-Type': 'application/json' };
      if (session?.access_token) {
        headers.Authorization = `Bearer ${session.access_token}`;
      }

      const params = new URLSearchParams({ offer_id: offerId, limit: '25', page: String(requestedPage) });
      if (searchTerm) params.set('search', searchTerm);
      const res = await fetchWithTimeout(
        `${process.env.NEXT_PUBLIC_API_URL}/api/v1/student-success/students?${params}`,
        { headers, credentials: 'include' },
        API_TIMEOUTS.standard,
      );

      if (!res.ok) {
        const payload = await res.json().catch(() => ({}));
        if (res.status === 401) {
          setError('Your session has expired. Please log in again.');
        } else if (getProviderErrorMessage(payload, 'ghl')) {
          setError(getProviderErrorMessage(payload, 'ghl'));
        } else if (res.status === 503 && payload?.detail?.code === 'source_not_configured') {
          setError('Student records are unavailable until the approved source is connected.');
        } else if (res.status === 403) {
          setError('You do not have permission to view student records.');
        } else {
          throw new Error(await describeHttpError(res, 'Student records are unavailable.'));
        }
        return;
      }

      const data = await res.json();
      setStudents((current) => append ? [...current, ...(data.students || [])] : (data.students || []));
      setPage(data.page ?? requestedPage);
      setHasMore(Boolean(data.has_more));
    } catch (err: any) {
      console.error('Error fetching student list:', err);
      setError(err.message || 'An unknown error occurred');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    setStudents([]);
    setPage(1);
    void fetchStudents(1);
  }, [offerId, searchTerm]);

  const handleSearchChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    setSearchTerm(e.target.value);
  };

  async function copyExternalId(externalId: string) {
    try {
      if (!navigator.clipboard?.writeText) throw new Error('Clipboard access is unavailable.')
      await navigator.clipboard.writeText(externalId)
      setCopiedExternalId(externalId)
      setCopyErrorExternalId(null)
    } catch {
      setCopiedExternalId(null)
      setCopyErrorExternalId(externalId)
    }
  }

  function programSheetLabel(status: string) {
    switch (status) {
      case 'matched': return 'Matched'
      case 'not_found': return 'No match'
      case 'ambiguous': return 'Multiple matches'
      case 'not_configured': return 'Unavailable'
      case 'unavailable': return 'Unavailable'
      default: return status.replaceAll('_', ' ')
    }
  }

  function programSheetBadgeClass(status: string) {
    if (status === 'matched') return 'border-emerald-200 bg-emerald-50 text-emerald-950'
    if (status === 'unavailable' || status === 'not_configured') return 'border-amber-200 bg-amber-50 text-amber-950'
    return 'border-slate-200 bg-slate-100 text-slate-800'
  }

  if (loading) {
    return (
      <Card className="w-full border-slate-200 bg-white text-slate-950 shadow-sm">
        <CardHeader className="flex flex-row items-center gap-3 py-6">
          <GraduationCap className="h-5 w-5 text-indigo-800" />
          <CardTitle className="text-sm text-slate-800">Loading students...</CardTitle>
        </CardHeader>
      </Card>
    );
  }

  if (error) {
    return (
      <Card className="w-full border-slate-200 bg-white text-slate-950 shadow-sm">
        <CardHeader className="flex flex-row items-start gap-3 py-6">
          <GraduationCap className="mt-0.5 h-5 w-5 text-rose-800" />
          <div>
            <CardTitle className="text-sm text-rose-950">Student records unavailable</CardTitle>
            <p className="mt-1 text-sm text-slate-700">{error}</p>
          </div>
        </CardHeader>
      </Card>
    );
  }

  if (students.length === 0) {
    return (
      <Card className="w-full border-slate-200 bg-white text-slate-950 shadow-sm">
        <CardHeader className="flex flex-row items-center gap-3 py-6">
          <GraduationCap className="h-5 w-5 text-indigo-800" />
          <CardTitle className="text-sm text-slate-900">No students found</CardTitle>
        </CardHeader>
        {searchTerm && (
          <p className="px-6 pb-6 text-sm text-slate-700">
            No students match "{searchTerm}"
          </p>
        )}
      </Card>
    );
  }

  return (
    <Card className="w-full overflow-hidden rounded-2xl border-slate-200 bg-white text-slate-950 shadow-sm">
      <CardHeader className="border-b border-slate-200 px-5 py-5 sm:px-6">
        <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
          <div className="flex items-center gap-2.5">
            <span className="flex h-9 w-9 items-center justify-center rounded-xl bg-indigo-50 text-indigo-800">
              <GraduationCap aria-hidden="true" className="h-5 w-5" />
            </span>
            <div>
              <h2 className="text-lg font-semibold tracking-tight text-slate-950">Students</h2>
              <p className="mt-0.5 text-xs text-slate-700">Current GHL enrollment pipeline</p>
            </div>
          </div>
          <div className="relative w-full sm:max-w-xs">
            <Search aria-hidden="true" className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-600" />
            <label htmlFor="student-search" className="sr-only">Search students</label>
            <input
              id="student-search"
              type="search"
              placeholder="Search students..."
              value={searchTerm}
              onChange={handleSearchChange}
              className="h-10 w-full rounded-lg border border-slate-300 bg-white pl-9 pr-3 text-sm text-slate-950 placeholder:text-slate-600 shadow-sm outline-none transition focus:border-indigo-700 focus:ring-2 focus:ring-indigo-100"
            />
          </div>
        </div>
        <p className="mt-3 text-xs leading-5 text-slate-700">GHL enrollment records joined to matching Program Sheet fields.</p>
      </CardHeader>
      <CardContent className="space-y-3 p-4 sm:p-5">
        {students.map((student) => (
          <article key={student.id} className="rounded-xl border border-slate-200 bg-white p-4 transition hover:border-slate-300 hover:shadow-sm sm:p-5">
            <div className="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between">
              <div className="flex min-w-0 items-start gap-3">
                <div aria-hidden="true" className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-indigo-200 bg-indigo-50 text-sm font-bold text-indigo-900">
                  {student.name.trim().split(/\s+/).slice(0, 2).map((part) => part.charAt(0)).join('').toUpperCase() || 'S'}
                </div>
                <div className="min-w-0">
                  <h3 className="truncate text-base font-semibold text-slate-950">{student.name}</h3>
                  <p className="mt-0.5 truncate text-sm text-slate-700">{student.email || 'Email unavailable'}</p>
                  {student.external_user_id && (
                    <div className="mt-2 flex flex-wrap items-center gap-1.5 text-xs">
                      <span className="font-medium text-slate-700">External ID</span>
                      <code className="max-w-[220px] truncate rounded-md bg-slate-50 px-1.5 py-1 font-mono text-slate-800">{student.external_user_id}</code>
                      <button
                        type="button"
                        onClick={() => void copyExternalId(student.external_user_id as string)}
                        aria-label={copiedExternalId === student.external_user_id ? 'External ID copied' : 'Copy external ID'}
                        title={copiedExternalId === student.external_user_id ? 'Copied' : 'Copy external ID'}
                        className="inline-flex h-7 w-7 items-center justify-center rounded-md text-slate-700 transition hover:bg-slate-100 hover:text-slate-950 focus-visible:outline focus-visible:outline-2 focus-visible:outline-indigo-700"
                      >
                        {copiedExternalId === student.external_user_id
                          ? <Check aria-hidden="true" className="h-4 w-4 text-emerald-800" />
                          : <Copy aria-hidden="true" className="h-4 w-4" />}
                      </button>
                      {copyErrorExternalId === student.external_user_id && (
                        <span role="status" className="text-rose-900">Copy failed; select the ID to copy it.</span>
                      )}
                    </div>
                  )}
                  <p className="mt-1 text-[11px] text-slate-600">Current GHL enrollment pipeline joined to Program Sheet fields</p>
                </div>
              </div>
              <div className="flex flex-wrap gap-2 sm:justify-end">
                <span className={`inline-flex items-center gap-1.5 rounded-full border px-2.5 py-1 text-xs font-semibold ${
                  ['granted', 'paid'].includes(student.offer_status.toLowerCase())
                    ? 'border-emerald-200 bg-emerald-50 text-emerald-950'
                    : 'border-slate-200 bg-slate-100 text-slate-800'
                }`}>
                  <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full bg-current" />
                  Offer {student.offer_status.replaceAll('_', ' ')}
                </span>
                <span className={`inline-flex items-center gap-1.5 rounded-full border px-2.5 py-1 text-xs font-semibold ${programSheetBadgeClass(student.program_sheet_status)}`}>
                  <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full bg-current" />
                  Program Sheet {programSheetLabel(student.program_sheet_status)}
                </span>
              </div>
            </div>
            <dl className="mt-4 grid grid-cols-2 gap-2 border-t border-slate-200 pt-4 text-sm sm:grid-cols-3 xl:grid-cols-5">
              {[
                ['Program', student.program],
                ['Cohort', student.cohort],
                ['Attendance', student.attendance],
                ['Assignments', student.assignment_status],
                ['Capstone', student.capstone_status],
              ].map(([label, value]) => (
                <div key={label} className="min-w-0 rounded-lg border border-slate-100 bg-slate-50 p-3">
                  <dt className="text-[11px] font-medium text-slate-700">{label}</dt>
                  <dd className={`mt-1 break-words text-sm ${value ? 'font-medium text-slate-950' : 'text-slate-600'}`}>
                    {value || 'Not recorded'}
                  </dd>
                </div>
              ))}
            </dl>
          </article>
        ))}
        {hasMore && (
          <button type="button" disabled={loading} onClick={() => void fetchStudents(page + 1, true)} className="rounded-lg border border-slate-300 bg-white px-3.5 py-2 text-sm font-semibold text-slate-800 transition hover:bg-slate-50 disabled:cursor-not-allowed disabled:opacity-60">
            {loading ? 'Loading...' : 'Load more'}
          </button>
        )}
      </CardContent>
    </Card>
  );
}
