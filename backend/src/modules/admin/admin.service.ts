import crypto from 'crypto';
import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import { env } from '../../config/env';
import { logger } from '../../utils/logger';
import { AdminRoleType } from '../../models/adminUser.model';
import { adminRepository, AdminRepository, AdminUserRecord } from './admin.repository';
import { smtpEmailService, SmtpEmailService } from './utils/email.service';
import {
  buildOtpAuthUri,
  generateTotpSecret,
  verifyTotpCode,
} from './utils/totp.util';

export interface RequestMeta {
  ipAddress?: string | null;
  userAgent?: string | null;
}

export interface JwtAdminPayload {
  sub: string;
  email: string;
  role: AdminRoleType;
  isMainAdmin: boolean;
}

export interface SanitizedAdminUser {
  id: string;
  email: string;
  role: AdminRoleType;
  isMainAdmin: boolean;
  status: string;
  totpVerified: boolean;
  invitedBy: string | null;
  lastLoginAt: string | null;
  createdAt: string;
}

export class AdminAuthError extends Error {
  public readonly statusCode: number;

  constructor(message: string, statusCode = 401) {
    super(message);
    this.name = 'AdminAuthError';
    this.statusCode = statusCode;
  }
}

export class AdminService {
  private readonly repo: AdminRepository;
  private readonly emailService: SmtpEmailService;

  constructor(
    repo: AdminRepository = adminRepository,
    emailService: SmtpEmailService = smtpEmailService
  ) {
    this.repo = repo;
    this.emailService = emailService;
  }

  public getJwtSecret(): string {
    return (
      (env.JWT_SECRET || '').trim() ||
      (env.APP_SECRET || '').trim() ||
      'droplink-admin-jwt-secret-change-in-production'
    );
  }

  public sanitizeUser(user: AdminUserRecord): SanitizedAdminUser {
    return {
      id: user.id,
      email: user.email,
      role: user.role,
      isMainAdmin: user.isMainAdmin,
      status: user.status,
      totpVerified: user.totpVerified,
      invitedBy: user.invitedBy,
      lastLoginAt: user.lastLoginAt ? new Date(user.lastLoginAt).toISOString() : null,
      createdAt: new Date(user.createdAt).toISOString(),
    };
  }

  public issueJwt(user: AdminUserRecord): string {
    const payload: JwtAdminPayload = {
      sub: user.id,
      email: user.email,
      role: user.role,
      isMainAdmin: user.isMainAdmin,
    };
    return jwt.sign(payload, this.getJwtSecret(), {
      expiresIn: (env.JWT_EXPIRES_IN || '7d') as jwt.SignOptions['expiresIn'],
    });
  }

  public verifyJwt(token: string): JwtAdminPayload {
    return jwt.verify(token, this.getJwtSecret()) as JwtAdminPayload;
  }

  public async ensureMainAdminSeeded(): Promise<void> {
    try {
      const mainEmail = (env.MAIN_ADMIN_EMAIL || 'heavydriver2030@gmail.com').toLowerCase().trim();
      const existing = await this.repo.findUserByEmail(mainEmail);
      if (existing) {
        if (!existing.isMainAdmin || existing.role !== 'MAIN_ADMIN') {
          await this.repo.updateUserByEmail(mainEmail, {
            role: 'MAIN_ADMIN',
            status: 'ACTIVE',
          });
        }
        return;
      }

      const tempPass = env.MAIN_ADMIN_TEMP_PASSWORD || '12345678';
      const passwordHash = await bcrypt.hash(tempPass, 10);
      await this.repo.upsertUser({
        email: mainEmail,
        passwordHash,
        role: 'MAIN_ADMIN',
        isMainAdmin: true,
        status: 'ACTIVE',
        invitedBy: 'SYSTEM_SEED',
      });
      logger.info(`🛡️ Seeded MAIN_ADMIN account: ${mainEmail}`);
    } catch (err) {
      logger.warn('⚠️ Unable to seed MAIN_ADMIN account on startup:', err);
    }
  }

