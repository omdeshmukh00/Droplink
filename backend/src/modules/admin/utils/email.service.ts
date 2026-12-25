import nodemailer, { Transporter } from 'nodemailer';
import { env } from '../../../config/env';
import { logger } from '../../../utils/logger';

export interface SendMailResult {
  sent: boolean;
  errorMessage?: string;
}

export class SmtpEmailService {
  private createTransporter(): Transporter | null {
    const user = (env.SMTP_USER || '').trim();
    const pass = (env.SMTP_PASS || '').trim();
    if (!user || !pass) {
      return null;
    }

    return nodemailer.createTransport({
      host: env.SMTP_HOST || 'smtp.gmail.com',
      port: env.SMTP_PORT || 465,
      secure: env.SMTP_SECURE !== false,
      auth: {
        user,
        pass,
      },
    });
  }

  public isConfigured(): boolean {
    return Boolean((env.SMTP_USER || '').trim() && (env.SMTP_PASS || '').trim());
  }

  public async sendOtpEmail(
    toEmail: string,
    otp: string,
    purpose: 'LOGIN' | 'RESET_PASSWORD'
  ): Promise<SendMailResult> {
    const transporter = this.createTransporter();
    if (!transporter) {
      return {
        sent: false,
        errorMessage: 'Gmail SMTP credentials (SMTP_USER / SMTP_PASS) are not configured on the server.',
      };
    }

    const fromAddress = (env.SMTP_FROM || '').trim() || `DropLink Admin <${env.SMTP_USER}>`;
    const subject =
      purpose === 'RESET_PASSWORD'
        ? 'DropLink Admin - Password Reset OTP'
        : 'DropLink Admin - Your Login Verification OTP';
    const headline =
      purpose === 'RESET_PASSWORD' ? 'Reset Your Admin Password' : 'Your Admin Login OTP';

    const html = `
      <div style="font-family:Inter,Segoe UI,Arial,sans-serif;max-width:520px;margin:0 auto;padding:24px;border:1px solid #e2e8f0;border-radius:16px;background:#ffffff;">
        <h2 style="margin:0 0 8px;color:#0f172a;font-size:20px;">${headline}</h2>
        <p style="margin:0 0 18px;color:#475569;font-size:14px;line-height:1.5;">
          Use the one-time verification code below to ${
            purpose === 'RESET_PASSWORD' ? 'reset your password' : 'sign in to DropLink Admin'
          }. This code expires in <strong>10 minutes</strong>.
        </p>
        <div style="text-align:center;margin:20px 0;padding:16px;border-radius:12px;background:#eff6ff;border:1px solid #bfdbfe;">
          <span style="font-size:32px;font-weight:800;letter-spacing:8px;color:#1d4ed8;font-family:monospace;">${otp}</span>
        </div>
        <p style="margin:16px 0 0;color:#64748b;font-size:12px;">
          If you did not request this email, you can safely ignore it.
        </p>
      </div>
    `;

    try {
      await transporter.sendMail({
        from: fromAddress,
        to: toEmail,
        subject,
        html,
      });
      logger.info(`📧 [SMTP] Sent ${purpose} OTP email to ${toEmail}`);
      return { sent: true };
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'SMTP delivery failed';
      logger.error(`❌ [SMTP] Failed sending ${purpose} email to ${toEmail}:`, msg);
      return {
        sent: false,
        errorMessage: `Failed to send email via Gmail SMTP: ${msg}`,
      };
    }
  }

  public async sendAdminInviteEmail(params: {
    toEmail: string;
    role: string;
    invitedBy: string;
    acceptUrl: string;
  }): Promise<SendMailResult> {
    const transporter = this.createTransporter();
    if (!transporter) {
      return {
        sent: false,
        errorMessage: 'Gmail SMTP credentials (SMTP_USER / SMTP_PASS) are not configured on the server.',
      };
    }

    const fromAddress = (env.SMTP_FROM || '').trim() || `DropLink Admin <${env.SMTP_USER}>`;
    const subject = `You're invited as ${params.role} on DropLink Admin`;

    const html = `
      <div style="font-family:Inter,Segoe UI,Arial,sans-serif;max-width:560px;margin:0 auto;padding:24px;border:1px solid #e2e8f0;border-radius:16px;background:#ffffff;">
        <h2 style="margin:0 0 8px;color:#0f172a;font-size:20px;">DropLink Admin Team Invitation</h2>
        <p style="margin:0 0 14px;color:#475569;font-size:14px;line-height:1.5;">
          <strong>${params.invitedBy}</strong> has invited you (<strong>${params.toEmail}</strong>) to join the DropLink Admin Portal with the role:
        </p>
        <div style="display:inline-block;padding:6px 12px;border-radius:8px;background:#eff6ff;color:#1d4ed8;font-weight:700;font-size:13px;margin-bottom:18px;">
          ${params.role}
        </div>
        <div style="margin:20px 0;">
          <a href="${params.acceptUrl}" style="display:inline-block;padding:12px 22px;background:#2563eb;color:#ffffff;text-decoration:none;font-weight:700;border-radius:10px;font-size:14px;">
            Accept Role &amp; Set Password
          </a>
        </div>
        <p style="margin:12px 0 0;color:#64748b;font-size:12px;word-break:break-all;">
          Direct link: ${params.acceptUrl}
        </p>
        <p style="margin:12px 0 0;color:#94a3b8;font-size:11px;">
          This invitation expires in 48 hours. You can leave your admin role anytime from your Profile page.
        </p>
      </div>
    `;

    try {
      await transporter.sendMail({
        from: fromAddress,
        to: params.toEmail,
        subject,
        html,
      });
      logger.info(`📧 [SMTP] Sent Admin Invite (${params.role}) to ${params.toEmail}`);
      return { sent: true };
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'SMTP delivery failed';
      logger.error(`❌ [SMTP] Failed sending invite email to ${params.toEmail}:`, msg);
      return {
        sent: false,
        errorMessage: `Failed to send invite email via Gmail SMTP: ${msg}`,
      };
    }
  }
}

export const smtpEmailService = new SmtpEmailService();
