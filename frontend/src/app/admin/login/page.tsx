"use client";

import React, { useState, useEffect } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import axios from 'axios';
import {
  ShieldCheck,
  Lock,
  Mail,
  KeyRound,
  Smartphone,
  ArrowRight,
  Loader2,
  AlertCircle,
  CheckCircle2,
  ArrowLeft,
  Eye,
  EyeOff,
} from 'lucide-react';
import { Container } from '@/components/Container';
import { getApiUrl } from '@/config/api';

type LoginTab = 'password' | 'otp' | 'totp' | 'forgot';

const ADMIN_TOKEN_KEY = 'droplink_admin_token';

function extractAxiosError(err: unknown, fallback: string): string {
  if (axios.isAxiosError(err)) {
    const msg = err.response?.data?.message || err.response?.data?.error?.message;
    if (typeof msg === 'string' && msg.trim()) return msg;
    if (err.message) return err.message;
  }
  if (err instanceof Error && err.message) return err.message;
  return fallback;
}

export default function AdminLoginPage() {
  const router = useRouter();
  const [checkingSession, setCheckingSession] = useState(true);
  const [tab, setTab] = useState<LoginTab>('password');

  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [otp, setOtp] = useState('');
  const [otpSent, setOtpSent] = useState(false);
  const [totpCode, setTotpCode] = useState('');

  const [resetOtpSent, setResetOtpSent] = useState(false);
  const [resetOtp, setResetOtp] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [showNewPassword, setShowNewPassword] = useState(false);

  const [submitting, setSubmitting] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [infoMsg, setInfoMsg] = useState<string | null>(null);

  useEffect(() => {
    let active = true;

    const verifyExistingSession = async () => {
      const token =
        typeof window !== 'undefined' ? localStorage.getItem(ADMIN_TOKEN_KEY) : null;
      if (!token) {
        if (active) setCheckingSession(false);
        return;
      }

      try {
        await axios.get(`${getApiUrl()}/admin/dashboard`, {
          headers: { Authorization: `Bearer ${token}` },
          timeout: 8000,
        });
        if (active) {
          router.replace('/admin');
        }
      } catch {
        if (typeof window !== 'undefined') {
          localStorage.removeItem(ADMIN_TOKEN_KEY);
        }
        if (active) setCheckingSession(false);
      }
    };

    verifyExistingSession();
    return () => {
      active = false;
    };
  }, [router]);

  const switchTab = (next: LoginTab) => {
    setTab(next);
    setErrorMsg(null);
    setInfoMsg(null);
  };

  const completeLogin = (token: string) => {
    if (typeof window !== 'undefined') {
      localStorage.setItem(ADMIN_TOKEN_KEY, token);
    }
    router.replace('/admin');
  };

  const handlePasswordLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg(null);
    setInfoMsg(null);
    setSubmitting(true);
    try {
      const res = await axios.post<{
        success: boolean;
        data?: { token?: string };
        message?: string;
      }>(`${getApiUrl()}/admin/auth/login`, {
        email: email.trim(),
        password,
      });

      const token = res.data?.data?.token;
      if (!res.data?.success || !token) {
        throw new Error(res.data?.message || 'Sign in failed.');
      }
      completeLogin(token);
    } catch (err) {
      setErrorMsg(extractAxiosError(err, 'Invalid credentials.'));
    } finally {
      setSubmitting(false);
    }
  };

  const handleRequestOtp = async () => {
    if (!email.trim()) {
      setErrorMsg('Please enter your admin email first.');
      return;
    }
    setErrorMsg(null);
    setInfoMsg(null);
    setSubmitting(true);
    try {
      const res = await axios.post<{
        success: boolean;
        data?: { sent?: boolean; message?: string };
        message?: string;
      }>(`${getApiUrl()}/admin/auth/request-otp`, {
        email: email.trim(),
      });
      setOtpSent(true);
      setInfoMsg(
        res.data?.data?.message ||
          'If that admin email exists and is active, a 6-digit OTP has been sent.'
      );
    } catch (err) {
      setErrorMsg(extractAxiosError(err, 'Unable to send OTP email.'));
    } finally {
      setSubmitting(false);
    }
  };

  const handleOtpLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg(null);
    setInfoMsg(null);
    setSubmitting(true);
    try {
      const res = await axios.post<{
        success: boolean;
        data?: { token?: string };
        message?: string;
      }>(`${getApiUrl()}/admin/auth/login-otp`, {
        email: email.trim(),
        otp: otp.trim(),
      });
      const token = res.data?.data?.token;
      if (!res.data?.success || !token) {
        throw new Error(res.data?.message || 'OTP verification failed.');
      }
      completeLogin(token);
    } catch (err) {
      setErrorMsg(extractAxiosError(err, 'Invalid or expired OTP.'));
    } finally {
      setSubmitting(false);
    }
  };

  const handleTotpLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg(null);
    setInfoMsg(null);
    setSubmitting(true);
    try {
      const res = await axios.post<{
        success: boolean;
        data?: { token?: string };
        message?: string;
      }>(`${getApiUrl()}/admin/auth/login-totp`, {
        email: email.trim(),
        code: totpCode.trim(),
      });
      const token = res.data?.data?.token;
      if (!res.data?.success || !token) {
        throw new Error(res.data?.message || 'Authenticator verification failed.');
      }
      completeLogin(token);
    } catch (err) {
      setErrorMsg(extractAxiosError(err, 'Invalid authenticator code.'));
    } finally {
      setSubmitting(false);
    }
  };

  const handleForgotSendOtp = async () => {
    if (!email.trim()) {
      setErrorMsg('Enter your registered admin email address first.');
      return;
    }
    setErrorMsg(null);
    setInfoMsg(null);
    setSubmitting(true);
    try {
      const res = await axios.post<{
        success: boolean;
        data?: { message?: string };
      }>(`${getApiUrl()}/admin/auth/forgot-password`, {
        email: email.trim(),
      });
      setResetOtpSent(true);
      setInfoMsg(
        res.data?.data?.message ||
          'Password reset OTP sent via Gmail SMTP if the account exists.'
      );
    } catch (err) {
      setErrorMsg(extractAxiosError(err, 'Failed to request password reset OTP.'));
    } finally {
      setSubmitting(false);
    }
  };

  const handleResetPassword = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg(null);
    setInfoMsg(null);
    setSubmitting(true);
    try {
      const res = await axios.post<{
        success: boolean;
        data?: { message?: string };
      }>(`${getApiUrl()}/admin/auth/reset-password`, {
        email: email.trim(),
        otp: resetOtp.trim(),
        newPassword,
      });
      setInfoMsg(
        res.data?.data?.message || 'Password updated. You can now sign in with it.'
      );
      setResetOtp('');
      setNewPassword('');
      setResetOtpSent(false);
      setTab('password');
    } catch (err) {
      setErrorMsg(extractAxiosError(err, 'Could not reset password.'));
    } finally {
      setSubmitting(false);
    }
  };

  if (checkingSession) {
    return (
      <Container maxWidth="sm" className="py-16">
        <div className="bg-white rounded-3xl border border-slate-200 shadow-md p-10 flex flex-col items-center gap-3 text-slate-500">
          <Loader2 className="w-7 h-7 animate-spin text-blue-600" />
          <p className="text-sm font-semibold">Checking admin session...</p>
        </div>
      </Container>
    );
  }

  return (
    <Container maxWidth="sm" className="py-8 sm:py-12">
      <div className="bg-white rounded-3xl border border-slate-200 shadow-xl p-6 sm:p-8 space-y-6">
        <div className="text-center space-y-2">
          <div className="w-14 h-14 rounded-2xl bg-blue-50 text-blue-600 border border-blue-200 flex items-center justify-center mx-auto">
            <ShieldCheck className="w-7 h-7" />
          </div>
          <h1 className="text-2xl font-extrabold text-slate-900">DropLink Admin Portal</h1>
          <p className="text-xs sm:text-sm text-slate-500">
            Sign in to control DropLink AI, maintenance switches, and admin team roles.
          </p>
        </div>

        {/* Auth Method Selector */}
        {tab !== 'forgot' && (
          <div className="grid grid-cols-3 gap-1.5 bg-slate-100 p-1 rounded-2xl">
            <button
              type="button"
              onClick={() => switchTab('password')}
              className={`py-2 px-2 rounded-xl text-xs font-bold flex items-center justify-center gap-1.5 transition-all cursor-pointer ${
                tab === 'password'
                  ? 'bg-white text-slate-900 shadow-xs'
                  : 'text-slate-600 hover:text-slate-900'
              }`}
            >
              <Lock className="w-3.5 h-3.5" />
              <span>Password</span>
            </button>
            <button
              type="button"
              onClick={() => switchTab('otp')}
              className={`py-2 px-2 rounded-xl text-xs font-bold flex items-center justify-center gap-1.5 transition-all cursor-pointer ${
                tab === 'otp'
                  ? 'bg-white text-slate-900 shadow-xs'
                  : 'text-slate-600 hover:text-slate-900'
              }`}
            >
              <Mail className="w-3.5 h-3.5" />
              <span>Email OTP</span>
            </button>
            <button
              type="button"
              onClick={() => switchTab('totp')}
              className={`py-2 px-2 rounded-xl text-xs font-bold flex items-center justify-center gap-1.5 transition-all cursor-pointer ${
                tab === 'totp'
                  ? 'bg-white text-slate-900 shadow-xs'
                  : 'text-slate-600 hover:text-slate-900'
              }`}
            >
              <Smartphone className="w-3.5 h-3.5" />
              <span>Authenticator</span>
            </button>
          </div>
        )}

        {errorMsg && (
          <div className="flex items-start gap-2.5 rounded-2xl bg-red-50 border border-red-200 px-3.5 py-2.5 text-xs text-red-700 font-medium">
            <AlertCircle className="w-4 h-4 shrink-0 mt-0.5 text-red-500" />
            <span>{errorMsg}</span>
          </div>
        )}

        {infoMsg && (
          <div className="flex items-start gap-2.5 rounded-2xl bg-emerald-50 border border-emerald-200 px-3.5 py-2.5 text-xs text-emerald-800 font-medium">
            <CheckCircle2 className="w-4 h-4 shrink-0 mt-0.5 text-emerald-600" />
            <span>{infoMsg}</span>
          </div>
        )}

        {/* Password Login */}
        {tab === 'password' && (
          <form onSubmit={handlePasswordLogin} className="space-y-4">
            <div className="space-y-1.5">
              <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                Admin Email
              </label>
              <input
                type="email"
                required
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                placeholder="admin@example.com"
                autoComplete="email"
                className="w-full rounded-xl border border-slate-300 bg-slate-50 px-3.5 py-2.5 text-sm text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
              />
            </div>

            <div className="space-y-1.5">
              <div className="flex items-center justify-between">
                <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                  Password
                </label>
                <button
                  type="button"
                  onClick={() => switchTab('forgot')}
                  className="text-xs font-bold text-blue-600 hover:text-blue-700 cursor-pointer"
                >
                  Forgot Password?
                </button>
              </div>
              <div className="relative">
                <input
                  type={showPassword ? 'text' : 'password'}
                  required
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  placeholder="Enter your password"
                  autoComplete="current-password"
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

            <button
              type="submit"
              disabled={submitting}
              className="w-full bg-blue-600 hover:bg-blue-700 disabled:opacity-50 text-white font-bold py-3 px-4 rounded-2xl text-sm flex items-center justify-center gap-2 transition-colors cursor-pointer"
            >
              {submitting ? (
                <Loader2 className="w-4 h-4 animate-spin" />
              ) : (
                <>
                  <span>Sign In</span>
                  <ArrowRight className="w-4 h-4" />
                </>
              )}
            </button>
          </form>
        )}

        {/* Email OTP Login */}
        {tab === 'otp' && (
          <form onSubmit={handleOtpLogin} className="space-y-4">
            <div className="space-y-1.5">
              <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                Admin Email
              </label>
              <div className="flex gap-2">
                <input
                  type="email"
                  required
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  placeholder="admin@example.com"
                  className="flex-1 rounded-xl border border-slate-300 bg-slate-50 px-3.5 py-2.5 text-sm text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
                />
                <button
                  type="button"
                  disabled={submitting}
                  onClick={handleRequestOtp}
                  className="px-3.5 py-2.5 rounded-xl bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold shrink-0 cursor-pointer"
                >
                  {otpSent ? 'Resend OTP' : 'Send OTP'}
                </button>
              </div>
            </div>

            <div className="space-y-1.5">
              <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                6-Digit Email OTP
              </label>
              <input
                type="text"
                inputMode="numeric"
                maxLength={6}
                required
                value={otp}
                onChange={(e) => setOtp(e.target.value.replace(/\D/g, '').slice(0, 6))}
                placeholder="000000"
                className="w-full rounded-xl border border-slate-300 bg-slate-50 px-3.5 py-2.5 text-sm tracking-[0.25em] font-bold text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
              />
            </div>

            <button
              type="submit"
              disabled={submitting || otp.length !== 6}
              className="w-full bg-blue-600 hover:bg-blue-700 disabled:opacity-50 text-white font-bold py-3 px-4 rounded-2xl text-sm flex items-center justify-center gap-2 transition-colors cursor-pointer"
            >
              {submitting ? (
                <Loader2 className="w-4 h-4 animate-spin" />
              ) : (
                <>
                  <KeyRound className="w-4 h-4" />
                  <span>Verify OTP &amp; Sign In</span>
                </>
              )}
            </button>
          </form>
        )}

        {/* Authenticator (TOTP) Login */}
        {tab === 'totp' && (
          <form onSubmit={handleTotpLogin} className="space-y-4">
            <div className="space-y-1.5">
              <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                Admin Email
              </label>
              <input
                type="email"
                required
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                placeholder="admin@example.com"
                className="w-full rounded-xl border border-slate-300 bg-slate-50 px-3.5 py-2.5 text-sm text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
              />
            </div>

            <div className="space-y-1.5">
              <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                Authenticator 6-Digit Code
              </label>
              <input
                type="text"
                inputMode="numeric"
                maxLength={6}
                required
                value={totpCode}
                onChange={(e) => setTotpCode(e.target.value.replace(/\D/g, '').slice(0, 6))}
                placeholder="123456"
                className="w-full rounded-xl border border-slate-300 bg-slate-50 px-3.5 py-2.5 text-sm tracking-[0.25em] font-bold text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
              />
              <p className="text-[11px] text-slate-500">
                Requires an Authenticator app already verified inside your Admin Profile.
              </p>
            </div>

            <button
              type="submit"
              disabled={submitting || totpCode.length !== 6}
              className="w-full bg-blue-600 hover:bg-blue-700 disabled:opacity-50 text-white font-bold py-3 px-4 rounded-2xl text-sm flex items-center justify-center gap-2 transition-colors cursor-pointer"
            >
              {submitting ? (
                <Loader2 className="w-4 h-4 animate-spin" />
              ) : (
                <>
                  <Smartphone className="w-4 h-4" />
                  <span>Verify Code &amp; Sign In</span>
                </>
              )}
            </button>
          </form>
        )}

        {/* Forgot Password Flow */}
        {tab === 'forgot' && (
          <form onSubmit={handleResetPassword} className="space-y-4">
            <div className="flex items-center justify-between">
              <h2 className="text-sm font-extrabold text-slate-900">Reset Password via Email OTP</h2>
              <button
                type="button"
                onClick={() => switchTab('password')}
                className="text-xs font-bold text-slate-500 hover:text-slate-800 inline-flex items-center gap-1 cursor-pointer"
              >
                <ArrowLeft className="w-3.5 h-3.5" />
                <span>Back</span>
              </button>
            </div>

            <div className="space-y-1.5">
              <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                Admin Email
              </label>
              <div className="flex gap-2">
                <input
                  type="email"
                  required
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  placeholder="admin@example.com"
                  className="flex-1 rounded-xl border border-slate-300 bg-slate-50 px-3.5 py-2.5 text-sm text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
                />
                <button
                  type="button"
                  disabled={submitting}
                  onClick={handleForgotSendOtp}
                  className="px-3.5 py-2.5 rounded-xl bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold shrink-0 cursor-pointer"
                >
                  {resetOtpSent ? 'Resend' : 'Send OTP'}
                </button>
              </div>
            </div>

            <div className="space-y-1.5">
              <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                6-Digit Reset OTP
              </label>
              <input
                type="text"
                inputMode="numeric"
                maxLength={6}
                required
                value={resetOtp}
                onChange={(e) => setResetOtp(e.target.value.replace(/\D/g, '').slice(0, 6))}
                placeholder="000000"
                className="w-full rounded-xl border border-slate-300 bg-slate-50 px-3.5 py-2.5 text-sm tracking-[0.25em] font-bold text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
              />
            </div>

            <div className="space-y-1.5">
              <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                New Password (min 8 chars)
              </label>
              <div className="relative">
                <input
                  type={showNewPassword ? 'text' : 'password'}
                  required
                  minLength={8}
                  value={newPassword}
                  onChange={(e) => setNewPassword(e.target.value)}
                  placeholder="Enter new password"
                  className="w-full rounded-xl border border-slate-300 bg-slate-50 pl-3.5 pr-11 py-2.5 text-sm text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
                />
                <button
                  type="button"
                  onClick={() => setShowNewPassword((prev) => !prev)}
                  aria-label={showNewPassword ? 'Hide password' : 'Show password'}
                  className="absolute right-2.5 top-1/2 -translate-y-1/2 p-1.5 rounded-lg text-slate-400 hover:text-slate-700 hover:bg-slate-200/60 transition-colors cursor-pointer"
                >
                  {showNewPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                </button>
              </div>
            </div>

            <button
              type="submit"
              disabled={submitting || resetOtp.length !== 6 || newPassword.length < 8}
              className="w-full bg-blue-600 hover:bg-blue-700 disabled:opacity-50 text-white font-bold py-3 px-4 rounded-2xl text-sm flex items-center justify-center gap-2 transition-colors cursor-pointer"
            >
              {submitting ? (
                <Loader2 className="w-4 h-4 animate-spin" />
              ) : (
                <span>Reset Password</span>
              )}
            </button>
          </form>
        )}

        <div className="pt-2 border-t border-slate-100 text-center">
          <Link
            href="/"
            className="text-xs font-semibold text-slate-500 hover:text-slate-800 inline-flex items-center gap-1"
          >
            <ArrowLeft className="w-3.5 h-3.5" />
            <span>Return to DropLink Home</span>
          </Link>
        </div>
      </div>
    </Container>
  );
}