  private async ensureActiveAdmin(email: string, actionLabel: string, meta?: RequestMeta): Promise<AdminUserRecord> {
    const cleanEmail = email.toLowerCase().trim();
    if (cleanEmail === (env.MAIN_ADMIN_EMAIL || 'heavydriver2030@gmail.com').toLowerCase().trim()) {
      await this.ensureMainAdminSeeded();
    }

    const user = await this.repo.findUserByEmail(cleanEmail);
    if (!user) {
      await this.repo.createAuditLog({
        adminEmail: cleanEmail,
        action: actionLabel,
        status: 'FAILED',
        ipAddress: meta?.ipAddress,
        userAgent: meta?.userAgent,
        details: { reason: 'Account not found' },
      });
      throw new AdminAuthError('Invalid credentials or account not registered as Admin.', 401);
    }

    if (user.status === 'BANNED' || user.status === 'SUSPENDED') {
      await this.repo.createAuditLog({
        adminEmail: cleanEmail,
        action: actionLabel,
        status: 'FAILED',
        ipAddress: meta?.ipAddress,
        userAgent: meta?.userAgent,
        details: { reason: `Account status: ${user.status}` },
      });
      throw new AdminAuthError(`This admin account is ${user.status.toLowerCase()}.`, 403);
    }

    if (user.status === 'INVITED') {
      throw new AdminAuthError('Please accept your email invitation link before logging in.', 403);
    }

    return user;
  }

  public async loginWithPassword(
    email: string,
    password: string,
    meta?: RequestMeta
  ): Promise<{ token: string; admin: SanitizedAdminUser }> {
    const user = await this.ensureActiveAdmin(email, 'LOGIN_PASSWORD', meta);
    const valid = await bcrypt.compare(password, user.passwordHash);
    if (!valid) {
      await this.repo.createAuditLog({
        adminEmail: user.email,
        action: 'LOGIN_PASSWORD',
        method: 'password',
        status: 'FAILED',
        ipAddress: meta?.ipAddress,
        userAgent: meta?.userAgent,
        details: { reason: 'Incorrect password' },
      });
      throw new AdminAuthError('Incorrect email or password.', 401);
    }

    const updated =
      (await this.repo.updateUserByEmail(user.email, { lastLoginAt: new Date() })) ?? user;
    await this.repo.createAuditLog({
      adminEmail: user.email,
      action: 'LOGIN_PASSWORD',
      method: 'password',
      status: 'SUCCESS',
      ipAddress: meta?.ipAddress,
      userAgent: meta?.userAgent,
    });

    return {
      token: this.issueJwt(updated),
      admin: this.sanitizeUser(updated),
    };
  }

  public async requestOtp(
    email: string,
    purpose: 'LOGIN' | 'RESET_PASSWORD',
    meta?: RequestMeta
  ): Promise<{ sent: boolean; message: string }> {
    const user = await this.ensureActiveAdmin(
      email,
      purpose === 'LOGIN' ? 'OTP_LOGIN_REQUEST' : 'FORGOT_PASSWORD_REQUEST',
      meta
    );

    const otp = crypto.randomInt(100000, 1000000).toString();
    const codeHash = await bcrypt.hash(otp, 10);
    const expiresAt = new Date(Date.now() + 10 * 60 * 1000);

    await this.repo.createOtp({
      email: user.email,
      purpose,
      codeHash,
      expiresAt,
    });

    const mailRes = await this.emailService.sendOtpEmail(user.email, otp, purpose);
    await this.repo.createAuditLog({
      adminEmail: user.email,
      action: purpose === 'LOGIN' ? 'OTP_LOGIN_REQUEST' : 'FORGOT_PASSWORD_REQUEST',
      method: 'gmail_smtp',
      status: mailRes.sent ? 'SUCCESS' : 'FAILED',
      ipAddress: meta?.ipAddress,
      userAgent: meta?.userAgent,
      details: mailRes.errorMessage ? { error: mailRes.errorMessage } : undefined,
    });

    if (!mailRes.sent) {
      throw new AdminAuthError(
        mailRes.errorMessage || 'Failed to send OTP email. Check SMTP settings.',
        503
      );
    }

    return {
      sent: true,
      message: `6-digit OTP sent to ${user.email}. Valid for 10 minutes.`,
    };
  }

