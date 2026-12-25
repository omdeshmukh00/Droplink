"use client";

import React, { useState, useEffect, useCallback } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import axios from 'axios';
import { QRCodeSVG } from 'qrcode.react';
import {
  ShieldCheck,
  LayoutDashboard,
  UserCircle,
  Bot,
  Wrench,
  Database,
  LogOut,
  Loader2,
  AlertCircle,
  CheckCircle2,
  RefreshCw,
  KeyRound,
  Smartphone,
  UserPlus,
  Ban,
  Trash2,
  Copy,
  Mail,
  Save,
  ShieldAlert,
  Clock,
  ArrowLeft,
  Eye,
  EyeOff,
} from 'lucide-react';
import { Container } from '@/components/Container';
import { getApiUrl } from '@/config/api';

const ADMIN_TOKEN_KEY = 'droplink_admin_token';

type AdminRole = 'MAIN_ADMIN' | 'ADMIN' | 'MANAGER' | 'VIEWER';
type ActiveSection = 'dashboard' | 'profile';

interface SanitizedAdminUser {
  id: string;
  email: string;
  role: AdminRole;
  isMainAdmin: boolean;
  status: string;
  totpVerified: boolean;
  invitedBy: string | null;
  lastLoginAt: string | null;
  createdAt: string;
}

interface PendingInvite {
  id: string;
  email: string;
  role: AdminRole;
  invitedBy: string;
  status: string;
  expiresAt: string;
  createdAt: string;
}

interface AuditLogItem {
  id: string;
  adminEmail: string;
  action: string;
  status: string;
  ipAddress: string | null;
  userAgent: string | null;
  details: Record<string, unknown> | null;
  createdAt: string;
}

interface DashboardPayload {
  admin: SanitizedAdminUser;
  system: {
    aiEnabled: boolean;
    maintenance: {
      all: boolean;
      send: boolean;
      receive: boolean;
      bulk: boolean;
      message: string;
    };
    usage: {
      aiTotalRequests: number;
      aiSuccessCount: number;
      aiErrorCount: number;
      aiWebRequests: number;
      aiAndroidRequests: number;
      lastAiUsedAt: string | null;
    };
    databases: {
      supabase: 'connected' | 'paused_or_unavailable';
      mongodb: 'connected' | 'disconnected';
      activeMode: 'dual_sync' | 'mongodb_fallback' | 'supabase_only' | 'offline';
    };
    updatedBy: string | null;
    updatedAt: string;
  };
  aiModel: string;
  aiKeyConfigured: boolean;
  smtpConfigured: boolean;
  recentAuditLogs: AuditLogItem[];
}

interface ProfilePayload {
  profile: SanitizedAdminUser;
  auditLogs: AuditLogItem[];
  teamUsers: SanitizedAdminUser[];
  pendingInvites: PendingInvite[];
  smtpConfigured: boolean;
}

