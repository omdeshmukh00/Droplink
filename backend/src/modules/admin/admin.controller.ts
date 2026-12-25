import { Request, Response } from 'express';
import { z } from 'zod';
import { HttpStatusCodes } from '../../constants/httpStatusCodes';
import { systemService } from '../system/system.service';
import { aiService } from '../ai/ai.service';
import { smtpEmailService } from './utils/email.service';
import { adminRepository } from './admin.repository';
import { adminService, AdminAuthError, RequestMeta } from './admin.service';
import { AuthenticatedAdminRequest } from './admin.middleware';

function extractMeta(req: Request): RequestMeta {
  return {
    ipAddress: req.ip || req.socket.remoteAddress || null,
    userAgent: req.get('user-agent') || null,
  };
}

function handleAdminError(res: Response, error: unknown): Response {
  if (error instanceof AdminAuthError) {
    return res.status(error.statusCode).json({
      success: false,
      message: error.message,
    });
  }
  const msg = error instanceof Error ? error.message : 'Admin request failed';
  return res.status(HttpStatusCodes.INTERNAL_SERVER_ERROR).json({
    success: false,
    message: msg,
  });
}

const emailPassSchema = z.object({
  email: z.string().email('Enter a valid email address'),
  password: z.string().min(1, 'Password is required'),
});

const requestOtpSchema = z.object({
  email: z.string().email('Enter a valid email address'),
});

const verifyOtpSchema = z.object({
  email: z.string().email('Enter a valid email address'),
  otp: z.string().trim().regex(/^\d{6}$/, 'OTP must be a 6-digit code'),
});

const verifyTotpSchema = z.object({
  email: z.string().email('Enter a valid email address'),
  code: z.string().trim().regex(/^\d{6}$/, 'Authenticator code must be 6 digits'),
});

const resetPasswordWithOtpSchema = z.object({
  email: z.string().email('Enter a valid email address'),
  otp: z.string().trim().regex(/^\d{6}$/, 'OTP must be a 6-digit code'),
  newPassword: z.string().min(8, 'New password must be at least 8 characters'),
});

const changePasswordSchema = z.object({
  currentPassword: z.string().min(1, 'Current password is required'),
  newPassword: z.string().min(8, 'New password must be at least 8 characters'),
  otp: z.string().trim().regex(/^\d{6}$/, '6-digit email OTP verification code is required'),
});

const updateRoleSchema = z.object({
  role: z.enum(['ADMIN', 'MANAGER', 'VIEWER']),
});

const verifyTotpSetupSchema = z.object({
  code: z.string().trim().regex(/^\d{6}$/, 'Authenticator code must be 6 digits'),
});

const updateSettingsSchema = z.object({
  aiEnabled: z.boolean().optional(),
  maintenanceAll: z.boolean().optional(),
  disableSend: z.boolean().optional(),
  disableReceive: z.boolean().optional(),
  disableBulk: z.boolean().optional(),
  maintenanceMessage: z.string().max(300).nullable().optional(),
});

const inviteAdminSchema = z.object({
  email: z.string().email('Enter a valid email address'),
  role: z.enum(['ADMIN', 'MANAGER', 'VIEWER']),
});

const acceptInviteSchema = z.object({
  password: z.string().min(8, 'Password must be at least 8 characters'),
});