  public async loginWithOtp(
    email: string,
    otp: string,
    meta?: RequestMeta
  ): Promise<{ token: string; admin: SanitizedAdminUser }> {
    const user = await this.ensureActiveAdmin(email, 'LOGIN_OTP', meta);
    const latestOtp = await this.repo.findLatestValidOtp(user.email, 'LOGIN');
    if (!latestOtp || !(await bcrypt.compare(otp.trim(), latestOtp.codeHash))) {
      await this.repo.createAuditLog({
        adminEmail: user.email,
        action: 'LOGIN_OTP',
        method: 'email_otp',
        status: 'FAILED',
        ipAddress: meta?.ipAddress,
        userAgent: meta?.userAgent,
        details: { reason: 'Invalid or expired OTP' },
      });
      throw new AdminAuthError('Invalid or expired OTP code.', 401);
    }

    await this.repo.consumeOtp(user.email, 'LOGIN');
    const updated =
      (await this.repo.updateUserByEmail(user.email, { lastLoginAt: new Date() })) ?? user;
    await this.repo.createAuditLog({
      adminEmail: user.email,
      action: 'LOGIN_OTP',
      method: 'email_otp',
      status: 'SUCCESS',
      ipAddress: meta?.ipAddress,
      userAgent: meta?.userAgent,
    });

    return {
      token: this.issueJwt(updated),
      admin: this.sanitizeUser(updated),
    };
  }

  public async loginWithTotp(
    email: string,
    totpCode: string,
    meta?: RequestMeta
  ): Promise<{ token: string; admin: SanitizedAdminUser }> {
    const user = await this.ensureActiveAdmin(email, 'LOGIN_TOTP', meta);
    if (!user.totpVerified || !user.totpSecret) {
      throw new AdminAuthError(
        'Authenticator (TOTP) is not yet enabled on this account. Sign in with Password or Email OTP and enable TOTP in Profile.',
        400
      );
    }

    const ok = verifyTotpCode(user.totpSecret, totpCode);
    if (!ok) {
      await this.repo.createAuditLog({
        adminEmail: user.email,
        action: 'LOGIN_TOTP',
        method: 'totp',
        status: 'FAILED',
        ipAddress: meta?.ipAddress,
        userAgent: meta?.userAgent,
        details: { reason: 'Invalid TOTP code' },
      });
      throw new AdminAuthError('Invalid 6-digit authenticator code.', 401);
    }

    const updated =
      (await this.repo.updateUserByEmail(user.email, { lastLoginAt: new Date() })) ?? user;
    await this.repo.createAuditLog({
      adminEmail: user.email,
      action: 'LOGIN_TOTP',
      method: 'totp',
      status: 'SUCCESS',
      ipAddress: meta?.ipAddress,
      userAgent: meta?.userAgent,
    });

    return {
      token: this.issueJwt(updated),
      admin: this.sanitizeUser(updated),
    };
  }

  public async resetPasswordWithOtp(
    email: string,
    otp: string,
    newPassword: string,
    meta?: RequestMeta
  ): Promise<{ message: string }> {
    const user = await this.ensureActiveAdmin(email, 'PASSWORD_RESET_OTP', meta);
    const latestOtp = await this.repo.findLatestValidOtp(user.email, 'RESET_PASSWORD');

    if (!latestOtp || !(await bcrypt.compare(otp.trim(), latestOtp.codeHash))) {
      await this.repo.createAuditLog({
        adminEmail: user.email,
        action: 'PASSWORD_RESET_OTP',
        status: 'FAILED',
        ipAddress: meta?.ipAddress,
        userAgent: meta?.userAgent,
        details: { reason: 'Invalid or expired reset OTP' },
      });
      throw new AdminAuthError('Invalid or expired password reset OTP.', 400);
    }

    const passwordHash = await bcrypt.hash(newPassword, 10);
    await this.repo.updateUserByEmail(user.email, { passwordHash });
    await this.repo.consumeOtp(user.email, 'RESET_PASSWORD');

    await this.repo.createAuditLog({
      adminEmail: user.email,
      action: 'PASSWORD_RESET_OTP',
      status: 'SUCCESS',
      ipAddress: meta?.ipAddress,
      userAgent: meta?.userAgent,
    });

    return { message: 'Password updated successfully. You can now sign in with your new password.' };
  }

