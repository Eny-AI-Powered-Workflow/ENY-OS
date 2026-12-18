'use client';

import { useEffect, useState } from 'react';
import { Card, CardHeader, CardContent } from '@/components/ui/card';
import { AlertTriangle, BookOpenCheck } from 'lucide-react';
import { API_TIMEOUTS, describeHttpError, fetchWithTimeout, getProviderErrorMessage } from '@/lib/api';
import { supabase } from '@/lib/supabaseClient';

type StudentProgressData = {
  activeStudents: number | null
  programSheetMatches: number | null
  attendanceReported: number | null
  assignmentsReported: number | null
  capstonesReported: number | null
}

export default function StudentProgress({ offerId }: { offerId: string }) {
  const [progressData, setProgressData] = useState({
    activeStudents: null,
    programSheetMatches: null,
    attendanceReported: null,
    assignmentsReported: null,
    capstonesReported: null,
  } as StudentProgressData);
  const [programSheetStatus, setProgramSheetStatus] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const fetchProgressData = async () => {
    try {
      setLoading(true);
      setError(null);

      const { data: { session } } = await supabase.auth.getSession();
      const headers: HeadersInit = { 'Content-Type': 'application/json' };
      if (session?.access_token) {
        headers.Authorization = `Bearer ${session.access_token}`;
      }

      const params = new URLSearchParams({ offer_id: offerId });
      const res = await fetchWithTimeout(
        `${process.env.NEXT_PUBLIC_API_URL}/api/v1/student-success/progress?${params}`,
        { headers, credentials: 'include' },
        API_TIMEOUTS.standard,
      );

      if (!res.ok) {
        const payload = await res.json().catch(() => ({}));
        if (res.status === 401) {
          setError('Your session has expired. Please log in again.');
        } else if (getProviderErrorMessage(payload, 'ghl')) {
          setError(getProviderErrorMessage(payload, 'ghl'));
        } else if (res.status === 403) {
          setError('You do not have permission to view student progress.');
        } else {
          throw new Error(await describeHttpError(res, 'Student progress is unavailable.'));
        }
        return;
      }

      const data = await res.json();
      setProgressData(data.progress || {
        activeStudents: null,
        programSheetMatches: null,
        attendanceReported: null,
        assignmentsReported: null,
        capstonesReported: null,
      });
      setProgramSheetStatus(data.sources?.program_sheet ?? null);
    } catch (err: any) {
      console.error('Error fetching student progress:', err);
      setError(err.message || 'An unknown error occurred');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void fetchProgressData();
  }, [offerId]);

  if (loading) {
    return (
      <Card className="w-full border-slate-200 bg-white text-slate-950 shadow-sm">
        <CardHeader className="flex flex-row items-center gap-3 py-6">
          <BookOpenCheck className="h-5 w-5 text-indigo-800" />
          <div className="text-sm font-medium text-slate-800">Loading Program Sheet coverage...</div>
        </CardHeader>
      </Card>
    );
  }

  if (error) {
    return (
      <Card className="w-full border-slate-200 bg-white text-slate-950 shadow-sm">
        <CardHeader className="flex flex-row items-start gap-3 py-6">
          <AlertTriangle className="mt-0.5 h-5 w-5 text-rose-800" />
          <div>
            <div className="text-sm font-semibold text-rose-950">Student progress unavailable</div>
            <p className="mt-1 text-sm text-slate-700">{error}</p>
          </div>
        </CardHeader>
      </Card>
    );
  }

  const sourceUnavailable = programSheetStatus !== 'connected';
  const sourceLabel = programSheetStatus?.replaceAll('_', ' ') || 'unknown';
  const sourceMessage = programSheetStatus === 'not_configured'
    ? 'Program Sheet is not configured. Coverage values will appear after the approved source is connected.'
    : 'Program Sheet is unavailable. Coverage values will appear when the source connection is restored.';
  const coverageMetrics: [string, number | null][] = [
    ['Active learners', progressData.activeStudents],
    ['Matched Program Sheet rows', progressData.programSheetMatches],
    ['Attendance values', progressData.attendanceReported],
    ['Assignment values', progressData.assignmentsReported],
    ['Capstone values', progressData.capstonesReported],
  ];

  return (
    <Card className="w-full overflow-hidden rounded-2xl border-slate-200 bg-white text-slate-950 shadow-sm">
      <CardHeader className="border-b border-slate-200 px-5 py-5 sm:px-6">
        <div className="flex items-center gap-2.5">
          <span className="flex h-9 w-9 items-center justify-center rounded-xl bg-emerald-50 text-emerald-900">
            <BookOpenCheck aria-hidden="true" className="h-5 w-5" />
          </span>
          <div>
            <h2 className="text-lg font-semibold tracking-tight text-slate-950">Program Sheet coverage</h2>
            <p className="mt-0.5 text-xs text-slate-700">Operational field coverage</p>
          </div>
        </div>
        <p className="mt-3 text-xs leading-5 text-slate-700">Counts show populated source fields, not grades or risk decisions.</p>
      </CardHeader>
      <CardContent className="space-y-4 p-4 sm:p-5">
        {sourceUnavailable ? (
          <div role="status" className="flex items-start gap-2.5 rounded-xl border border-amber-200 bg-amber-50 p-3.5">
            <AlertTriangle aria-hidden="true" className="mt-0.5 h-4 w-4 shrink-0 text-amber-900" />
            <div>
              <p className="text-sm font-semibold text-amber-950">Program Sheet unavailable</p>
              <p className="mt-1 text-xs leading-5 text-amber-950">{sourceMessage}</p>
            </div>
          </div>
        ) : (
          <p className="inline-flex items-center gap-2 rounded-full border border-emerald-200 bg-emerald-50 px-3 py-1.5 text-xs font-semibold capitalize text-emerald-950">
            <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full bg-emerald-800" />
            Program Sheet {sourceLabel}
          </p>
        )}
        <dl className="grid grid-cols-2 gap-3 md:grid-cols-3">
          {coverageMetrics.map(([label, value]) => (
            <div key={label} className="flex min-h-[108px] flex-col rounded-xl border border-slate-200 bg-slate-50 p-4">
              <dt className="text-xs font-medium leading-5 text-slate-700">{label}</dt>
              {typeof value === 'number' ? (
                <dd className="mt-auto pt-3 text-2xl font-semibold tabular-nums text-slate-950">{value.toLocaleString()}</dd>
              ) : (
                <dd className="mt-auto pt-3 text-sm font-medium text-slate-600">Unavailable</dd>
              )}
            </div>
          ))}
        </dl>
      </CardContent>
    </Card>
  );
}
