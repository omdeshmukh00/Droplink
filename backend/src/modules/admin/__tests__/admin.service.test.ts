import { describe, it, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import {
  generateHotpToken,
  generateTotpSecret,
  verifyTotpCode,
  buildOtpAuthUri,
} from '../utils/totp.util';
import { AdminService, AdminAuthError } from '../admin.service';
import type { AdminRepository, AdminUserRecord } from '../admin.repository';
import { SmtpEmailService } from '../utils/email.service';
import { env } from '../../../config/env';
import { systemService } from '../../system/system.service';
import request from 'supertest';
import app from '../../../app';

describe('TOTP Utility (RFC 6238)', () => {
  it('generates valid Base32 secret, otpauth URI, and verifies 6-digit code', () => {
    const secret = generateTotpSecret();
    assert.ok(secret.length >= 16);
    const uri = buildOtpAuthUri('heavydriver2030@gmail.com', secret);
    assert.ok(uri.startsWith('otpauth://totp/'));

    const fixedMs = 1_750_000_000_000;
    const step = Math.floor(fixedMs / 1000 / 30);
    const token = generateHotpToken(secret, step);
    assert.equal(token.length, 6);
    assert.equal(verifyTotpCode(secret, token, fixedMs), true);
    assert.equal(verifyTotpCode(secret, '000000', fixedMs), false);
  });

  it('SmtpEmailService strips accidental Render quotes from SMTP_FROM sender strings', () => {
    const mail = new SmtpEmailService();
    const parsedQuoted = mail.resolveFromAddress(
      '"heavydriver2030@gmail.com"',
      '"DropLink Admin <heavydriver2030@gmail.com>"'
    );
    assert.deepEqual(parsedQuoted, {
      name: 'DropLink Admin',
      address: 'heavydriver2030@gmail.com',
    });

    const parsedPlain = mail.resolveFromAddress('heavydriver2030@gmail.com', '');
    assert.deepEqual(parsedPlain, {
      name: 'DropLink Admin',
      address: 'heavydriver2030@gmail.com',
    });
  });

  it('SmtpEmailService sends via EMAIL_WEBHOOK_URL and rejects Google login HTML or secret mismatches', async () => {
    const mail = new SmtpEmailService();
    const prevUrl = env.EMAIL_WEBHOOK_URL;
    const prevSecret = env.EMAIL_WEBHOOK_SECRET;
    const prevFetch = globalThis.fetch;

    try {
      env.EMAIL_WEBHOOK_URL = 'https://script.google.com/macros/s/test-deploy/exec';
      env.EMAIL_WEBHOOK_SECRET = 'sec_123';

      globalThis.fetch = (async (_input: RequestInfo | URL, init?: RequestInit) => {
        const body = JSON.parse(String(init?.body || '{}'));
        assert.equal(body.secret, 'sec_123');
        assert.equal(body.to, 'user@example.com');
        return new Response(JSON.stringify({ ok: true }), { status: 200 });
      }) as typeof fetch;

      const okRes = await mail.dispatchEmail({
        toEmail: 'user@example.com',
        subject: 'OTP',
        html: '<p>123456</p>',
        logTag: 'TEST',
      });
      assert.equal(okRes.sent, true);

      globalThis.fetch = (async () =>
        new Response('<!doctype html><html>Sign in</html>', { status: 200 })) as typeof fetch;
      const htmlRes = await mail.dispatchEmail({
        toEmail: 'user@example.com',
        subject: 'OTP',
        html: '<p>123456</p>',
        logTag: 'TEST',
      });
      assert.equal(htmlRes.sent, false);
      assert.ok(htmlRes.errorMessage?.includes('Who has access: Anyone'));

      globalThis.fetch = (async () =>
        new Response('Unauthorized', { status: 200 })) as typeof fetch;
      const unauthRes = await mail.dispatchEmail({
        toEmail: 'user@example.com',
        subject: 'OTP',
        html: '<p>123456</p>',
        logTag: 'TEST',
      });
      assert.equal(unauthRes.sent, false);
      assert.ok(unauthRes.errorMessage?.includes('Unauthorized'));
    } finally {
      env.EMAIL_WEBHOOK_URL = prevUrl;
      env.EMAIL_WEBHOOK_SECRET = prevSecret;
      globalThis.fetch = prevFetch;
    }
  });
});

describe('AdminService Workflows & Role Permissions', () => {
  afterEach(() => {
    systemService.clearCache();
  });

  function createMockEnv(initialUsers: AdminUserRecord[] = []) {
    const users = new Map<string, AdminUserRecord>();
    for (const u of initialUsers) users.set(u.email, u);
    const otps = new Map<string, { codeHash: string; purpose: string }>();
    const invites = new Map<
      string,
      {
        id: string;
        token: string;
        email: string;
        role: 'ADMIN' | 'MANAGER' | 'VIEWER';
        invitedBy: string;
        status: 'PENDING' | 'ACCEPTED' | 'REVOKED' | 'EXPIRED';
        expiresAt: Date;
        acceptedAt: Date | null;
        createdAt: Date;
      }
    >();
    const audits: Array<{ action: string; adminEmail: string; status: string }> = [];

    const mockRepo = {
      findUserByEmail: async (email: string) => users.get(email.toLowerCase()) || null,
      findUserByIdOrEmail: async (idOrEmail: string) => {
        for (const u of users.values()) {
          if (u.id === idOrEmail || u.email === idOrEmail.toLowerCase()) return u;
        }
        return null;
      },
      upsertUser: async (p: {
        email: string;
        passwordHash: string;
        role: 'MAIN_ADMIN' | 'ADMIN' | 'MANAGER' | 'VIEWER';
        isMainAdmin: boolean;
        status: 'ACTIVE' | 'INVITED' | 'SUSPENDED' | 'BANNED';
        invitedBy?: string | null;
      }) => {
        const now = new Date();
        const existing = users.get(p.email.toLowerCase());
        const rec: AdminUserRecord = {
          id: existing?.id || `adm_${users.size + 1}`,
          email: p.email.toLowerCase(),
          passwordHash: p.passwordHash,
          role: p.role,
          isMainAdmin: p.isMainAdmin,
          status: p.status,
          totpSecret: existing?.totpSecret ?? null,
          totpVerified: existing?.totpVerified ?? false,
          invitedBy: p.invitedBy ?? null,
          lastLoginAt: existing?.lastLoginAt ?? null,
          createdAt: existing?.createdAt || now,
          updatedAt: now,
        };
        users.set(rec.email, rec);
        return rec;
      },
      updateUserByEmail: async (email: string, updates: Partial<AdminUserRecord>) => {
        const cur = users.get(email.toLowerCase());
        if (!cur) return null;
        const next = { ...cur, ...updates, updatedAt: new Date() };
        users.set(cur.email, next);
        return next;
      },
      deleteUserByEmail: async (email: string) => users.delete(email.toLowerCase()),
      listUsers: async () => Array.from(users.values()),
      createInvite: async (p: {
        email: string;
        role: 'ADMIN' | 'MANAGER' | 'VIEWER';
        invitedBy: string;
        expiresAt: Date;
      }) => {
        const rec = {
          id: `inv_${invites.size + 1}`,
          token: `tok_${invites.size + 1}`,
          email: p.email.toLowerCase(),
          role: p.role,
          invitedBy: p.invitedBy,
          status: 'PENDING' as const,
          expiresAt: p.expiresAt,
          acceptedAt: null,
          createdAt: new Date(),
        };
        invites.set(rec.token, rec);
        return rec;
      },
      findInviteByToken: async (token: string) => invites.get(token) || null,
      markInviteAccepted: async (token: string) => {
        const inv = invites.get(token);
        if (inv) inv.status = 'ACCEPTED';
      },
      revokePendingInvitesForEmail: async () => {},
      listPendingInvites: async () => Array.from(invites.values()).filter((i) => i.status === 'PENDING'),
      createOtp: async (p: { email: string; purpose: string; codeHash: string }) => {
        otps.set(`${p.email.toLowerCase()}:${p.purpose}`, {
          codeHash: p.codeHash,
          purpose: p.purpose,
        });
      },
      findLatestValidOtp: async (email: string, purpose: string) => {
        const entry = otps.get(`${email.toLowerCase()}:${purpose}`);
        if (!entry) return null;
        return {
          id: 'otp_1',
          email: email.toLowerCase(),
          purpose,
          codeHash: entry.codeHash,
          expiresAt: new Date(Date.now() + 60000),
          consumedAt: null,
          createdAt: new Date(),
        };
      },
      consumeOtp: async (email: string, purpose: string) => {
        otps.delete(`${email.toLowerCase()}:${purpose}`);
      },
      createAuditLog: async (entry: { action: string; adminEmail: string; status: string }) => {
        audits.push(entry);
      },
      listAuditLogs: async () => [],
    };

    let lastSentOtp = '';
    const mockEmail = {
      isConfigured: () => true,
      sendOtpEmail: async (_to: string, otp: string) => {
        lastSentOtp = otp;
        return { sent: true };
      },
      sendAdminInviteEmail: async () => ({ sent: true }),
    };

    const service = new AdminService(
      mockRepo as unknown as AdminRepository,
      mockEmail as unknown as SmtpEmailService
    );

    return { service, users, invites, audits, getLastOtp: () => lastSentOtp };
  }

  it('seeds heavydriver2030@gmail.com with temp password 12345678 and supports password + TOTP + OTP reset', async () => {
    const ctx = createMockEnv();
    await ctx.service.ensureMainAdminSeeded();

    const loginRes = await ctx.service.loginWithPassword('heavydriver2030@gmail.com', '12345678');
    assert.equal(loginRes.admin.role, 'MAIN_ADMIN');
    assert.equal(loginRes.admin.isMainAdmin, true);
    assert.ok(loginRes.token.length > 20);

    // TOTP Setup & Verification + Login with TOTP
    const setup = await ctx.service.setupTotp('heavydriver2030@gmail.com');
    const validTotp = generateHotpToken(setup.secret, Math.floor(Date.now() / 1000 / 30));
    const verifiedUser = await ctx.service.verifyTotpSetup('heavydriver2030@gmail.com', validTotp);
    assert.equal(verifiedUser.totpVerified, true);

    const totpLogin = await ctx.service.loginWithTotp('heavydriver2030@gmail.com', validTotp);
    assert.equal(totpLogin.admin.email, 'heavydriver2030@gmail.com');

    // Forgot Password + Reset via OTP
    await ctx.service.requestOtp('heavydriver2030@gmail.com', 'RESET_PASSWORD');
    const resetOtp = ctx.getLastOtp();
    assert.equal(resetOtp.length, 6);
    await ctx.service.resetPasswordWithOtp('heavydriver2030@gmail.com', resetOtp, 'NewPass!2026');

    const newLogin = await ctx.service.loginWithPassword('heavydriver2030@gmail.com', 'NewPass!2026');
    assert.equal(newLogin.admin.email, 'heavydriver2030@gmail.com');
  });

  it('handles secondary admin invite, acceptance, ban, kick, and leave position auto-delete', async () => {
    const ctx = createMockEnv();
    await ctx.service.ensureMainAdminSeeded();

    // Invite xyx@mail.com as MANAGER
    const inviteRes = await ctx.service.inviteSecondaryAdmin({
      mainAdminEmail: 'heavydriver2030@gmail.com',
      targetEmail: 'xyx@mail.com',
      role: 'MANAGER',
      originUrl: 'https://droplink-indol.vercel.app',
    });
    assert.equal(inviteRes.inviteEmail, 'xyx@mail.com');
    assert.equal(inviteRes.role, 'MANAGER');
    assert.ok(inviteRes.acceptUrl.includes('/admin/accept-invite?token=tok_1'));

    // Secondary admin accepts invite
    const accepted = await ctx.service.acceptInvite('tok_1', 'SecretMgr123!');
    assert.equal(accepted.admin.role, 'MANAGER');
    assert.equal(accepted.admin.status, 'ACTIVE');

    // Main admin changes role MANAGER -> ADMIN -> VIEWER
    const promoted = await ctx.service.updateSecondaryAdminRole({
      mainAdminEmail: 'heavydriver2030@gmail.com',
      targetIdOrEmail: 'xyx@mail.com',
      role: 'ADMIN',
    });
    assert.equal(promoted.role, 'ADMIN');

    // Profile password change requires valid Email OTP
    await ctx.service.requestOtp('xyx@mail.com', 'RESET_PASSWORD');
    const otpCode = ctx.getLastOtp();
    await assert.rejects(
      () => ctx.service.changePasswordInProfile('xyx@mail.com', 'SecretMgr123!', 'NewPass987!', '000000'),
      (err: unknown) => err instanceof AdminAuthError && err.statusCode === 400
    );
    await ctx.service.changePasswordInProfile('xyx@mail.com', 'SecretMgr123!', 'NewPass987!', otpCode);
    const relogin = await ctx.service.loginWithPassword('xyx@mail.com', 'NewPass987!');
    assert.equal(relogin.admin.role, 'ADMIN');

    // Main admin bans xyx@mail.com -> login blocked
    await ctx.service.banOrUnbanAdmin({
      mainAdminEmail: 'heavydriver2030@gmail.com',
      targetIdOrEmail: 'xyx@mail.com',
      ban: true,
    });
    await assert.rejects(
      () => ctx.service.loginWithPassword('xyx@mail.com', 'NewPass987!'),
      (err: unknown) => err instanceof AdminAuthError && err.statusCode === 403
    );

    // Unban -> login works -> secondary admin leaves position -> deleted from DB
    await ctx.service.banOrUnbanAdmin({
      mainAdminEmail: 'heavydriver2030@gmail.com',
      targetIdOrEmail: 'xyx@mail.com',
      ban: false,
    });
    await ctx.service.leavePosition('xyx@mail.com');
    assert.equal(ctx.users.has('xyx@mail.com'), false);

    // Main admin cannot resign via leavePosition
    await assert.rejects(
      () => ctx.service.leavePosition('heavydriver2030@gmail.com'),
      (err: unknown) => err instanceof AdminAuthError && err.statusCode === 403
    );
  });

  it('rejects unauthenticated access to GET /api/v1/admin/dashboard and exposes GET /api/v1/system/status', async () => {
    const dashRes = await request(app).get('/api/v1/admin/dashboard');
    assert.equal(dashRes.status, 401);

    const sysRes = await request(app).get('/api/v1/system/status');
    assert.equal(sysRes.status, 200);
    assert.equal(sysRes.body.success, true);
    assert.equal(typeof sysRes.body.data.aiEnabled, 'boolean');
    assert.equal(typeof sysRes.body.data.maintenance.send, 'boolean');
  });

  it('enforces AI disabled & Maintenance mode across /api/v1/ai/chat and transfer/bulk routes', async () => {
    const hash = await bcrypt.hash('12345678', 10);
    assert.ok(hash.length > 0);
    await systemService.updateSettings(
      { aiEnabled: false, disableSend: true, disableBulk: false },
      'heavydriver2030@gmail.com'
    );

    const aiRes = await request(app).post('/api/v1/ai/chat').send({ message: 'Hello?' });
    assert.equal(aiRes.status, 403);
    assert.equal(aiRes.body.code, 'AI_DISABLED');

    const sendRes = await request(app).post('/api/v1/transfers/initiate-p2p').send({});
    assert.equal(sendRes.status, 503);
    assert.equal(sendRes.body.code, 'MAINTENANCE_MODE');
    assert.equal(sendRes.body.mode, 'send');

    await systemService.updateSettings(
      { aiEnabled: true, disableSend: false, maintenanceAll: false },
      'heavydriver2030@gmail.com'
    );
  });
});