  public async changePasswordInProfile(
    email: string,
    currentPassword: string,
    newPassword: string,
    otp: string,
    meta?: RequestMeta
  ): Promise<{ message: string }> {
    const user = await this.ensureActiveAdmin(email, 'PROFILE_PASSWORD_RESET', meta);
    const matches = await bcrypt.compare(currentPassword, user.passwordHash);
    if (!matches) {
      throw new AdminAuthError('Current password is incorrect.', 400);
    }

    const latestOtp = await this.repo.findLatestValidOtp(user.email, 'RESET_PASSWORD');
    if (!latestOtp || !(await bcrypt.compare(otp.trim(), latestOtp.codeHash))) {
      await this.repo.createAuditLog({
        adminEmail: user.email,
        action: 'PROFILE_PASSWORD_RESET',
        status: 'FAILED',
        ipAddress: meta?.ipAddress,
        userAgent: meta?.userAgent,
        details: { reason: 'Invalid or expired email OTP' },
      });
      throw new AdminAuthError('Invalid or expired 6-digit email OTP verification code.', 400);
    }

    const passwordHash = await bcrypt.hash(newPassword, 10);
    await this.repo.updateUserByEmail(user.email, { passwordHash });
    await this.repo.consumeOtp(user.email, 'RESET_PASSWORD');

    await this.repo.createAuditLog({
      adminEmail: user.email,
      action: 'PROFILE_PASSWORD_RESET',
      status: 'SUCCESS',
      ipAddress: meta?.ipAddress,
      userAgent: meta?.userAgent,
    });

    return { message: 'Password updated successfully.' };
  }

  public async setupTotp(
    email: string,
    meta?: RequestMeta
  ): Promise<{ secret: string; otpauthUrl: string }> {
    const user = await this.ensureActiveAdmin(email, 'TOTP_SETUP_INIT', meta);
    const secret = generateTotpSecret();
    await this.repo.updateUserByEmail(user.email, {
      totpSecret: secret,
      totpVerified: false,
    });

    await this.repo.createAuditLog({
      adminEmail: user.email,
      action: 'TOTP_SETUP_INIT',
      status: 'SUCCESS',
      ipAddress: meta?.ipAddress,
      userAgent: meta?.userAgent,
    });

    return {
      secret,
      otpauthUrl: buildOtpAuthUri(user.email, secret),
    };
  }

  public async verifyTotpSetup(
    email: string,
    code: string,
    meta?: RequestMeta
  ): Promise<SanitizedAdminUser> {
    const user = await this.ensureActiveAdmin(email, 'TOTP_VERIFIED', meta);
    if (!user.totpSecret) {
      throw new AdminAuthError('Please generate a TOTP setup QR first.', 400);
    }

    if (!verifyTotpCode(user.totpSecret, code)) {
      await this.repo.createAuditLog({
        adminEmail: user.email,
        action: 'TOTP_VERIFIED',
        status: 'FAILED',
        ipAddress: meta?.ipAddress,
        userAgent: meta?.userAgent,
      });
      throw new AdminAuthError('Invalid 6-digit authenticator code.', 400);
    }

    const updated =
      (await this.repo.updateUserByEmail(user.email, { totpVerified: true })) ?? user;
    await this.repo.createAuditLog({
      adminEmail: user.email,
      action: 'TOTP_VERIFIED',
      status: 'SUCCESS',
      ipAddress: meta?.ipAddress,
      userAgent: meta?.userAgent,
    });
    return this.sanitizeUser(updated);
  }

  public async disableTotp(email: string, meta?: RequestMeta): Promise<SanitizedAdminUser> {
    const user = await this.ensureActiveAdmin(email, 'TOTP_DISABLED', meta);
    const updated =
      (await this.repo.updateUserByEmail(user.email, {
        totpSecret: null,
        totpVerified: false,
      })) ?? user;

    await this.repo.createAuditLog({
      adminEmail: user.email,
      action: 'TOTP_DISABLED',
      status: 'SUCCESS',
      ipAddress: meta?.ipAddress,
      userAgent: meta?.userAgent,
    });
    return this.sanitizeUser(updated);
  }

