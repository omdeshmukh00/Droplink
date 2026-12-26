import nodemailer, { Transporter } from 'nodemailer';
import { env } from '../../../config/env';
import { logger } from '../../../utils/logger';

export interface SendMailResult {
  sent: boolean;
  errorMessage?: string;
}

export class SmtpEmailService {
  private stripWrappingQuotes(value: string | undefined): string {
    let cleaned = (value || '').trim();
    cleaned = cleaned.replace(/^\\"+|\\"+$/g, '');
    while (
      (cleaned.startsWith('"') && cleaned.endsWith('"')) ||
      (cleaned.startsWith("'") && cleaned.endsWith("'"))
    ) {
      cleaned = cleaned.slice(1, -1).trim();
    }
    return cleaned;
  }

  public resolveFromAddress(
    smtpUser: string,
    rawFromOverride?: string
  ): { name: string; address: string } {
    const cleanUser = this.stripWrappingQuotes(smtpUser);
    const rawFrom = this.stripWrappingQuotes(rawFromOverride ?? env.SMTP_FROM);
    if (!rawFrom) {
      return { name: 'DropLink Admin', address: cleanUser || 'noreply@droplink.app' };
    }

    const angleMatch = rawFrom.match(/^([^<>]*?)\s*<([^<>@\s]+@[^<>@\s]+\.[^<>@\s]+)>$/);
    if (angleMatch) {
      const displayName = this.stripWrappingQuotes(angleMatch[1]).trim() || 'DropLink Admin';
      const emailAddr = this.stripWrappingQuotes(angleMatch[2]).trim();
      return { name: displayName, address: emailAddr };
    }

    if (/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(rawFrom)) {
      return { name: 'DropLink Admin', address: rawFrom };
    }

    return { name: 'DropLink Admin', address: cleanUser || 'noreply@droplink.app' };
  }

  private createTransporter(): { transporter: Transporter; user: string } | null {
    const user = this.stripWrappingQuotes(env.SMTP_USER);
    const pass = this.stripWrappingQuotes(env.SMTP_PASS);
    if (!user || !pass) {
      return null;
    }

    const transporter = nodemailer.createTransport({
      host: this.stripWrappingQuotes(env.SMTP_HOST) || 'smtp.gmail.com',
      port: env.SMTP_PORT || 465,
      secure: env.SMTP_SECURE !== false,
      auth: {
        user,
        pass,
      },
      connectionTimeout: 10000,
      greetingTimeout: 10000,
      socketTimeout: 15000,
    });
    return { transporter, user };
  }

  public isConfigured(): boolean {
    const hasHttpsRelay = Boolean(
      this.stripWrappingQuotes(env.EMAIL_WEBHOOK_URL) ||
        this.stripWrappingQuotes(env.BREVO_API_KEY) ||
        this.stripWrappingQuotes(env.RESEND_API_KEY)
    );
    const hasSmtp = Boolean(
      this.stripWrappingQuotes(env.SMTP_USER) && this.stripWrappingQuotes(env.SMTP_PASS)
    );
    return hasHttpsRelay || hasSmtp;
  }