function formatDateTime(iso: string | null | undefined): string {
  if (!iso) return 'Never';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return iso;
  return d.toLocaleString();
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

export default function AdminDashboardPage() {
  const router = useRouter();
  const [section, setSection] = useState<ActiveSection>('dashboard');
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);

  const [dashboard, setDashboard] = useState<DashboardPayload | null>(null);
  const [profileData, setProfileData] = useState<ProfilePayload | null>(null);

  // Editable System Controls state
  const [aiEnabled, setAiEnabled] = useState(true);
  const [maintenanceAll, setMaintenanceAll] = useState(false);
  const [disableSend, setDisableSend] = useState(false);
  const [disableReceive, setDisableReceive] = useState(false);
  const [disableBulk, setDisableBulk] = useState(false);
  const [maintenanceMessage, setMaintenanceMessage] = useState('');
  const [savingSettings, setSavingSettings] = useState(false);

  // Password Change state
  const [currentPassword, setCurrentPassword] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [passwordOtp, setPasswordOtp] = useState('');
  const [passwordOtpSent, setPasswordOtpSent] = useState(false);
  const [sendingPasswordOtp, setSendingPasswordOtp] = useState(false);
  const [showCurrentPassword, setShowCurrentPassword] = useState(false);
  const [showNewPassword, setShowNewPassword] = useState(false);
  const [changingPassword, setChangingPassword] = useState(false);

  // TOTP Setup state
  const [totpSetupData, setTotpSetupData] = useState<{
    secret: string;
    otpauthUrl: string;
  } | null>(null);
  const [totpCodeInput, setTotpCodeInput] = useState('');
  const [totpBusy, setTotpBusy] = useState(false);

  // Team Invite state (MAIN_ADMIN)
  const [inviteEmail, setInviteEmail] = useState('');
  const [inviteRole, setInviteRole] = useState<'ADMIN' | 'MANAGER' | 'VIEWER'>('ADMIN');
  const [inviting, setInviting] = useState(false);
  const [lastInviteResult, setLastInviteResult] = useState<{
    email: string;
    role: string;
    emailSent: boolean;
    emailError?: string;
    acceptUrl: string;
  } | null>(null);

  // Action feedback banners
  const [bannerError, setBannerError] = useState<string | null>(null);
  const [bannerSuccess, setBannerSuccess] = useState<string | null>(null);
  const [teamBusyId, setTeamBusyId] = useState<string | null>(null);
  const [kickTarget, setKickTarget] = useState<SanitizedAdminUser | null>(null);
  const [leavingConfirm, setLeavingConfirm] = useState(false);
  const [leavingBusy, setLeavingBusy] = useState(false);

  const getAuthHeaders = () => {
    const token =
      typeof window !== 'undefined' ? localStorage.getItem(ADMIN_TOKEN_KEY) : null;
    return token ? { Authorization: `Bearer ${token}` } : null;
  };

  const signOut = useCallback(() => {
    if (typeof window !== 'undefined') {
      localStorage.removeItem(ADMIN_TOKEN_KEY);
    }
    router.replace('/admin/login');
  }, [router]);

  const fetchAllAdminData = useCallback(
    async (silent = false) => {
      const headers = getAuthHeaders();
      if (!headers) {
        router.replace('/admin/login');
        return;
      }

      if (!silent) setRefreshing(true);
      try {
        const api = getApiUrl();
        const [dashRes, profRes] = await Promise.all([
          axios.get<{ success: boolean; data: DashboardPayload }>(`${api}/admin/dashboard`, {
            headers,
            timeout: 10000,
          }),
          axios.get<{ success: boolean; data: ProfilePayload }>(`${api}/admin/profile`, {
            headers,
            timeout: 10000,
          }),
        ]);

        const dash = dashRes.data.data;
        const prof = profRes.data.data;

        setDashboard(dash);
        setProfileData(prof);

        setAiEnabled(dash.system.aiEnabled);
        setMaintenanceAll(dash.system.maintenance.all);
        setDisableSend(dash.system.maintenance.send);
        setDisableReceive(dash.system.maintenance.receive);
        setDisableBulk(dash.system.maintenance.bulk);
        setMaintenanceMessage(dash.system.maintenance.message);
        setLoading(false);
      } catch (err) {
        if (axios.isAxiosError(err) && (err.response?.status === 401 || err.response?.status === 403)) {
          signOut();
          return;
        }
        setBannerError(extractAxiosError(err, 'Failed to load admin portal data.'));
        setLoading(false);
      } finally {
        setRefreshing(false);
      }
    },
    [router, signOut]
  );

  useEffect(() => {
    let active = true;

    const loadInitial = async () => {
      const headers = getAuthHeaders();
      if (!headers) {
        router.replace('/admin/login');
        return;
      }
      try {
        const api = getApiUrl();
        const [dashRes, profRes] = await Promise.all([
          axios.get<{ success: boolean; data: DashboardPayload }>(`${api}/admin/dashboard`, {
            headers,
            timeout: 10000,
          }),
          axios.get<{ success: boolean; data: ProfilePayload }>(`${api}/admin/profile`, {
            headers,
            timeout: 10000,
          }),
        ]);
        if (!active) return;

        const dash = dashRes.data.data;
        const prof = profRes.data.data;

        setDashboard(dash);
        setProfileData(prof);

        setAiEnabled(dash.system.aiEnabled);
        setMaintenanceAll(dash.system.maintenance.all);
        setDisableSend(dash.system.maintenance.send);
        setDisableReceive(dash.system.maintenance.receive);
        setDisableBulk(dash.system.maintenance.bulk);
        setMaintenanceMessage(dash.system.maintenance.message);
        setLoading(false);
      } catch (err) {
        if (!active) return;
        if (axios.isAxiosError(err) && (err.response?.status === 401 || err.response?.status === 403)) {
          signOut();
          return;
        }
        setBannerError(extractAxiosError(err, 'Failed to load admin portal data.'));
        setLoading(false);
      }
    };

    loadInitial();
    return () => {
      active = false;
    };
  }, [router, signOut]);

  const canModifySettings =
    dashboard?.admin.role === 'MAIN_ADMIN' ||
    dashboard?.admin.role === 'ADMIN' ||
    dashboard?.admin.role === 'MANAGER';

  const handleSaveSettings = async (
    overridePayload?: Partial<{
      aiEnabled: boolean;
      maintenanceAll: boolean;
      disableSend: boolean;
      disableReceive: boolean;
      disableBulk: boolean;
      maintenanceMessage: string;
    }>
  ) => {
    if (!canModifySettings) return;
    const headers = getAuthHeaders();
    if (!headers) return signOut();

    setBannerError(null);
    setBannerSuccess(null);
    setSavingSettings(true);

    const payload = {
      aiEnabled: overridePayload?.aiEnabled ?? aiEnabled,
      maintenanceAll: overridePayload?.maintenanceAll ?? maintenanceAll,
      disableSend: overridePayload?.disableSend ?? disableSend,
      disableReceive: overridePayload?.disableReceive ?? disableReceive,
      disableBulk: overridePayload?.disableBulk ?? disableBulk,
      maintenanceMessage:
        (overridePayload?.maintenanceMessage ?? maintenanceMessage).trim() || null,
    };

    try {
      await axios.patch(`${getApiUrl()}/admin/settings`, payload, { headers });
      setBannerSuccess('System AI & maintenance controls updated across Web and Android.');
      await fetchAllAdminData(true);
    } catch (err) {
      setBannerError(extractAxiosError(err, 'Failed to update system controls.'));
    } finally {
      setSavingSettings(false);
    }
  };

  const handleRequestPasswordOtp = async () => {
    const headers = getAuthHeaders();
    if (!headers) return signOut();

    setBannerError(null);
    setBannerSuccess(null);
    setSendingPasswordOtp(true);
    try {
      const res = await axios.post<{
        success: boolean;
        data?: { message?: string };
      }>(`${getApiUrl()}/admin/profile/password/request-otp`, {}, { headers });
      setPasswordOtpSent(true);
      setBannerSuccess(
        res.data?.data?.message ||
          `6-digit OTP sent to ${dashboard?.admin.email || 'your email'}.`
      );
    } catch (err) {
      setBannerError(extractAxiosError(err, 'Failed to send password verification OTP.'));
    } finally {
      setSendingPasswordOtp(false);
    }
  };

  const handleChangePassword = async (e: React.FormEvent) => {
    e.preventDefault();
    const headers = getAuthHeaders();
    if (!headers) return signOut();

    setBannerError(null);
    setBannerSuccess(null);
    setChangingPassword(true);
    try {
      await axios.post(
        `${getApiUrl()}/admin/profile/password`,
        { currentPassword, newPassword, otp: passwordOtp.trim() },
        { headers }
      );
      setCurrentPassword('');
      setNewPassword('');
      setPasswordOtp('');
      setPasswordOtpSent(false);
      setBannerSuccess('Admin password updated successfully.');
      await fetchAllAdminData(true);
    } catch (err) {
      setBannerError(extractAxiosError(err, 'Failed to update password.'));
    } finally {
      setChangingPassword(false);
    }
  };

  const handleSetupTotp = async () => {
    const headers = getAuthHeaders();
    if (!headers) return signOut();

    setBannerError(null);
    setBannerSuccess(null);
    setTotpBusy(true);
    try {
      const res = await axios.post<{
        success: boolean;
        data: { secret: string; otpauthUrl: string };
      }>(`${getApiUrl()}/admin/profile/totp/setup`, {}, { headers });
      setTotpSetupData(res.data.data);
      setTotpCodeInput('');
    } catch (err) {
      setBannerError(extractAxiosError(err, 'Failed to generate authenticator setup key.'));
    } finally {
      setTotpBusy(false);
    }
  };

  const handleVerifyTotpSetup = async (e: React.FormEvent) => {
    e.preventDefault();
    const headers = getAuthHeaders();
    if (!headers) return signOut();

    setBannerError(null);
    setBannerSuccess(null);
    setTotpBusy(true);
    try {
      await axios.post(
        `${getApiUrl()}/admin/profile/totp/verify`,
        { code: totpCodeInput.trim() },
        { headers }
      );
      setTotpSetupData(null);
      setTotpCodeInput('');
      setBannerSuccess('Authenticator (TOTP) verified and enabled on your account.');
      await fetchAllAdminData(true);
    } catch (err) {
      setBannerError(extractAxiosError(err, 'Invalid authenticator verification code.'));
    } finally {
      setTotpBusy(false);
    }
  };

  const handleDisableTotp = async () => {
    const headers = getAuthHeaders();
    if (!headers) return signOut();

    setBannerError(null);
    setBannerSuccess(null);
    setTotpBusy(true);
    try {
      await axios.post(`${getApiUrl()}/admin/profile/totp/disable`, {}, { headers });
      setTotpSetupData(null);
      setBannerSuccess('Authenticator (TOTP) disabled.');
      await fetchAllAdminData(true);
    } catch (err) {
      setBannerError(extractAxiosError(err, 'Failed to disable TOTP.'));
    } finally {
      setTotpBusy(false);
    }
  };

  const handleInviteAdmin = async (e: React.FormEvent) => {
    e.preventDefault();
    const headers = getAuthHeaders();
    if (!headers) return signOut();

    setBannerError(null);
    setBannerSuccess(null);
    setInviting(true);
    try {
      const res = await axios.post<{
        success: boolean;
        data: {
          inviteEmail: string;
          role: string;
          emailSent: boolean;
          emailError?: string;
          acceptUrl: string;
        };
      }>(
        `${getApiUrl()}/admin/users/invite`,
        { email: inviteEmail.trim(), role: inviteRole },
        { headers }
      );

      const d = res.data.data;
      setLastInviteResult({
        email: d.inviteEmail,
        role: d.role,
        emailSent: d.emailSent,
        emailError: d.emailError,
        acceptUrl: d.acceptUrl,
      });
      setInviteEmail('');
      setBannerSuccess(
        d.emailSent
          ? `Invitation email sent to ${d.inviteEmail} as ${d.role}.`
          : `Invitation created for ${d.inviteEmail} (${d.role}). Copy the invite link below.`
      );
      await fetchAllAdminData(true);
    } catch (err) {
      setBannerError(extractAxiosError(err, 'Failed to invite secondary admin.'));
    } finally {
      setInviting(false);
    }
  };

  const handleRoleChange = async (
    target: SanitizedAdminUser,
    nextRole: 'ADMIN' | 'MANAGER' | 'VIEWER'
  ) => {
    if (target.role === nextRole) return;
    const headers = getAuthHeaders();
    if (!headers) return signOut();

    setBannerError(null);
    setBannerSuccess(null);
    setTeamBusyId(target.id);
    try {
      await axios.patch(
        `${getApiUrl()}/admin/users/${encodeURIComponent(target.id)}/role`,
        { role: nextRole },
        { headers }
      );
      setBannerSuccess(`Updated ${target.email} role to ${nextRole}.`);
      await fetchAllAdminData(true);
    } catch (err) {
      setBannerError(extractAxiosError(err, 'Failed to update admin role.'));
    } finally {
      setTeamBusyId(null);
    }
  };

  const handleBanToggle = async (target: SanitizedAdminUser) => {
    const headers = getAuthHeaders();
    if (!headers) return signOut();

    setBannerError(null);
    setBannerSuccess(null);
    setTeamBusyId(target.id);
    const endpoint = target.status === 'BANNED' ? 'unban' : 'ban';
    try {
      await axios.post(
        `${getApiUrl()}/admin/users/${encodeURIComponent(target.id)}/${endpoint}`,
        {},
        { headers }
      );
      setBannerSuccess(
        `${target.email} has been ${endpoint === 'ban' ? 'banned' : 'reactivated'}.`
      );
      await fetchAllAdminData(true);
    } catch (err) {
      setBannerError(extractAxiosError(err, 'Failed to update admin status.'));
    } finally {
      setTeamBusyId(null);
    }
  };

  const handleKickUser = async (target: SanitizedAdminUser) => {
    const headers = getAuthHeaders();
    if (!headers) return signOut();

    setBannerError(null);
    setBannerSuccess(null);
    setTeamBusyId(target.id);
    try {
      await axios.delete(`${getApiUrl()}/admin/users/${encodeURIComponent(target.id)}`, {
        headers,
      });
      setBannerSuccess(`${target.email} has been removed from admin_users.`);
      setKickTarget(null);
      await fetchAllAdminData(true);
    } catch (err) {
      setBannerError(extractAxiosError(err, 'Failed to remove admin.'));
    } finally {
      setTeamBusyId(null);
    }
  };

  const handleLeavePosition = async () => {
    const headers = getAuthHeaders();
    if (!headers) return signOut();

    setBannerError(null);
    setLeavingBusy(true);
    try {
      await axios.post(`${getApiUrl()}/admin/profile/leave`, {}, { headers });
      signOut();
    } catch (err) {
      setBannerError(extractAxiosError(err, 'Could not leave admin position.'));
      setLeavingBusy(false);
    }
  };

  const copyText = (value: string, label: string) => {
    if (typeof navigator !== 'undefined' && navigator.clipboard) {
      navigator.clipboard.writeText(value);
      setBannerSuccess(`${label} copied to clipboard.`);
    }
  };

  if (loading || !dashboard || !profileData) {
    return (
      <Container maxWidth="md" className="py-16">
        <div className="bg-white rounded-3xl border border-slate-200 shadow-md p-12 flex flex-col items-center gap-3 text-slate-500">
          <Loader2 className="w-8 h-8 animate-spin text-blue-600" />
          <p className="text-sm font-semibold">Loading DropLink Admin Portal...</p>
        </div>
      </Container>
    );
  }

  const { admin, system } = dashboard;
  const { profile, teamUsers, pendingInvites, auditLogs } = profileData;

  return (
    <Container maxWidth="7xl" className="py-6 space-y-6">
      {/* Top Portal Header */}
      <div className="bg-white rounded-3xl border border-slate-200 shadow-sm p-5 sm:p-6 flex flex-col lg:flex-row lg:items-center lg:justify-between gap-4">
        <div className="flex items-start sm:items-center gap-3.5">
          <div className="w-12 h-12 rounded-2xl bg-blue-600 text-white flex items-center justify-center shrink-0 shadow-xs">
            <ShieldCheck className="w-6 h-6" />
          </div>
          <div className="space-y-1">
            <div className="flex flex-wrap items-center gap-2">
              <h1 className="text-xl sm:text-2xl font-extrabold text-slate-900">
                DropLink Admin Control
              </h1>
              <span className="px-2.5 py-0.5 rounded-full text-[11px] font-extrabold uppercase tracking-wider bg-blue-100 text-blue-800">
                {admin.role}
              </span>
            </div>
            <p className="text-xs text-slate-500 font-medium">{admin.email}</p>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          {/* Dual Database Health Indicator */}
          <div className="flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-slate-50 border border-slate-200 text-xs font-semibold">
            <Database className="w-3.5 h-3.5 text-slate-500" />
            <span
              className={
                system.databases.mongodb === 'connected'
                  ? 'text-emerald-700'
                  : 'text-red-600'
              }
            >
              MongoDB: {system.databases.mongodb}
            </span>
            <span className="text-slate-300">|</span>
            <span
              className={
                system.databases.supabase === 'connected'
                  ? 'text-emerald-700'
                  : 'text-amber-700'
              }
            >
              Supabase: {system.databases.supabase === 'connected' ? 'connected' : 'paused/failover'}
            </span>
          </div>

          <button
            type="button"
            onClick={() => fetchAllAdminData(false)}
            disabled={refreshing}
            className="inline-flex items-center gap-1.5 px-3 py-2 rounded-xl border border-slate-200 bg-white hover:bg-slate-50 text-xs font-bold text-slate-700 cursor-pointer"
          >
            <RefreshCw className={`w-3.5 h-3.5 ${refreshing ? 'animate-spin' : ''}`} />
            <span>Refresh</span>
          </button>

          <button
            type="button"
            onClick={signOut}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-slate-900 hover:bg-slate-800 text-white text-xs font-bold cursor-pointer"
          >
            <LogOut className="w-3.5 h-3.5" />
            <span>Sign Out</span>
          </button>
        </div>
      </div>

      {/* Section Switcher Tabs */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="inline-flex bg-white border border-slate-200 p-1 rounded-2xl shadow-2xs">
          <button
            type="button"
            onClick={() => setSection('dashboard')}
            className={`inline-flex items-center gap-2 px-4 py-2 rounded-xl text-xs sm:text-sm font-bold transition-colors cursor-pointer ${
              section === 'dashboard'
                ? 'bg-blue-600 text-white shadow-xs'
                : 'text-slate-600 hover:text-slate-900'
            }`}
          >
            <LayoutDashboard className="w-4 h-4" />
            <span>Dashboard &amp; Controls</span>
          </button>
          <button
            type="button"
            onClick={() => setSection('profile')}
            className={`inline-flex items-center gap-2 px-4 py-2 rounded-xl text-xs sm:text-sm font-bold transition-colors cursor-pointer ${
              section === 'profile'
                ? 'bg-blue-600 text-white shadow-xs'
                : 'text-slate-600 hover:text-slate-900'
            }`}
          >
            <UserCircle className="w-4 h-4" />
            <span>Profile, Security &amp; Team</span>
          </button>
        </div>

        <Link
          href="/"
          className="inline-flex items-center gap-1.5 text-xs font-bold text-slate-500 hover:text-slate-800"
        >
          <ArrowLeft className="w-3.5 h-3.5" />
          <span>Back to DropLink Site</span>
        </Link>
      </div>

      {bannerError && (
        <div className="flex items-start gap-2.5 rounded-2xl bg-red-50 border border-red-200 px-4 py-3 text-xs sm:text-sm text-red-700 font-medium">
          <AlertCircle className="w-4 h-4 shrink-0 mt-0.5 text-red-500" />
          <span>{bannerError}</span>
        </div>
      )}

      {bannerSuccess && (
        <div className="flex items-start gap-2.5 rounded-2xl bg-emerald-50 border border-emerald-200 px-4 py-3 text-xs sm:text-sm text-emerald-800 font-medium">
          <CheckCircle2 className="w-4 h-4 shrink-0 mt-0.5 text-emerald-600" />
          <span>{bannerSuccess}</span>
        </div>
      )}

      {/* ==================== SECTION 1: DASHBOARD ==================== */}
      {section === 'dashboard' && (
        <div className="space-y-6">
          {!canModifySettings && (
            <div className="rounded-2xl bg-amber-50 border border-amber-200 px-4 py-3 text-xs font-semibold text-amber-800">
              You are signed in with <strong>VIEWER</strong> privileges. Settings toggles are read-only.
            </div>
          )}

          <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
            {/* AI Control & Usage Card */}
            <div className="bg-white rounded-3xl border border-slate-200 shadow-sm p-6 space-y-5">
              <div className="flex items-start justify-between gap-4">
                <div className="flex items-center gap-3">
                  <div className="w-11 h-11 rounded-2xl bg-indigo-50 text-indigo-600 border border-indigo-200 flex items-center justify-center">
                    <Bot className="w-5 h-5" />
                  </div>
                  <div>
                    <h2 className="text-lg font-extrabold text-slate-900">
                      DropLink AI Assistant
                    </h2>
                    <p className="text-xs text-slate-500">
                      Enable or disable Ask AI across both Web and Android apps
                    </p>
                  </div>
                </div>

                <button
                  type="button"
                  disabled={!canModifySettings || savingSettings}
                  onClick={() => {
                    const next = !aiEnabled;
                    setAiEnabled(next);
                    handleSaveSettings({ aiEnabled: next });
                  }}
                  className={`px-4 py-2 rounded-xl text-xs font-extrabold transition-colors cursor-pointer disabled:opacity-50 ${
                    aiEnabled
                      ? 'bg-emerald-600 hover:bg-emerald-700 text-white'
                      : 'bg-slate-200 hover:bg-slate-300 text-slate-700'
                  }`}
                >
                  {aiEnabled ? 'AI Enabled' : 'AI Disabled'}
                </button>
              </div>

              <div className="flex flex-wrap gap-2 text-[11px] font-bold">
                <span className="px-2.5 py-1 rounded-lg bg-slate-100 text-slate-700">
                  Model: {dashboard.aiModel}
                </span>
                <span
                  className={`px-2.5 py-1 rounded-lg ${
                    dashboard.aiKeyConfigured
                      ? 'bg-emerald-50 text-emerald-700'
                      : 'bg-amber-50 text-amber-800'
                  }`}
                >
                  Gemini API Key: {dashboard.aiKeyConfigured ? 'Configured' : 'Missing'}
                </span>
                <span
                  className={`px-2.5 py-1 rounded-lg ${
                    dashboard.smtpConfigured
                      ? 'bg-emerald-50 text-emerald-700'
                      : 'bg-amber-50 text-amber-800'
                  }`}
                >
                  Gmail SMTP: {dashboard.smtpConfigured ? 'Configured' : 'Pending App Password'}
                </span>
              </div>

              {/* AI Usage Grid */}
              <div className="grid grid-cols-2 sm:grid-cols-3 gap-3">
                <div className="rounded-2xl bg-slate-50 border border-slate-200 p-3.5">
                  <p className="text-[11px] font-bold uppercase text-slate-500">Total Requests</p>
                  <p className="text-2xl font-extrabold text-slate-900 mt-1">
                    {system.usage.aiTotalRequests}
                  </p>
                </div>
                <div className="rounded-2xl bg-emerald-50/70 border border-emerald-200 p-3.5">
                  <p className="text-[11px] font-bold uppercase text-emerald-700">Succeeded</p>
                  <p className="text-2xl font-extrabold text-emerald-900 mt-1">
                    {system.usage.aiSuccessCount}
                  </p>
                </div>
                <div className="rounded-2xl bg-red-50/70 border border-red-200 p-3.5">
                  <p className="text-[11px] font-bold uppercase text-red-700">Errors</p>
                  <p className="text-2xl font-extrabold text-red-900 mt-1">
                    {system.usage.aiErrorCount}
                  </p>
                </div>
                <div className="rounded-2xl bg-blue-50/70 border border-blue-200 p-3.5">
                  <p className="text-[11px] font-bold uppercase text-blue-700">Web Hits</p>
                  <p className="text-xl font-extrabold text-blue-900 mt-1">
                    {system.usage.aiWebRequests}
                  </p>
                </div>
                <div className="rounded-2xl bg-purple-50/70 border border-purple-200 p-3.5">
                  <p className="text-[11px] font-bold uppercase text-purple-700">Android Hits</p>
                  <p className="text-xl font-extrabold text-purple-900 mt-1">
                    {system.usage.aiAndroidRequests}
                  </p>
                </div>
                <div className="rounded-2xl bg-slate-50 border border-slate-200 p-3.5">
                  <p className="text-[11px] font-bold uppercase text-slate-500">Last Used</p>
                  <p className="text-xs font-bold text-slate-800 mt-1.5 leading-snug">
                    {formatDateTime(system.usage.lastAiUsedAt)}
                  </p>
                </div>
              </div>
            </div>

            {/* Maintenance Mode Controls */}
            <div className="bg-white rounded-3xl border border-slate-200 shadow-sm p-6 space-y-5">
              <div className="flex items-center gap-3">
                <div className="w-11 h-11 rounded-2xl bg-amber-50 text-amber-600 border border-amber-200 flex items-center justify-center">
                  <Wrench className="w-5 h-5" />
                </div>
                <div>
                  <h2 className="text-lg font-extrabold text-slate-900">Maintenance Mode</h2>
                  <p className="text-xs text-slate-500">
                    Block all DropLink transfer modes or disable individual modes live
                  </p>
                </div>
              </div>

              <div className="space-y-2.5">
                <label className="flex items-center justify-between p-3.5 rounded-2xl bg-amber-50/60 border border-amber-200 cursor-pointer">
                  <div>
                    <p className="text-sm font-extrabold text-slate-900">
                      Block All Modes (Global Maintenance)
                    </p>
                    <p className="text-xs text-slate-500">
                      Temporarily locks Send, Receive, and Bulk across Web &amp; Mobile
                    </p>
                  </div>
                  <input
                    type="checkbox"
                    disabled={!canModifySettings}
                    checked={maintenanceAll}
                    onChange={(e) => {
                      const checked = e.target.checked;
                      setMaintenanceAll(checked);
                      if (checked) {
                        setDisableSend(true);
                        setDisableReceive(true);
                        setDisableBulk(true);
                      } else {
                        setDisableSend(false);
                        setDisableReceive(false);
                        setDisableBulk(false);
                      }
                    }}
                    className="w-5 h-5 accent-amber-600"
                  />
                </label>

                <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
                  <label className="flex items-center justify-between p-3 rounded-2xl bg-slate-50 border border-slate-200 cursor-pointer">
                    <span className="text-xs font-bold text-slate-800">Disable Send</span>
                    <input
                      type="checkbox"
                      disabled={!canModifySettings || maintenanceAll}
                      checked={maintenanceAll || disableSend}
                      onChange={(e) => setDisableSend(e.target.checked)}
                      className="w-4 h-4 accent-blue-600"
                    />
                  </label>
                  <label className="flex items-center justify-between p-3 rounded-2xl bg-slate-50 border border-slate-200 cursor-pointer">
                    <span className="text-xs font-bold text-slate-800">Disable Receive</span>
                    <input
                      type="checkbox"
                      disabled={!canModifySettings || maintenanceAll}
                      checked={maintenanceAll || disableReceive}
                      onChange={(e) => setDisableReceive(e.target.checked)}
                      className="w-4 h-4 accent-emerald-600"
                    />
                  </label>
                  <label className="flex items-center justify-between p-3 rounded-2xl bg-slate-50 border border-slate-200 cursor-pointer">
                    <span className="text-xs font-bold text-slate-800">Disable Bulk</span>
                    <input
                      type="checkbox"
                      disabled={!canModifySettings || maintenanceAll}
                      checked={maintenanceAll || disableBulk}
                      onChange={(e) => setDisableBulk(e.target.checked)}
                      className="w-4 h-4 accent-purple-600"
                    />
                  </label>
                </div>
              </div>

              <div className="space-y-1.5">
                <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                  Maintenance Notice Message
                </label>
                <textarea
                  rows={2}
                  disabled={!canModifySettings}
                  value={maintenanceMessage}
                  onChange={(e) => setMaintenanceMessage(e.target.value)}
                  maxLength={300}
                  className="w-full rounded-xl border border-slate-300 bg-slate-50 px-3.5 py-2 text-xs sm:text-sm text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
                />
              </div>

              <div className="flex items-center justify-between gap-3 pt-1">
                <p className="text-[11px] text-slate-500">
                  Last updated: {formatDateTime(system.updatedAt)}
                  {system.updatedBy ? ` by ${system.updatedBy}` : ''}
                </p>
                <button
                  type="button"
                  disabled={!canModifySettings || savingSettings}
                  onClick={() => handleSaveSettings()}
                  className="inline-flex items-center gap-2 px-4 py-2.5 rounded-xl bg-blue-600 hover:bg-blue-700 disabled:opacity-50 text-white text-xs font-bold transition-colors cursor-pointer"
                >
                  {savingSettings ? (
                    <Loader2 className="w-4 h-4 animate-spin" />
                  ) : (
                    <Save className="w-4 h-4" />
                  )}
                  <span>Save Controls</span>
                </button>
              </div>
            </div>
          </div>

          {/* Recent Admin Activity Preview */}
          <div className="bg-white rounded-3xl border border-slate-200 shadow-sm p-6 space-y-4">
            <div className="flex items-center justify-between">
              <div className="flex items-center gap-2">
                <Clock className="w-4 h-4 text-slate-500" />
                <h2 className="text-base font-extrabold text-slate-900">
                  Recent Security &amp; System Activity
                </h2>
              </div>
              <button
                type="button"
                onClick={() => setSection('profile')}
                className="text-xs font-bold text-blue-600 hover:text-blue-700 cursor-pointer"
              >
                View full audit log &rarr;
              </button>
            </div>
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead>
                  <tr className="border-b border-slate-200 text-slate-500 uppercase text-[11px]">
                    <th className="py-2 pr-4">Time</th>
                    <th className="py-2 pr-4">Admin Email</th>
                    <th className="py-2 pr-4">Event</th>
                    <th className="py-2">Status</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {dashboard.recentAuditLogs.slice(0, 8).map((log) => (
                    <tr key={log.id}>
                      <td className="py-2.5 pr-4 text-slate-500 whitespace-nowrap">
                        {formatDateTime(log.createdAt)}
                      </td>
                      <td className="py-2.5 pr-4 font-bold text-slate-800">{log.adminEmail}</td>
                      <td className="py-2.5 pr-4 font-semibold text-slate-700">{log.action}</td>
                      <td className="py-2.5">
                        <span
                          className={`px-2 py-0.5 rounded-full text-[10px] font-extrabold ${
                            log.status === 'SUCCESS'
                              ? 'bg-emerald-50 text-emerald-700'
                              : 'bg-red-50 text-red-700'
                          }`}
                        >
                          {log.status}
                        </span>
                      </td>
                    </tr>
                  ))}
                  {dashboard.recentAuditLogs.length === 0 && (
                    <tr>
                      <td colSpan={4} className="py-6 text-center text-slate-400">
                        No audit events recorded yet.
                      </td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      )}

      {/* ==================== SECTION 2: PROFILE ==================== */}
      {section === 'profile' && (
        <div className="space-y-6">
          <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
            {/* Account Summary */}
            <div className="bg-white rounded-3xl border border-slate-200 shadow-sm p-6 space-y-4">
              <div className="flex items-center gap-3">
                <div className="w-11 h-11 rounded-2xl bg-blue-50 text-blue-600 border border-blue-200 flex items-center justify-center">
                  <UserCircle className="w-5 h-5" />
                </div>
                <div>
                  <h2 className="text-base font-extrabold text-slate-900">Admin Profile</h2>
                  <p className="text-xs text-slate-500">Account details &amp; session info</p>
                </div>
              </div>

              <div className="space-y-2.5 text-xs bg-slate-50 rounded-2xl p-4 border border-slate-200">
                <div className="flex items-center justify-between gap-2">
                  <span className="text-slate-500 font-semibold">Email</span>
                  <span className="font-extrabold text-slate-900 truncate">{profile.email}</span>
                </div>
                <div className="flex items-center justify-between gap-2">
                  <span className="text-slate-500 font-semibold">Role</span>
                  <span className="px-2 py-0.5 rounded-full bg-blue-100 text-blue-800 font-extrabold uppercase">
                    {profile.role}
                  </span>
                </div>
                <div className="flex items-center justify-between gap-2">
                  <span className="text-slate-500 font-semibold">Authenticator</span>
                  <span
                    className={`px-2 py-0.5 rounded-full font-extrabold ${
                      profile.totpVerified
                        ? 'bg-emerald-100 text-emerald-800'
                        : 'bg-slate-200 text-slate-700'
                    }`}
                  >
                    {profile.totpVerified ? 'Verified' : 'Not Configured'}
                  </span>
                </div>
                <div className="flex items-center justify-between gap-2">
                  <span className="text-slate-500 font-semibold">Last Login</span>
                  <span className="font-semibold text-slate-700">
                    {formatDateTime(profile.lastLoginAt)}
                  </span>
                </div>
                {profile.invitedBy && (
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-slate-500 font-semibold">Invited By</span>
                    <span className="font-semibold text-slate-700">{profile.invitedBy}</span>
                  </div>
                )}
              </div>

              {/* Secondary Admin: Leave Position */}
              {!profile.isMainAdmin && (
                <div className="rounded-2xl border border-red-200 bg-red-50/70 p-4 space-y-3">
                  <div className="flex items-center gap-2 text-red-800">
                    <ShieldAlert className="w-4 h-4" />
                    <h3 className="text-xs font-extrabold uppercase tracking-wider">
                      Leave Admin Position
                    </h3>
                  </div>
                  <p className="text-xs text-red-700 leading-relaxed">
                    Stepping down permanently removes your credentials and role from DropLink&apos;s{' '}
                    <code>admin_users</code> records.
                  </p>
                  {!leavingConfirm ? (
                    <button
                      type="button"
                      onClick={() => setLeavingConfirm(true)}
                      className="w-full py-2 px-3 rounded-xl bg-white border border-red-300 text-red-700 hover:bg-red-100 text-xs font-bold cursor-pointer"
                    >
                      Leave Position...
                    </button>
                  ) : (
                    <div className="flex gap-2">
                      <button
                        type="button"
                        onClick={() => setLeavingConfirm(false)}
                        className="flex-1 py-2 rounded-xl bg-white border border-slate-300 text-slate-700 text-xs font-bold cursor-pointer"
                      >
                        Cancel
                      </button>
                      <button
                        type="button"
                        disabled={leavingBusy}
                        onClick={handleLeavePosition}
                        className="flex-1 py-2 rounded-xl bg-red-600 hover:bg-red-700 text-white text-xs font-bold cursor-pointer disabled:opacity-50"
                      >
                        {leavingBusy ? 'Removing...' : 'Confirm Leave'}
                      </button>
                    </div>
                  )}
                </div>
              )}
            </div>

            {/* Password Reset Card */}
            <div className="bg-white rounded-3xl border border-slate-200 shadow-sm p-6 space-y-4">
              <div className="flex items-center gap-3">
                <div className="w-11 h-11 rounded-2xl bg-slate-100 text-slate-700 border border-slate-200 flex items-center justify-center">
                  <KeyRound className="w-5 h-5" />
                </div>
                <div>
                  <h2 className="text-base font-extrabold text-slate-900">Change Password</h2>
                  <p className="text-xs text-slate-500">Update your admin sign-in password</p>
                </div>
              </div>

              <form onSubmit={handleChangePassword} className="space-y-3">
                <div className="space-y-1">
                  <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                    Current Password
                  </label>
                  <div className="relative">
                    <input
                      type={showCurrentPassword ? 'text' : 'password'}
                      required
                      value={currentPassword}
                      onChange={(e) => setCurrentPassword(e.target.value)}
                      placeholder="Enter current password"
                      className="w-full rounded-xl border border-slate-300 bg-slate-50 pl-3.5 pr-11 py-2 text-sm text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
                    />
                    <button
                      type="button"
                      onClick={() => setShowCurrentPassword((prev) => !prev)}
                      aria-label={showCurrentPassword ? 'Hide current password' : 'Show current password'}
                      className="absolute right-2 top-1/2 -translate-y-1/2 p-1.5 rounded-lg text-slate-400 hover:text-slate-700 hover:bg-slate-200/60 transition-colors cursor-pointer"
                    >
                      {showCurrentPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                    </button>
                  </div>
                </div>
                <div className="space-y-1">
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
                      placeholder="Enter strong password"
                      className="w-full rounded-xl border border-slate-300 bg-slate-50 pl-3.5 pr-11 py-2 text-sm text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
                    />
                    <button
                      type="button"
                      onClick={() => setShowNewPassword((prev) => !prev)}
                      aria-label={showNewPassword ? 'Hide new password' : 'Show new password'}
                      className="absolute right-2 top-1/2 -translate-y-1/2 p-1.5 rounded-lg text-slate-400 hover:text-slate-700 hover:bg-slate-200/60 transition-colors cursor-pointer"
                    >
                      {showNewPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                    </button>
                  </div>
                </div>
                <div className="space-y-1">
                  <label className="text-xs font-bold uppercase tracking-wider text-slate-600">
                    Email OTP Verification
                  </label>
                  <div className="flex gap-2">
                    <input
                      type="text"
                      inputMode="numeric"
                      maxLength={6}
                      required
                      value={passwordOtp}
                      onChange={(e) =>
                        setPasswordOtp(e.target.value.replace(/\D/g, '').slice(0, 6))
                      }
                      placeholder="6-digit OTP"
                      className="flex-1 min-w-0 rounded-xl border border-slate-300 bg-slate-50 px-3.5 py-2 text-sm tracking-[0.2em] font-bold text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
                    />
                    <button
                      type="button"
                      disabled={sendingPasswordOtp}
                      onClick={handleRequestPasswordOtp}
                      className="px-3 py-2 rounded-xl bg-slate-900 hover:bg-slate-800 disabled:opacity-50 text-white text-xs font-bold shrink-0 cursor-pointer"
                    >
                      {sendingPasswordOtp
                        ? 'Sending...'
                        : passwordOtpSent
                        ? 'Resend OTP'
                        : 'Send OTP'}
                    </button>
                  </div>
                </div>
                <button
                  type="submit"
                  disabled={
                    changingPassword ||
                    !currentPassword.trim() ||
                    newPassword.length < 8 ||
                    passwordOtp.length !== 6
                  }
                  className="w-full py-2.5 px-4 rounded-xl bg-blue-600 hover:bg-blue-700 disabled:opacity-50 text-white text-xs font-bold transition-colors cursor-pointer"
                >
                  {changingPassword ? 'Updating...' : 'Update Password'}
                </button>
              </form>
            </div>

            {/* Authenticator (TOTP) Card */}
            <div className="bg-white rounded-3xl border border-slate-200 shadow-sm p-6 space-y-4">
              <div className="flex items-center justify-between gap-2">
                <div className="flex items-center gap-3">
                  <div className="w-11 h-11 rounded-2xl bg-emerald-50 text-emerald-600 border border-emerald-200 flex items-center justify-center">
                    <Smartphone className="w-5 h-5" />
                  </div>
                  <div>
                    <h2 className="text-base font-extrabold text-slate-900">
                      Authenticator App
                    </h2>
                    <p className="text-xs text-slate-500">TOTP 2FA verification</p>
                  </div>
                </div>
                {profile.totpVerified && (
                  <span className="px-2.5 py-1 rounded-full bg-emerald-100 text-emerald-800 text-[10px] font-extrabold uppercase">
                    TOTP Verified
                  </span>
                )}
              </div>

              {totpSetupData ? (
                <form onSubmit={handleVerifyTotpSetup} className="space-y-3">
                  <div className="flex flex-col items-center gap-2 p-3 rounded-2xl bg-slate-50 border border-slate-200">
                    <QRCodeSVG value={totpSetupData.otpauthUrl} size={140} />
                    <div className="flex items-center gap-1.5 text-[11px] font-mono text-slate-700">
                      <span>{totpSetupData.secret}</span>
                      <button
                        type="button"
                        onClick={() => copyText(totpSetupData.secret, 'TOTP secret')}
                        className="p-1 rounded hover:bg-slate-200 cursor-pointer"
                        title="Copy TOTP secret"
                      >
                        <Copy className="w-3 h-3" />
                      </button>
                    </div>
                  </div>
                  <input
                    type="text"
                    inputMode="numeric"
                    maxLength={6}
                    required
                    value={totpCodeInput}
                    onChange={(e) =>
                      setTotpCodeInput(e.target.value.replace(/\D/g, '').slice(0, 6))
                    }
                    placeholder="Enter 6-digit code from app"
                    className="w-full rounded-xl border border-slate-300 bg-slate-50 px-3.5 py-2 text-sm text-center tracking-[0.25em] font-bold text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
                  />
                  <div className="flex gap-2">
                    <button
                      type="button"
                      onClick={() => setTotpSetupData(null)}
                      className="flex-1 py-2 rounded-xl bg-slate-100 hover:bg-slate-200 text-slate-700 text-xs font-bold cursor-pointer"
                    >
                      Cancel
                    </button>
                    <button
                      type="submit"
                      disabled={totpBusy || totpCodeInput.length !== 6}
                      className="flex-1 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 disabled:opacity-50 text-white text-xs font-bold cursor-pointer"
                    >
                      Verify &amp; Enable
                    </button>
                  </div>
                </form>
              ) : profile.totpVerified ? (
                <div className="space-y-3">
                  <p className="text-xs text-slate-600 leading-relaxed">
                    Authenticator App sign-in is active for <strong>{profile.email}</strong>. You
                    can regenerate a new QR secret or disable TOTP anytime.
                  </p>
                  <div className="flex gap-2">
                    <button
                      type="button"
                      disabled={totpBusy}
                      onClick={handleSetupTotp}
                      className="flex-1 py-2 px-3 rounded-xl border border-slate-300 bg-white hover:bg-slate-50 text-slate-800 text-xs font-bold cursor-pointer"
                    >
                      Re-configure QR
                    </button>
                    <button
                      type="button"
                      disabled={totpBusy}
                      onClick={handleDisableTotp}
                      className="flex-1 py-2 px-3 rounded-xl bg-red-50 hover:bg-red-100 border border-red-200 text-red-700 text-xs font-bold cursor-pointer"
                    >
                      Disable TOTP
                    </button>
                  </div>
                </div>
              ) : (
                <div className="space-y-3">
                  <p className="text-xs text-slate-600 leading-relaxed">
                    Pair Google Authenticator, Authy, or 1Password to enable passwordless 6-digit
                    TOTP sign-in on <code>/admin/login</code>.
                  </p>
                  <button
                    type="button"
                    disabled={totpBusy}
                    onClick={handleSetupTotp}
                    className="w-full py-2.5 px-4 rounded-xl bg-emerald-600 hover:bg-emerald-700 disabled:opacity-50 text-white text-xs font-bold cursor-pointer"
                  >
                    {totpBusy ? 'Generating...' : 'Setup Authenticator QR'}
                  </button>
                </div>
              )}
            </div>
          </div>

          {/* MAIN ADMIN ONLY: Team Invitations & Role Management */}
          {profile.isMainAdmin && (
            <div className="bg-white rounded-3xl border border-slate-200 shadow-sm p-6 space-y-5">
              <div className="flex items-center gap-3">
                <div className="w-11 h-11 rounded-2xl bg-purple-50 text-purple-600 border border-purple-200 flex items-center justify-center">
                  <UserPlus className="w-5 h-5" />
                </div>
                <div>
                  <h2 className="text-lg font-extrabold text-slate-900">
                    Secondary Admin Team &amp; Role Invites
                  </h2>
                  <p className="text-xs text-slate-500">
                    Invite third-party emails with delegated Admin, Manager, or Viewer permissions.
                  </p>
                </div>
              </div>

              <form onSubmit={handleInviteAdmin} className="grid grid-cols-1 sm:grid-cols-12 gap-3">
                <input
                  type="email"
                  required
                  value={inviteEmail}
                  onChange={(e) => setInviteEmail(e.target.value)}
                  placeholder="teammate@example.com"
                  className="sm:col-span-6 rounded-xl border border-slate-300 bg-slate-50 px-3.5 py-2.5 text-sm text-slate-900 focus:bg-white focus:border-blue-500 focus:outline-none"
                />
                <select
                  value={inviteRole}
                  onChange={(e) =>
                    setInviteRole(e.target.value as 'ADMIN' | 'MANAGER' | 'VIEWER')
                  }
                  className="sm:col-span-3 rounded-xl border border-slate-300 bg-slate-50 px-3.5 py-2.5 text-sm font-bold text-slate-800 focus:bg-white focus:border-blue-500 focus:outline-none"
                >
                  <option value="ADMIN">ADMIN (Full Controls)</option>
                  <option value="MANAGER">MANAGER (AI &amp; Maintenance)</option>
                  <option value="VIEWER">VIEWER (Read-Only)</option>
                </select>
                <button
                  type="submit"
                  disabled={inviting}
                  className="sm:col-span-3 inline-flex items-center justify-center gap-2 py-2.5 px-4 rounded-xl bg-purple-600 hover:bg-purple-700 disabled:opacity-50 text-white text-xs font-bold cursor-pointer"
                >
                  {inviting ? (
                    <Loader2 className="w-4 h-4 animate-spin" />
                  ) : (
                    <Mail className="w-4 h-4" />
                  )}
                  <span>Send Admin Invite</span>
                </button>
              </form>

              {lastInviteResult && (
                <div className="rounded-2xl bg-slate-50 border border-slate-200 p-4 space-y-2 text-xs">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <span className="font-bold text-slate-800">
                      Invite Link for {lastInviteResult.email} ({lastInviteResult.role})
                    </span>
                    <button
                      type="button"
                      onClick={() => copyText(lastInviteResult.acceptUrl, 'Invite link')}
                      className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg bg-slate-900 text-white font-bold cursor-pointer"
                    >
                      <Copy className="w-3 h-3" />
                      <span>Copy Link</span>
                    </button>
                  </div>
                  <p className="font-mono text-[11px] text-slate-600 break-all">
                    {lastInviteResult.acceptUrl}
                  </p>
                  {!lastInviteResult.emailSent && lastInviteResult.emailError && (
                    <p className="text-amber-700 font-semibold">
                      Note: SMTP delivery skipped ({lastInviteResult.emailError}). Share the invite link above manually.
                    </p>
                  )}
                </div>
              )}

              {/* Team Members Table with fixed column widths so Ban/Unban toggles never shift columns */}
              <div className="overflow-x-auto">
                <table className="w-full min-w-[780px] table-fixed text-left text-xs">
                  <thead>
                    <tr className="border-b border-slate-200 text-slate-500 uppercase text-[11px]">
                      <th className="w-[29%] py-2 pr-3">Email</th>
                      <th className="w-[17%] py-2 pr-3">Role</th>
                      <th className="w-[10%] py-2 pr-3">TOTP</th>
                      <th className="w-[12%] py-2 pr-3">Status</th>
                      <th className="w-[15%] py-2 pr-3">Last Login</th>
                      <th className="w-[17%] py-2 text-right">Actions</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {teamUsers.map((member) => (
                      <tr key={member.id}>
                        <td className="py-2.5 pr-3 font-bold text-slate-900">
                          <div className="flex items-center gap-1.5 min-w-0">
                            <span className="truncate">{member.email}</span>
                            {member.isMainAdmin && (
                              <span className="px-1.5 py-0.5 rounded bg-blue-50 text-blue-700 text-[10px] font-extrabold shrink-0">
                                MAIN
                              </span>
                            )}
                          </div>
                        </td>
                        <td className="py-2.5 pr-3 font-semibold text-slate-700">
                          {member.isMainAdmin ? (
                            <span>{member.role}</span>
                          ) : (
                            <select
                              aria-label={`Role for ${member.email}`}
                              disabled={teamBusyId === member.id}
                              value={member.role}
                              onChange={(e) =>
                                handleRoleChange(
                                  member,
                                  e.target.value as 'ADMIN' | 'MANAGER' | 'VIEWER'
                                )
                              }
                              className="w-full max-w-[130px] rounded-lg border border-slate-300 bg-slate-50 px-2 py-1 text-xs font-bold text-slate-800 focus:bg-white focus:border-blue-500 focus:outline-none cursor-pointer disabled:opacity-50"
                            >
                              <option value="ADMIN">ADMIN</option>
                              <option value="MANAGER">MANAGER</option>
                              <option value="VIEWER">VIEWER</option>
                            </select>
                          )}
                        </td>
                        <td className="py-2.5 pr-3 whitespace-nowrap">
                          {member.totpVerified ? 'Verified' : 'Off'}
                        </td>
                        <td className="py-2.5 pr-3">
                          <span
                            className={`inline-flex items-center justify-center w-[74px] px-2 py-0.5 rounded-full text-[10px] font-extrabold ${
                              member.status === 'ACTIVE'
                                ? 'bg-emerald-50 text-emerald-700'
                                : 'bg-red-50 text-red-700'
                            }`}
                          >
                            {member.status}
                          </span>
                        </td>
                        <td className="py-2.5 pr-3 text-slate-500 whitespace-nowrap">
                          {formatDateTime(member.lastLoginAt)}
                        </td>
                        <td className="py-2.5 text-right whitespace-nowrap">
                          {!member.isMainAdmin ? (
                            <div className="inline-flex items-center justify-end gap-1.5">
                              <button
                                type="button"
                                disabled={teamBusyId === member.id}
                                onClick={() => handleBanToggle(member)}
                                className="inline-flex items-center justify-center gap-1 w-[84px] py-1 rounded-lg border border-amber-300 bg-amber-50 hover:bg-amber-100 text-amber-800 font-bold cursor-pointer disabled:opacity-50"
                              >
                                <Ban className="w-3 h-3 shrink-0" />
                                <span>{member.status === 'BANNED' ? 'Unban' : 'Ban'}</span>
                              </button>
                              <button
                                type="button"
                                disabled={teamBusyId === member.id}
                                onClick={() => setKickTarget(member)}
                                className="inline-flex items-center justify-center gap-1 w-[72px] py-1 rounded-lg border border-red-300 bg-red-50 hover:bg-red-100 text-red-700 font-bold cursor-pointer disabled:opacity-50"
                              >
                                <Trash2 className="w-3 h-3 shrink-0" />
                                <span>Kick</span>
                              </button>
                            </div>
                          ) : (
                            <span className="text-[11px] text-slate-400">Protected</span>
                          )}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>

              {pendingInvites.length > 0 && (
                <div className="pt-2 space-y-2">
                  <p className="text-xs font-extrabold uppercase tracking-wider text-slate-500">
                    Pending Invitations ({pendingInvites.length})
                  </p>
                  <div className="flex flex-wrap gap-2">
                    {pendingInvites.map((inv) => (
                      <span
                        key={inv.id}
                        className="inline-flex items-center gap-2 px-3 py-1.5 rounded-xl bg-purple-50 border border-purple-200 text-xs font-semibold text-purple-900"
                      >
                        <span>{inv.email}</span>
                        <span className="px-1.5 py-0.5 rounded bg-white text-[10px] font-extrabold">
                          {inv.role}
                        </span>
                      </span>
                    ))}
                  </div>
                </div>
              )}
            </div>
          )}

          {/* Full Login & Audit History */}
          <div className="bg-white rounded-3xl border border-slate-200 shadow-sm p-6 space-y-4">
            <div className="flex items-center gap-2">
              <Clock className="w-4 h-4 text-slate-500" />
              <h2 className="text-base font-extrabold text-slate-900">
                Login &amp; Security Audit Log
              </h2>
            </div>
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead>
                  <tr className="border-b border-slate-200 text-slate-500 uppercase text-[11px]">
                    <th className="py-2 pr-4">Timestamp</th>
                    <th className="py-2 pr-4">Admin Email</th>
                    <th className="py-2 pr-4">Action</th>
                    <th className="py-2 pr-4">Status</th>
                    <th className="py-2">IP Address</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {auditLogs.map((log) => (
                    <tr key={log.id}>
                      <td className="py-2.5 pr-4 text-slate-500 whitespace-nowrap">
                        {formatDateTime(log.createdAt)}
                      </td>
                      <td className="py-2.5 pr-4 font-bold text-slate-800">{log.adminEmail}</td>
                      <td className="py-2.5 pr-4 font-semibold text-slate-700">{log.action}</td>
                      <td className="py-2.5 pr-4">
                        <span
                          className={`px-2 py-0.5 rounded-full text-[10px] font-extrabold ${
                            log.status === 'SUCCESS'
                              ? 'bg-emerald-50 text-emerald-700'
                              : 'bg-red-50 text-red-700'
                          }`}
                        >
                          {log.status}
                        </span>
                      </td>
                      <td className="py-2.5 text-slate-500 font-mono text-[11px]">
                        {log.ipAddress || '-'}
                      </td>
                    </tr>
                  ))}
                  {auditLogs.length === 0 && (
                    <tr>
                      <td colSpan={5} className="py-6 text-center text-slate-400">
                        No audit entries available.
                      </td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      )}
      {/* Kick Confirmation Modal */}
      {kickTarget && (
        <div
          role="dialog"
          aria-modal="true"
          aria-labelledby="kick-modal-title"
          className="fixed inset-0 z-50 bg-slate-900/50 backdrop-blur-xs flex items-center justify-center p-4"
        >
          <div className="bg-white rounded-3xl border border-slate-200 shadow-2xl max-w-md w-full p-6 space-y-4">
            <div className="flex items-start gap-3">
              <div className="w-11 h-11 rounded-2xl bg-red-50 text-red-600 border border-red-200 flex items-center justify-center shrink-0">
                <ShieldAlert className="w-5 h-5" />
              </div>
              <div className="space-y-1">
                <h3 id="kick-modal-title" className="text-base font-extrabold text-slate-900">
                  Are you sure you want to kick this admin?
                </h3>
                <p className="text-xs text-slate-600 leading-relaxed">
                  Removing <strong>{kickTarget.email}</strong> ({kickTarget.role}) will revoke any pending invites and permanently delete their credentials from <code>admin_users</code>.
                </p>
              </div>
            </div>
            <div className="flex items-center justify-end gap-2 pt-2">
              <button
                type="button"
                disabled={teamBusyId === kickTarget.id}
                onClick={() => setKickTarget(null)}
                className="px-4 py-2 rounded-xl bg-slate-100 hover:bg-slate-200 text-slate-700 text-xs font-bold cursor-pointer disabled:opacity-50"
              >
                Cancel
              </button>
              <button
                type="button"
                disabled={teamBusyId === kickTarget.id}
                onClick={() => handleKickUser(kickTarget)}
                className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-red-600 hover:bg-red-700 text-white text-xs font-bold cursor-pointer disabled:opacity-50"
              >
                <Trash2 className="w-3.5 h-3.5" />
                <span>{teamBusyId === kickTarget.id ? 'Removing...' : 'Yes, Kick Admin'}</span>
              </button>
            </div>
          </div>
        </div>
      )}
    </Container>
  );
}