  public async inviteSecondaryAdmin(params: {
    mainAdminEmail: string;
    targetEmail: string;
    role: 'ADMIN' | 'MANAGER' | 'VIEWER';
    originUrl?: string;
    meta?: RequestMeta;
  }): Promise<{
    inviteEmail: string;
    role: string;
    emailSent: boolean;
    emailError?: string;
    acceptUrl: string;
  }> {
    const cleanTarget = params.targetEmail.toLowerCase().trim();
    const mainEmail = (env.MAIN_ADMIN_EMAIL || 'heavydriver2030@gmail.com').toLowerCase().trim();
    if (cleanTarget === mainEmail) {
      throw new AdminAuthError('Cannot invite the main administrator email.', 400);
    }

    const existing = await this.repo.findUserByEmail(cleanTarget);
    if (existing && existing.status === 'ACTIVE') {
      throw new AdminAuthError(`${cleanTarget} is already an active admin (${existing.role}).`, 400);
    }

    const expiresAt = new Date(Date.now() + 48 * 60 * 60 * 1000);
    const invite = await this.repo.createInvite({
      email: cleanTarget,
      role: params.role,
      invitedBy: params.mainAdminEmail,
      expiresAt,
    });

    const placeholderHash = await bcrypt.hash(crypto.randomBytes(24).toString('hex'), 10);
    await this.repo.upsertUser({
      email: cleanTarget,
      passwordHash: existing?.passwordHash || placeholderHash,
      role: params.role,
      isMainAdmin: false,
      status: 'INVITED',
      invitedBy: params.mainAdminEmail,
    });

    const baseFrontendUrl = (params.originUrl || env.CLIENT_URL || 'https://droplink-indol.vercel.app').replace(
      /\/+$/,
      ''
    );
    const acceptUrl = `${baseFrontendUrl}/admin/accept-invite?token=${invite.token}`;

    const mailRes = await this.emailService.sendAdminInviteEmail({
      toEmail: cleanTarget,
      role: params.role,
      invitedBy: params.mainAdminEmail,
      acceptUrl,
    });

    await this.repo.createAuditLog({
      adminEmail: params.mainAdminEmail,
      action: 'ADMIN_INVITED',
      status: 'SUCCESS',
      ipAddress: params.meta?.ipAddress,
      userAgent: params.meta?.userAgent,
      details: { targetEmail: cleanTarget, role: params.role, emailSent: mailRes.sent },
    });

    return {
      inviteEmail: cleanTarget,
      role: params.role,
      emailSent: mailRes.sent,
      emailError: mailRes.errorMessage,
      acceptUrl,
    };
  }

  public async getInviteDetails(token: string): Promise<{
    email: string;
    role: AdminRoleType;
    invitedBy: string;
    status: string;
    expiresAt: string;
  }> {
    const invite = await this.repo.findInviteByToken(token);
    if (!invite) {
      throw new AdminAuthError('Invitation link is invalid or no longer exists.', 404);
    }
    if (invite.status !== 'PENDING') {
      throw new AdminAuthError(`Invitation has already been ${invite.status.toLowerCase()}.`, 400);
    }
    if (invite.expiresAt < new Date()) {
      throw new AdminAuthError('Invitation link has expired.', 400);
    }

    return {
      email: invite.email,
      role: invite.role,
      invitedBy: invite.invitedBy,
      status: invite.status,
      expiresAt: invite.expiresAt.toISOString(),
    };
  }

  public async acceptInvite(
    token: string,
    password: string,
    meta?: RequestMeta
  ): Promise<{ token: string; admin: SanitizedAdminUser }> {
    const invite = await this.repo.findInviteByToken(token);
    if (!invite || invite.status !== 'PENDING' || invite.expiresAt < new Date()) {
      throw new AdminAuthError('Invitation link is invalid, expired, or already used.', 400);
    }

    const passwordHash = await bcrypt.hash(password, 10);
    const admin = await this.repo.upsertUser({
      email: invite.email,
      passwordHash,
      role: invite.role,
      isMainAdmin: false,
      status: 'ACTIVE',
      invitedBy: invite.invitedBy,
    });

    await this.repo.markInviteAccepted(token);
    const updated = (await this.repo.updateUserByEmail(admin.email, { lastLoginAt: new Date() })) ?? admin;

    await this.repo.createAuditLog({
      adminEmail: admin.email,
      action: 'ADMIN_INVITE_ACCEPTED',
      status: 'SUCCESS',
      ipAddress: meta?.ipAddress,
      userAgent: meta?.userAgent,
      details: { role: admin.role, invitedBy: invite.invitedBy },
    });

    return {
      token: this.issueJwt(updated),
      admin: this.sanitizeUser(updated),
    };
  }