  public async dispatchEmail(params: {
    toEmail: string;
    subject: string;
    html: string;
    logTag: string;
  }): Promise<SendMailResult> {
    const fromObj = this.resolveFromAddress(this.stripWrappingQuotes(env.SMTP_USER));

    // 1. Optional Google Apps Script / Custom HTTPS Webhook (Port 443 - Render Free compatible)
    const webhookUrl = this.stripWrappingQuotes(env.EMAIL_WEBHOOK_URL);
    if (webhookUrl) {
      try {
        const res = await fetch(webhookUrl, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            secret: this.stripWrappingQuotes(env.EMAIL_WEBHOOK_SECRET) || undefined,
            to: params.toEmail,
            subject: params.subject,
            html: params.html,
            fromName: fromObj.name,
            fromEmail: fromObj.address,
          }),
          redirect: 'follow',
          signal: AbortSignal.timeout(15000),
        });
        const bodyText = (await res.text()).trim();
        if (!res.ok) {
          throw new Error(`HTTP ${res.status}: ${bodyText.slice(0, 180)}`);
        }
        if (/^\s*<!doctype\s+html|<html/i.test(bodyText)) {
          throw new Error(
            'Apps Script redirected to Google Login. Redeploy the Web App with "Execute as: Me" and "Who has access: Anyone".'
          );
        }
        if (/^unauthorized$/i.test(bodyText)) {
          throw new Error('Webhook secret mismatch (Unauthorized).');
        }
        if (bodyText.startsWith('{')) {
          const parsed = JSON.parse(bodyText) as { ok?: boolean; sent?: boolean; error?: string };
          if (parsed.ok === false || parsed.sent === false || parsed.error) {
            throw new Error(parsed.error || 'Email webhook rejected request.');
          }
        }
        logger.info(`📧 [Webhook] ${params.logTag} -> ${params.toEmail}`);
        return { sent: true };
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Webhook failed';
        logger.error(`❌ [Webhook] ${params.logTag} failed:`, msg);
        return { sent: false, errorMessage: `Email webhook failed: ${msg}` };
      }
    }

    // 2. Brevo HTTPS API (Port 443 - allows verified Gmail sender without custom domain)
    const brevoKey = this.stripWrappingQuotes(env.BREVO_API_KEY);
    if (brevoKey) {
      try {
        const res = await fetch('https://api.brevo.com/v3/smtp/email', {
          method: 'POST',
          headers: {
            'api-key': brevoKey,
            'Content-Type': 'application/json',
            Accept: 'application/json',
          },
          body: JSON.stringify({
            sender: { name: fromObj.name, email: fromObj.address },
            to: [{ email: params.toEmail }],
            subject: params.subject,
            htmlContent: params.html,
          }),
          signal: AbortSignal.timeout(12000),
        });
        if (!res.ok) {
          const text = await res.text();
          throw new Error(`Brevo HTTP ${res.status}: ${text.slice(0, 180)}`);
        }
        logger.info(`📧 [Brevo] ${params.logTag} -> ${params.toEmail}`);
        return { sent: true };
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Brevo delivery failed';
        logger.error(`❌ [Brevo] ${params.logTag} failed:`, msg);
        return { sent: false, errorMessage: `Failed via Brevo HTTPS API: ${msg}` };
      }
    }

    // 3. Resend HTTPS API (Port 443)
    const resendKey = this.stripWrappingQuotes(env.RESEND_API_KEY);
    if (resendKey) {
      try {
        const res = await fetch('https://api.resend.com/emails', {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${resendKey}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            from: `${fromObj.name} <${fromObj.address}>`,
            to: [params.toEmail],
            subject: params.subject,
            html: params.html,
          }),
          signal: AbortSignal.timeout(12000),
        });
        if (!res.ok) {
          const text = await res.text();
          throw new Error(`Resend HTTP ${res.status}: ${text.slice(0, 180)}`);
        }
        logger.info(`📧 [Resend] ${params.logTag} -> ${params.toEmail}`);
        return { sent: true };
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Resend delivery failed';
        logger.error(`❌ [Resend] ${params.logTag} failed:`, msg);
        return { sent: false, errorMessage: `Failed via Resend HTTPS API: ${msg}` };
      }
    }

    // 4. Gmail SMTP fallback (Works locally or on Render Paid tiers; blocked on Render Free Tier)
    const created = this.createTransporter();
    if (!created) {
      return {
        sent: false,
        errorMessage:
          'Email transport is not configured (set EMAIL_WEBHOOK_URL, BREVO_API_KEY, RESEND_API_KEY, or SMTP credentials).',
      };
    }

    try {
      await created.transporter.sendMail({
        from: fromObj,
        to: params.toEmail,
        subject: params.subject,
        html: params.html,
      });
      logger.info(`📧 [SMTP] ${params.logTag} -> ${params.toEmail}`);
      return { sent: true };
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'SMTP delivery failed';
      logger.error(`❌ [SMTP] ${params.logTag} failed for ${params.toEmail}:`, msg);
      const isTimeout = /timeout|ETIMEDOUT|ECONNREFUSED/i.test(msg);
      return {
        sent: false,
        errorMessage: isTimeout
          ? `Gmail SMTP ${msg}. Note: Render Free Tier blocks outbound SMTP ports 465/587 — set BREVO_API_KEY, RESEND_API_KEY, or EMAIL_WEBHOOK_URL (HTTPS port 443) in Render Env.`
          : `Failed to send email via Gmail SMTP: ${msg}`,
      };
    }
  }

  public async sendOtpEmail(
    toEmail: string,
    otp: string,
    purpose: 'LOGIN' | 'RESET_PASSWORD'
  ): Promise<SendMailResult> {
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

    return this.dispatchEmail({
      toEmail,
      subject,
      html,
      logTag: `${purpose} OTP`,
    });
  }

  public async sendAdminInviteEmail(params: {
    toEmail: string;
    role: string;
    invitedBy: string;
    acceptUrl: string;
  }): Promise<SendMailResult> {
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

    return this.dispatchEmail({
      toEmail: params.toEmail,
      subject,
      html,
      logTag: `Admin Invite (${params.role})`,
    });
  }
}

export const smtpEmailService = new SmtpEmailService();