export class AdminController {
  // --- Auth Endpoints ---
  public loginPassword = async (req: Request, res: Response): Promise<Response> => {
    const parsed = emailPassSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: parsed.error.issues[0]?.message || 'Invalid credentials payload',
      });
    }
    try {
      const data = await adminService.loginWithPassword(
        parsed.data.email,
        parsed.data.password,
        extractMeta(req)
      );
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public requestLoginOtp = async (req: Request, res: Response): Promise<Response> => {
    const parsed = requestOtpSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: parsed.error.issues[0]?.message || 'Valid email required',
      });
    }
    try {
      const data = await adminService.requestOtp(parsed.data.email, 'LOGIN', extractMeta(req));
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public loginOtp = async (req: Request, res: Response): Promise<Response> => {
    const parsed = verifyOtpSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: parsed.error.issues[0]?.message || 'Invalid OTP payload',
      });
    }
    try {
      const data = await adminService.loginWithOtp(
        parsed.data.email,
        parsed.data.otp,
        extractMeta(req)
      );
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public loginTotp = async (req: Request, res: Response): Promise<Response> => {
    const parsed = verifyTotpSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: parsed.error.issues[0]?.message || 'Invalid TOTP payload',
      });
    }
    try {
      const data = await adminService.loginWithTotp(
        parsed.data.email,
        parsed.data.code,
        extractMeta(req)
      );
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public forgotPassword = async (req: Request, res: Response): Promise<Response> => {
    const parsed = requestOtpSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: parsed.error.issues[0]?.message || 'Valid email required',
      });
    }
    try {
      const data = await adminService.requestOtp(
        parsed.data.email,
        'RESET_PASSWORD',
        extractMeta(req)
      );
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public resetPassword = async (req: Request, res: Response): Promise<Response> => {
    const parsed = resetPasswordWithOtpSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: parsed.error.issues[0]?.message || 'Invalid password reset request',
      });
    }
    try {
      const data = await adminService.resetPasswordWithOtp(
        parsed.data.email,
        parsed.data.otp,
        parsed.data.newPassword,
        extractMeta(req)
      );
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  // --- Invite Acceptance (Public token endpoints) ---
  public getInvite = async (req: Request, res: Response): Promise<Response> => {
    const token = String(req.params.token || '').trim();
    try {
      const data = await adminService.getInviteDetails(token);
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public acceptInvite = async (req: Request, res: Response): Promise<Response> => {
    const token = String(req.params.token || '').trim();
    const parsed = acceptInviteSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: parsed.error.issues[0]?.message || 'Password of at least 8 characters required',
      });
    }
    try {
      const data = await adminService.acceptInvite(token, parsed.data.password, extractMeta(req));
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  // --- Dashboard & System Controls ---
  public getDashboard = async (req: AuthenticatedAdminRequest, res: Response): Promise<Response> => {
    const system = await systemService.getAdminSnapshot(true);
    const logs = await adminRepository.listAuditLogs(25);
    return res.status(HttpStatusCodes.OK).json({
      success: true,
      data: {
        admin: adminService.sanitizeUser(req.adminUser!),
        system,
        aiModel: aiService.getPrimaryModel(),
        aiKeyConfigured: aiService.isConfigured(),
        smtpConfigured: smtpEmailService.isConfigured(),
        recentAuditLogs: logs,
      },
    });
  };

  public updateSettings = async (
    req: AuthenticatedAdminRequest,
    res: Response
  ): Promise<Response> => {
    const parsed = updateSettingsSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: parsed.error.issues[0]?.message || 'Invalid settings payload',
      });
    }

    const updated = await systemService.updateSettings(parsed.data, req.adminUser!.email);
    await adminRepository.createAuditLog({
      adminEmail: req.adminUser!.email,
      action: 'SYSTEM_SETTINGS_UPDATED',
      status: 'SUCCESS',
      ipAddress: extractMeta(req).ipAddress,
      userAgent: extractMeta(req).userAgent,
      details: parsed.data,
    });

    return res.status(HttpStatusCodes.OK).json({
      success: true,
      data: updated,
    });
  };

  public getAuditLogs = async (req: AuthenticatedAdminRequest, res: Response): Promise<Response> => {
    const limit = Math.min(Number(req.query.limit) || 50, 100);
    const logs = await adminRepository.listAuditLogs(limit);
    return res.status(HttpStatusCodes.OK).json({
      success: true,
      data: logs,
    });
  };

  // --- Profile & Self-Management ---
  public getProfile = async (req: AuthenticatedAdminRequest, res: Response): Promise<Response> => {
    const logs = await adminRepository.listAuditLogs(40);
    const users = req.adminUser!.isMainAdmin ? await adminRepository.listUsers() : [];
    const invites = req.adminUser!.isMainAdmin ? await adminRepository.listPendingInvites() : [];

    return res.status(HttpStatusCodes.OK).json({
      success: true,
      data: {
        profile: adminService.sanitizeUser(req.adminUser!),
        auditLogs: logs,
        teamUsers: users.map((u) => adminService.sanitizeUser(u)),
        pendingInvites: invites,
        smtpConfigured: smtpEmailService.isConfigured(),
      },
    });
  };

  public requestPasswordChangeOtp = async (
    req: AuthenticatedAdminRequest,
    res: Response
  ): Promise<Response> => {
    try {
      const data = await adminService.requestOtp(
        req.adminUser!.email,
        'RESET_PASSWORD',
        extractMeta(req)
      );
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public changePassword = async (
    req: AuthenticatedAdminRequest,
    res: Response
  ): Promise<Response> => {
    const parsed = changePasswordSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: parsed.error.issues[0]?.message || 'Invalid password payload',
      });
    }
    try {
      const data = await adminService.changePasswordInProfile(
        req.adminUser!.email,
        parsed.data.currentPassword,
        parsed.data.newPassword,
        parsed.data.otp,
        extractMeta(req)
      );
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public setupTotp = async (req: AuthenticatedAdminRequest, res: Response): Promise<Response> => {
    try {
      const data = await adminService.setupTotp(req.adminUser!.email, extractMeta(req));
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public verifyTotpSetup = async (
    req: AuthenticatedAdminRequest,
    res: Response
  ): Promise<Response> => {
    const parsed = verifyTotpSetupSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: parsed.error.issues[0]?.message || 'Valid 6-digit code required',
      });
    }
    try {
      const data = await adminService.verifyTotpSetup(
        req.adminUser!.email,
        parsed.data.code,
        extractMeta(req)
      );
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public disableTotp = async (req: AuthenticatedAdminRequest, res: Response): Promise<Response> => {
    try {
      const data = await adminService.disableTotp(req.adminUser!.email, extractMeta(req));
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public leavePosition = async (
    req: AuthenticatedAdminRequest,
    res: Response
  ): Promise<Response> => {
    try {
      const data = await adminService.leavePosition(req.adminUser!.email, extractMeta(req));
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  // --- Secondary Admin Team Management (MAIN_ADMIN only) ---
  public listUsers = async (_req: AuthenticatedAdminRequest, res: Response): Promise<Response> => {
    const users = await adminRepository.listUsers();
    const pendingInvites = await adminRepository.listPendingInvites();
    return res.status(HttpStatusCodes.OK).json({
      success: true,
      data: {
        users: users.map((u) => adminService.sanitizeUser(u)),
        pendingInvites,
      },
    });
  };

  public inviteUser = async (
    req: AuthenticatedAdminRequest,
    res: Response
  ): Promise<Response> => {
    const parsed = inviteAdminSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: parsed.error.issues[0]?.message || 'Valid email and role required',
      });
    }
    try {
      const origin = (req.get('origin') || '').trim() || undefined;
      const data = await adminService.inviteSecondaryAdmin({
        mainAdminEmail: req.adminUser!.email,
        targetEmail: parsed.data.email,
        role: parsed.data.role,
        originUrl: origin,
        meta: extractMeta(req),
      });
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public updateUserRole = async (
    req: AuthenticatedAdminRequest,
    res: Response
  ): Promise<Response> => {
    const targetId = String(req.params.id || '').trim();
    const parsed = updateRoleSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: parsed.error.issues[0]?.message || 'Valid role (ADMIN, MANAGER, VIEWER) required',
      });
    }
    try {
      const data = await adminService.updateSecondaryAdminRole({
        mainAdminEmail: req.adminUser!.email,
        targetIdOrEmail: targetId,
        role: parsed.data.role,
        meta: extractMeta(req),
      });
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public banUser = async (req: AuthenticatedAdminRequest, res: Response): Promise<Response> => {
    const targetId = String(req.params.id || '').trim();
    try {
      const data = await adminService.banOrUnbanAdmin({
        mainAdminEmail: req.adminUser!.email,
        targetIdOrEmail: targetId,
        ban: true,
        meta: extractMeta(req),
      });
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public unbanUser = async (req: AuthenticatedAdminRequest, res: Response): Promise<Response> => {
    const targetId = String(req.params.id || '').trim();
    try {
      const data = await adminService.banOrUnbanAdmin({
        mainAdminEmail: req.adminUser!.email,
        targetIdOrEmail: targetId,
        ban: false,
        meta: extractMeta(req),
      });
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };

  public kickUser = async (req: AuthenticatedAdminRequest, res: Response): Promise<Response> => {
    const targetId = String(req.params.id || '').trim();
    try {
      const data = await adminService.kickAdmin({
        mainAdminEmail: req.adminUser!.email,
        targetIdOrEmail: targetId,
        meta: extractMeta(req),
      });
      return res.status(HttpStatusCodes.OK).json({ success: true, data });
    } catch (err) {
      return handleAdminError(res, err);
    }
  };
}

export const adminController = new AdminController();