  public async updateSecondaryAdminRole(params: {
    mainAdminEmail: string;
    targetIdOrEmail: string;
    role: 'ADMIN' | 'MANAGER' | 'VIEWER';
    meta?: RequestMeta;
  }): Promise<SanitizedAdminUser> {
    const target = await this.repo.findUserByIdOrEmail(params.targetIdOrEmail);
    if (!target) {
      throw new AdminAuthError('Admin user not found.', 404);
    }
    if (
      target.isMainAdmin ||
      target.email === (env.MAIN_ADMIN_EMAIL || 'heavydriver2030@gmail.com').toLowerCase()
    ) {
      throw new AdminAuthError('Cannot modify role of the main administrator.', 403);
    }

    const previousRole = target.role;
    const updated =
      (await this.repo.updateUserByEmail(target.email, { role: params.role })) ?? target;

    await this.repo.createAuditLog({
      adminEmail: params.mainAdminEmail,
      action: 'ADMIN_ROLE_UPDATED',
      status: 'SUCCESS',
      ipAddress: params.meta?.ipAddress,
      userAgent: metaAgent(params.meta),
      details: { targetEmail: target.email, previousRole, newRole: params.role },
    });

    return this.sanitizeUser(updated);
  }

  public async banOrUnbanAdmin(params: {
    mainAdminEmail: string;
    targetIdOrEmail: string;
    ban: boolean;
    meta?: RequestMeta;
  }): Promise<SanitizedAdminUser> {
    const target = await this.repo.findUserByIdOrEmail(params.targetIdOrEmail);
    if (!target) {
      throw new AdminAuthError('Admin user not found.', 404);
    }
    if (target.isMainAdmin || target.email === (env.MAIN_ADMIN_EMAIL || 'heavydriver2030@gmail.com').toLowerCase()) {
      throw new AdminAuthError('Cannot ban or suspend the main administrator.', 403);
    }

    const nextStatus = params.ban ? 'BANNED' : 'ACTIVE';
    const updated = (await this.repo.updateUserByEmail(target.email, { status: nextStatus })) ?? target;

    await this.repo.createAuditLog({
      adminEmail: params.mainAdminEmail,
      action: params.ban ? 'ADMIN_BANNED' : 'ADMIN_UNBANNED',
      status: 'SUCCESS',
      ipAddress: params.meta?.ipAddress,
      userAgent: metaAgent(params.meta),
      details: { targetEmail: target.email, nextStatus },
    });

    return this.sanitizeUser(updated);
  }

  public async kickAdmin(params: {
    mainAdminEmail: string;
    targetIdOrEmail: string;
    meta?: RequestMeta;
  }): Promise<{ deletedEmail: string }> {
    const target = await this.repo.findUserByIdOrEmail(params.targetIdOrEmail);
    if (!target) {
      throw new AdminAuthError('Admin user not found.', 404);
    }
    if (target.isMainAdmin || target.email === (env.MAIN_ADMIN_EMAIL || 'heavydriver2030@gmail.com').toLowerCase()) {
      throw new AdminAuthError('Cannot kick or remove the main administrator.', 403);
    }

    await this.repo.revokePendingInvitesForEmail(target.email);
    await this.repo.deleteUserByEmail(target.email);

    await this.repo.createAuditLog({
      adminEmail: params.mainAdminEmail,
      action: 'ADMIN_KICKED',
      status: 'SUCCESS',
      ipAddress: params.meta?.ipAddress,
      userAgent: metaAgent(params.meta),
      details: { targetEmail: target.email, previousRole: target.role },
    });

    return { deletedEmail: target.email };
  }

  public async leavePosition(email: string, meta?: RequestMeta): Promise<{ deletedEmail: string }> {
    const user = await this.ensureActiveAdmin(email, 'ADMIN_LEFT_POSITION', meta);
    const mainEmail = (env.MAIN_ADMIN_EMAIL || 'heavydriver2030@gmail.com').toLowerCase().trim();
    if (user.isMainAdmin || user.email === mainEmail) {
      throw new AdminAuthError('Main administrator cannot resign via Leave Position.', 403);
    }

    await this.repo.revokePendingInvitesForEmail(user.email);
    await this.repo.deleteUserByEmail(user.email);

    await this.repo.createAuditLog({
      adminEmail: user.email,
      action: 'ADMIN_LEFT_POSITION',
      status: 'SUCCESS',
      ipAddress: meta?.ipAddress,
      userAgent: metaAgent(meta),
      details: { previousRole: user.role },
    });

    return { deletedEmail: user.email };
  }
}

function metaAgent(meta?: RequestMeta): string | null | undefined {
  return meta?.userAgent;
}

export const adminService = new AdminService();
