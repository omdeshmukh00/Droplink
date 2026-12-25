"use client";

import React, { useState, useEffect, Suspense } from 'react';
import Link from 'next/link';
import { useSearchParams, useRouter } from 'next/navigation';
import axios from 'axios';
import {
  ShieldCheck,
  CheckCircle2,
  AlertCircle,
  Loader2,
  ArrowRight,
  ArrowLeft,
  Eye,
  EyeOff,
} from 'lucide-react';
import { Container } from '@/components/Container';
import { getApiUrl } from '@/config/api';

const ADMIN_TOKEN_KEY = 'droplink_admin_token';

interface InviteDetails {
  email: string;
  role: string;
  invitedBy: string;
  status: string;
  expiresAt: string;
}

function extractAxiosError(err: unknown, fallback: string): string {
  if (axios.isAxiosError(err)) {
    const msg = err.response?.data?.message || err.response?.data?.error?.message;
    if (typeof msg === 'string' && msg.trim()) return msg;
    if (err.message) return err.message;
  }
  if (err instanceof Error && err.message) return err.message;
  return fallback;
}

function AcceptInviteContent() {
  const searchParams = useSearchParams();
  const router = useRouter();
  const token = (searchParams.get('token') || '').trim();

  const [invite, setInvite] = useState<InviteDetails | null>(null);
  const [loading, setLoading] = useState(true);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [showConfirmPassword, setShowConfirmPassword] = useState(false);
  const [submitting, setSubmitting] = useState(false);

  useEffect(() => {
    let active = true;

    const loadInvite = async () => {
      if (!token) {
        if (active) {
          setErrorMsg('Invitation token is missing from URL.');
          setLoading(false);
        }
        return;
      }

      try {
        const res = await axios.get<{
          success: boolean;
          data?: InviteDetails;
          message?: string;
        }>(`${getApiUrl()}/admin/invites/${encodeURIComponent(token)}`, {
          timeout: 8000,
        });

        if (!res.data?.success || !res.data?.data) {
          throw new Error(res.data?.message || 'Invitation is invalid or expired.');
        }

        if (active) {
          setInvite(res.data.data);
          setLoading(false);
        }
      } catch (err) {
        if (active) {
          setErrorMsg(extractAxiosError(err, 'Unable to load invitation details.'));
          setLoading(false);
        }
      }
    };

    loadInvite();
    return () => {
      active = false;
    };
  }, [token]);

  const handleAccept = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg(null);

    if (password.length < 8) {
      setErrorMsg('Password must be at least 8 characters.');
      return;
    }
    if (password !== confirmPassword) {
      setErrorMsg('Passwords do not match.');
      return;
    }

    setSubmitting(true);
    try {
      const res = await axios.post<{
        success: boolean;
        data?: { token?: string };
        message?: string;
      }>(`${getApiUrl()}/admin/invites/${encodeURIComponent(token)}/accept`, {
        password,
      });

      const jwtToken = res.data?.data?.token;
      if (!res.data?.success || !jwtToken) {
        throw new Error(res.data?.message || 'Failed to accept invitation.');
      }

      if (typeof window !== 'undefined') {
        localStorage.setItem(ADMIN_TOKEN_KEY, jwtToken);
      }
      router.replace('/admin');
    } catch (err) {
      setErrorMsg(extractAxiosError(err, 'Failed to accept invitation.'));
    } finally {
      setSubmitting(false);
    }
  };

  if (loading) {
    return (
      <Container maxWidth="sm" className="py-16">
        <div className="bg-white rounded-3xl border border-slate-200 shadow-md p-10 flex flex-col items-center gap-3 text-slate-500">
          <Loader2 className="w-7 h-7 animate-spin text-blue-600" />
          <p className="text-sm font-semibold">Validating invitation...</p>
        </div>
      </Container>
    );
  }

  return (
    <Container maxWidth="sm" className="py-10">
      <div className="bg-white rounded-3xl border border-slate-200 shadow-xl p-6 sm:p-8 space-y-6">
        <div className="text-center space-y-2">
          <div className="w-14 h-14 rounded-2xl bg-emerald-50 text-emerald-600 border border-emerald-200 flex items-center justify-center mx-auto">
            <ShieldCheck className="w-7 h-7" />
          </div>
          <h1 className="text-2xl font-extrabold text-slate-900">
            DropLink Admin Invitation
          </h1>
          <p className="text-xs sm:text-sm text-slate-500">
            Set a password to accept your delegated administrator role.
          </p>
        </div>

        {errorMsg && (
          <div className="flex items-start gap-2.5 rounded-2xl bg-red-50 border border-red-200 px-3.5 py-2.5 text-xs text-red-700 font-medium">
            <AlertCircle className="w-4 h-4 shrink-0 mt-0.5 text-red-500" />
            <span>{errorMsg}</span>
          </div>
        )}

        {invite && (
          <form onSubmit={handleAccept} className="space-y-4">
            <div className="rounded-2xl bg-slate-50 border border-slate-200 p-4 space-y-2 text-xs">
              <div className="flex items-center justify-between">
                <span className="text-slate-500 font-semibold">Invited Email</span>
                <span className="font-extrabold text-slate-900">{invite.email}</span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-slate-500 font-semibold">Assigned Role</span>
                <span className="px-2.5 py-0.5 rounded-full bg-blue-100 text-blue-800 font-extrabold uppercase tracking-wider">
                  {invite.role}
                </span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-slate-500 font-semibold">Invited By</span>
                <span className="font-semibold text-slate-700">{invite.invitedBy}</span>
              </div>
            </div>

            <div className="space-y-1.5">
              <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                Create Password (min 8 chars)
              </label>
              <div className="relative">
                <input
                  type={showPassword ? 'text' : 'password'}
                  required
                  minLength={8}
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  placeholder="Choose a strong password"
                  className="w-full rounded-xl border border-slate-300 bg-slate-50 pl-3.5 pr-11 py-2.5 text-sm text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
                />
                <button
                  type="button"
                  onClick={() => setShowPassword((prev) => !prev)}
                  aria-label={showPassword ? 'Hide password' : 'Show password'}
                  className="absolute right-2.5 top-1/2 -translate-y-1/2 p-1.5 rounded-lg text-slate-400 hover:text-slate-700 hover:bg-slate-200/60 transition-colors cursor-pointer"
                >
                  {showPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                </button>
              </div>
            </div>

            <div className="space-y-1.5">
              <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                Confirm Password
              </label>
              <div className="relative">
                <input
                  type={showConfirmPassword ? 'text' : 'password'}
                  required
                  minLength={8}
                  value={confirmPassword}
                  onChange={(e) => setConfirmPassword(e.target.value)}
                  placeholder="Repeat password"
                  className="w-full rounded-xl border border-slate-300 bg-slate-50 pl-3.5 pr-11 py-2.5 text-sm text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
                />
                <button
                  type="button"
                  onClick={() => setShowConfirmPassword((prev) => !prev)}
                  aria-label={showConfirmPassword ? 'Hide confirm password' : 'Show confirm password'}
                  className="absolute right-2.5 top-1/2 -translate-y-1/2 p-1.5 rounded-lg text-slate-400 hover:text-slate-700 hover:bg-slate-200/60 transition-colors cursor-pointer"
                >
                  {showConfirmPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                </button>
              </div>
            </div>

            <button
              type="submit"
              disabled={submitting}
              className="w-full bg-emerald-600 hover:bg-emerald-700 disabled:opacity-50 text-white font-bold py-3 px-4 rounded-2xl text-sm flex items-center justify-center gap-2 transition-colors cursor-pointer"
            >
              {submitting ? (
                <Loader2 className="w-4 h-4 animate-spin" />
              ) : (
                <>
                  <CheckCircle2 className="w-4 h-4" />
                  <span>Accept Role &amp; Open Admin Portal</span>
                  <ArrowRight className="w-4 h-4" />
                </>
              )}
            </button>
          </form>
        )}

        <div className="pt-2 border-t border-slate-100 text-center">
          <Link
            href="/admin/login"
            className="text-xs font-semibold text-slate-500 hover:text-slate-800 inline-flex items-center gap-1"
          >
            <ArrowLeft className="w-3.5 h-3.5" />
            <span>Go to Admin Sign In</span>
          </Link>
        </div>
      </div>
    </Container>
  );
}

export default function AcceptInvitePage() {
  return (
    <Suspense
      fallback={
        <Container maxWidth="sm" className="py-16">
          <div className="bg-white rounded-3xl border border-slate-200 p-10 text-center text-sm text-slate-500">
            Loading invitation...
          </div>
        </Container>
      }
    >
      <AcceptInviteContent />
    </Suspense>
  );
}
