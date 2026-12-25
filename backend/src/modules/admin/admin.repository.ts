import crypto from 'crypto';
import { prisma } from '../../config/prisma';
import { isMongoReady, tryPrisma } from '../../config/dualDb';
import {
  AdminUserMongoModel,
  AdminRoleType,
  AdminStatusType,
} from '../../models/adminUser.model';
import {
  AdminInviteMongoModel,
  AdminInviteStatusType,
} from '../../models/adminInvite.model';
import {
  AdminOtpMongoModel,
  AdminOtpPurposeType,
} from '../../models/adminOtp.model';
import { AdminAuditLogMongoModel } from '../../models/adminAuditLog.model';
import { Prisma } from '@prisma/client';

export interface AdminUserRecord {
  id: string;
  email: string;
  passwordHash: string;
  role: AdminRoleType;
  isMainAdmin: boolean;
  status: AdminStatusType;
  totpSecret: string | null;
  totpVerified: boolean;
  invitedBy: string | null;
  lastLoginAt: Date | null;
  createdAt: Date;
  updatedAt: Date;
}

export interface AdminInviteRecord {
  id: string;
  token: string;
  email: string;
  role: AdminRoleType;
  invitedBy: string;
  status: AdminInviteStatusType;
  expiresAt: Date;
  acceptedAt: Date | null;
  createdAt: Date;
}

export interface AdminOtpRecord {
  id: string;
  email: string;
  purpose: AdminOtpPurposeType;
  codeHash: string;
  expiresAt: Date;
  consumedAt: Date | null;
  createdAt: Date;
}

export interface AdminAuditRecord {
  id: string;
  adminEmail: string;
  action: string;
  method: string | null;
  status: string;
  ipAddress: string | null;
  userAgent: string | null;
  details: Record<string, unknown> | null;
  createdAt: Date;
}

export class AdminRepository {
  private mapUser(raw: {
    id?: string;
    _id?: unknown;
    email: string;
    passwordHash: string;
    role: string;
    isMainAdmin: boolean;
    status: string;
    totpSecret?: string | null;
    totpVerified: boolean;
    invitedBy?: string | null;
    lastLoginAt?: Date | null;
    createdAt: Date;
    updatedAt: Date;
  }): AdminUserRecord {
    return {
      id: raw.id || String(raw._id),
      email: raw.email.toLowerCase().trim(),
      passwordHash: raw.passwordHash,
      role: raw.role as AdminRoleType,
      isMainAdmin: Boolean(raw.isMainAdmin),
      status: raw.status as AdminStatusType,
      totpSecret: raw.totpSecret ?? null,
      totpVerified: Boolean(raw.totpVerified),
      invitedBy: raw.invitedBy ?? null,
      lastLoginAt: raw.lastLoginAt ?? null,
      createdAt: raw.createdAt,
      updatedAt: raw.updatedAt,
    };
  }

  public async findUserByEmail(email: string): Promise<AdminUserRecord | null> {
    const cleanEmail = email.toLowerCase().trim();
    if (isMongoReady()) {
      const mongoDoc = await AdminUserMongoModel.findOne({ email: cleanEmail }).exec();
      if (mongoDoc) return this.mapUser(mongoDoc);
    }

    const prismaDoc = await tryPrisma('admin.findUserByEmail', () =>
      prisma.adminUser.findUnique({ where: { email: cleanEmail } })
    );
    return prismaDoc ? this.mapUser(prismaDoc) : null;
  }

  public async findUserByIdOrEmail(idOrEmail: string): Promise<AdminUserRecord | null> {
    const clean = idOrEmail.trim();
    if (clean.includes('@')) {
      return this.findUserByEmail(clean);
    }

    if (isMongoReady() && /^[0-9a-fA-F]{24}$/.test(clean)) {
      const mongoDoc = await AdminUserMongoModel.findById(clean).exec();
      if (mongoDoc) return this.mapUser(mongoDoc);
    }

    const prismaDoc = await tryPrisma('admin.findUserById', () =>
      prisma.adminUser.findUnique({ where: { id: clean } })
    );
    return prismaDoc ? this.mapUser(prismaDoc) : null;
  }

  public async upsertUser(params: {
    email: string;
    passwordHash: string;
    role: AdminRoleType;
    isMainAdmin: boolean;
    status: AdminStatusType;
    invitedBy?: string | null;
  }): Promise<AdminUserRecord> {
    const cleanEmail = params.email.toLowerCase().trim();
    let mongoMapped: AdminUserRecord | null = null;

    if (isMongoReady()) {
      const doc = await AdminUserMongoModel.findOneAndUpdate(
        { email: cleanEmail },
        {
          $set: {
            email: cleanEmail,
            passwordHash: params.passwordHash,
            role: params.role,
            isMainAdmin: params.isMainAdmin,
            status: params.status,
            invitedBy: params.invitedBy ?? null,
          },
        },
        { upsert: true, new: true }
      ).exec();
      if (doc) mongoMapped = this.mapUser(doc);
    }

    const prismaDoc = await tryPrisma(
      'admin.upsertUser',
      () =>
        prisma.adminUser.upsert({
          where: { email: cleanEmail },
          update: {
            passwordHash: params.passwordHash,
            role: params.role,
            isMainAdmin: params.isMainAdmin,
            status: params.status,
            invitedBy: params.invitedBy ?? null,
          },
          create: {
            email: cleanEmail,
            passwordHash: params.passwordHash,
            role: params.role,
            isMainAdmin: params.isMainAdmin,
            status: params.status,
            invitedBy: params.invitedBy ?? null,
          },
        }),
      !mongoMapped
    );

    if (mongoMapped) return mongoMapped;
    if (prismaDoc) return this.mapUser(prismaDoc);
    throw new Error('Failed to save admin user across databases');
  }

  public async updateUserByEmail(
    email: string,
    updates: Partial<{
      passwordHash: string;
      role: AdminRoleType;
      status: AdminStatusType;
      totpSecret: string | null;
      totpVerified: boolean;
      lastLoginAt: Date | null;
    }>
  ): Promise<AdminUserRecord | null> {
    const cleanEmail = email.toLowerCase().trim();
    let mongoMapped: AdminUserRecord | null = null;

    if (isMongoReady()) {
      const doc = await AdminUserMongoModel.findOneAndUpdate(
        { email: cleanEmail },
        { $set: updates },
        { new: true }
      ).exec();
      if (doc) mongoMapped = this.mapUser(doc);
    }

    const prismaDoc = await tryPrisma('admin.updateUserByEmail', () =>
      prisma.adminUser.update({
        where: { email: cleanEmail },
        data: updates,
      })
    );

    if (mongoMapped) return mongoMapped;
    return prismaDoc ? this.mapUser(prismaDoc) : null;
  }

  public async deleteUserByEmail(email: string): Promise<boolean> {
    const cleanEmail = email.toLowerCase().trim();
    let mongoDeleted = false;

    if (isMongoReady()) {
      const res = await AdminUserMongoModel.deleteOne({ email: cleanEmail }).exec();
      mongoDeleted = (res.deletedCount || 0) > 0;
    }

    const prismaDeleted = await tryPrisma('admin.deleteUserByEmail', async () => {
      const res = await prisma.adminUser.deleteMany({ where: { email: cleanEmail } });
      return res.count > 0;
    });

    return Boolean(mongoDeleted || prismaDeleted);
  }

  public async listUsers(): Promise<AdminUserRecord[]> {
    if (isMongoReady()) {
      const docs = await AdminUserMongoModel.find({}).sort({ isMainAdmin: -1, createdAt: 1 }).exec();
      if (docs.length > 0) return docs.map((d) => this.mapUser(d));
    }

    const prismaDocs = await tryPrisma('admin.listUsers', () =>
      prisma.adminUser.findMany({ orderBy: [{ isMainAdmin: 'desc' }, { createdAt: 'asc' }] })
    );
    return (prismaDocs || []).map((d) => this.mapUser(d));
  }

  public async createInvite(params: {
    email: string;
    role: AdminRoleType;
    invitedBy: string;
    expiresAt: Date;
  }): Promise<AdminInviteRecord> {
    const cleanEmail = params.email.toLowerCase().trim();
    const token = crypto.randomBytes(24).toString('hex');

    if (isMongoReady()) {
      await AdminInviteMongoModel.updateMany(
        { email: cleanEmail, status: 'PENDING' },
        { $set: { status: 'REVOKED' } }
      ).catch(() => null);
    }
    await tryPrisma('admin.revokeOldInvites', () =>
      prisma.adminInvite.updateMany({
        where: { email: cleanEmail, status: 'PENDING' },
        data: { status: 'REVOKED' },
      })
    );

    let mongoMapped: AdminInviteRecord | null = null;
    if (isMongoReady()) {
      const doc = await AdminInviteMongoModel.create({
        token,
        email: cleanEmail,
        role: params.role,
        invitedBy: params.invitedBy,
        status: 'PENDING',
        expiresAt: params.expiresAt,
      });
      mongoMapped = {
        id: String(doc._id),
        token: doc.token,
        email: doc.email,
        role: doc.role,
        invitedBy: doc.invitedBy,
        status: doc.status,
        expiresAt: doc.expiresAt,
        acceptedAt: doc.acceptedAt ?? null,
        createdAt: doc.createdAt,
      };
    }

    const prismaDoc = await tryPrisma(
      'admin.createInvite',
      () =>
        prisma.adminInvite.create({
          data: {
            token,
            email: cleanEmail,
            role: params.role,
            invitedBy: params.invitedBy,
            status: 'PENDING',
            expiresAt: params.expiresAt,
          },
        }),
      !mongoMapped
    );

    if (mongoMapped) return mongoMapped;
    if (prismaDoc) {
      return {
        id: prismaDoc.id,
        token: prismaDoc.token,
        email: prismaDoc.email,
        role: prismaDoc.role as AdminRoleType,
        invitedBy: prismaDoc.invitedBy,
        status: prismaDoc.status as AdminInviteStatusType,
        expiresAt: prismaDoc.expiresAt,
        acceptedAt: prismaDoc.acceptedAt ?? null,
        createdAt: prismaDoc.createdAt,
      };
    }
    throw new Error('Failed to create admin invite');
  }

  public async findInviteByToken(token: string): Promise<AdminInviteRecord | null> {
    if (isMongoReady()) {
      const doc = await AdminInviteMongoModel.findOne({ token }).exec();
      if (doc) {
        return {
          id: String(doc._id),
          token: doc.token,
          email: doc.email,
          role: doc.role,
          invitedBy: doc.invitedBy,
          status: doc.status,
          expiresAt: doc.expiresAt,
          acceptedAt: doc.acceptedAt ?? null,
          createdAt: doc.createdAt,
        };
      }
    }

    const prismaDoc = await tryPrisma('admin.findInviteByToken', () =>
      prisma.adminInvite.findUnique({ where: { token } })
    );
    if (!prismaDoc) return null;
    return {
      id: prismaDoc.id,
      token: prismaDoc.token,
      email: prismaDoc.email,
      role: prismaDoc.role as AdminRoleType,
      invitedBy: prismaDoc.invitedBy,
      status: prismaDoc.status as AdminInviteStatusType,
      expiresAt: prismaDoc.expiresAt,
      acceptedAt: prismaDoc.acceptedAt ?? null,
      createdAt: prismaDoc.createdAt,
    };
  }

  public async markInviteAccepted(token: string): Promise<void> {
    const now = new Date();
    if (isMongoReady()) {
      await AdminInviteMongoModel.updateOne(
        { token },
        { $set: { status: 'ACCEPTED', acceptedAt: now } }
      ).catch(() => null);
    }
    await tryPrisma('admin.markInviteAccepted', () =>
      prisma.adminInvite.update({
        where: { token },
        data: { status: 'ACCEPTED', acceptedAt: now },
      })
    );
  }

  public async revokePendingInvitesForEmail(email: string): Promise<void> {
    const cleanEmail = email.toLowerCase().trim();
    if (isMongoReady()) {
      await AdminInviteMongoModel.updateMany(
        { email: cleanEmail, status: 'PENDING' },
        { $set: { status: 'REVOKED' } }
      ).catch(() => null);
    }
    await tryPrisma('admin.revokePendingInvites', () =>
      prisma.adminInvite.updateMany({
        where: { email: cleanEmail, status: 'PENDING' },
        data: { status: 'REVOKED' },
      })
    );
  }

  public async listPendingInvites(): Promise<AdminInviteRecord[]> {
    const now = new Date();
    if (isMongoReady()) {
      const docs = await AdminInviteMongoModel.find({
        status: 'PENDING',
        expiresAt: { $gt: now },
      })
        .sort({ createdAt: -1 })
        .exec();
      if (docs.length > 0) {
        return docs.map((doc) => ({
          id: String(doc._id),
          token: doc.token,
          email: doc.email,
          role: doc.role,
          invitedBy: doc.invitedBy,
          status: doc.status,
          expiresAt: doc.expiresAt,
          acceptedAt: doc.acceptedAt ?? null,
          createdAt: doc.createdAt,
        }));
      }
    }

    const prismaDocs = await tryPrisma('admin.listPendingInvites', () =>
      prisma.adminInvite.findMany({
        where: { status: 'PENDING', expiresAt: { gt: now } },
        orderBy: { createdAt: 'desc' },
      })
    );
    return (prismaDocs || []).map((doc) => ({
      id: doc.id,
      token: doc.token,
      email: doc.email,
      role: doc.role as AdminRoleType,
      invitedBy: doc.invitedBy,
      status: doc.status as AdminInviteStatusType,
      expiresAt: doc.expiresAt,
      acceptedAt: doc.acceptedAt ?? null,
      createdAt: doc.createdAt,
    }));
  }

  public async createOtp(params: {
    email: string;
    purpose: AdminOtpPurposeType;
    codeHash: string;
    expiresAt: Date;
  }): Promise<void> {
    const cleanEmail = params.email.toLowerCase().trim();
    const now = new Date();

    if (isMongoReady()) {
      await AdminOtpMongoModel.updateMany(
        { email: cleanEmail, purpose: params.purpose, consumedAt: null },
        { $set: { consumedAt: now } }
      ).catch(() => null);
      await AdminOtpMongoModel.create({
        email: cleanEmail,
        purpose: params.purpose,
        codeHash: params.codeHash,
        expiresAt: params.expiresAt,
      });
    }

    await tryPrisma('admin.createOtp', async () => {
      await prisma.adminOtp.updateMany({
        where: { email: cleanEmail, purpose: params.purpose, consumedAt: null },
        data: { consumedAt: now },
      });
      await prisma.adminOtp.create({
        data: {
          email: cleanEmail,
          purpose: params.purpose,
          codeHash: params.codeHash,
          expiresAt: params.expiresAt,
        },
      });
    });
  }

  public async findLatestValidOtp(
    email: string,
    purpose: AdminOtpPurposeType
  ): Promise<AdminOtpRecord | null> {
    const cleanEmail = email.toLowerCase().trim();
    const now = new Date();

    if (isMongoReady()) {
      const doc = await AdminOtpMongoModel.findOne({
        email: cleanEmail,
        purpose,
        consumedAt: null,
        expiresAt: { $gt: now },
      })
        .sort({ createdAt: -1 })
        .exec();
      if (doc) {
        return {
          id: String(doc._id),
          email: doc.email,
          purpose: doc.purpose,
          codeHash: doc.codeHash,
          expiresAt: doc.expiresAt,
          consumedAt: doc.consumedAt ?? null,
          createdAt: doc.createdAt,
        };
      }
    }

    const prismaDoc = await tryPrisma('admin.findLatestValidOtp', () =>
      prisma.adminOtp.findFirst({
        where: {
          email: cleanEmail,
          purpose,
          consumedAt: null,
          expiresAt: { gt: now },
        },
        orderBy: { createdAt: 'desc' },
      })
    );
    if (!prismaDoc) return null;
    return {
      id: prismaDoc.id,
      email: prismaDoc.email,
      purpose: prismaDoc.purpose as AdminOtpPurposeType,
      codeHash: prismaDoc.codeHash,
      expiresAt: prismaDoc.expiresAt,
      consumedAt: prismaDoc.consumedAt ?? null,
      createdAt: prismaDoc.createdAt,
    };
  }

  public async consumeOtp(email: string, purpose: AdminOtpPurposeType): Promise<void> {
    const cleanEmail = email.toLowerCase().trim();
    const now = new Date();
    if (isMongoReady()) {
      await AdminOtpMongoModel.updateMany(
        { email: cleanEmail, purpose, consumedAt: null },
        { $set: { consumedAt: now } }
      ).catch(() => null);
    }
    await tryPrisma('admin.consumeOtp', () =>
      prisma.adminOtp.updateMany({
        where: { email: cleanEmail, purpose, consumedAt: null },
        data: { consumedAt: now },
      })
    );
  }

  public async createAuditLog(entry: {
    adminEmail: string;
    action: string;
    method?: string | null;
    status: 'SUCCESS' | 'FAILED';
    ipAddress?: string | null;
    userAgent?: string | null;
    details?: Record<string, unknown> | null;
  }): Promise<void> {
    const cleanEmail = entry.adminEmail.toLowerCase().trim();
    if (isMongoReady()) {
      await AdminAuditLogMongoModel.create({
        adminEmail: cleanEmail,
        action: entry.action,
        method: entry.method ?? null,
        status: entry.status,
        ipAddress: entry.ipAddress ?? null,
        userAgent: entry.userAgent ?? null,
        details: entry.details ?? null,
      }).catch(() => null);
    }

    await tryPrisma('admin.createAuditLog', () =>
      prisma.adminAuditLog.create({
        data: {
          adminEmail: cleanEmail,
          action: entry.action,
          method: entry.method ?? null,
          status: entry.status,
          ipAddress: entry.ipAddress ?? null,
          userAgent: entry.userAgent ?? null,
          details: entry.details
            ? (entry.details as Prisma.InputJsonValue)
            : Prisma.JsonNull,
        },
      })
    );
  }

  public async listAuditLogs(limit = 50): Promise<AdminAuditRecord[]> {
    if (isMongoReady()) {
      const docs = await AdminAuditLogMongoModel.find({})
        .sort({ createdAt: -1 })
        .limit(limit)
        .exec();
      if (docs.length > 0) {
        return docs.map((d) => ({
          id: String(d._id),
          adminEmail: d.adminEmail,
          action: d.action,
          method: d.method ?? null,
          status: d.status,
          ipAddress: d.ipAddress ?? null,
          userAgent: d.userAgent ?? null,
          details: (d.details as Record<string, unknown> | null) ?? null,
          createdAt: d.createdAt,
        }));
      }
    }

    const prismaDocs = await tryPrisma('admin.listAuditLogs', () =>
      prisma.adminAuditLog.findMany({
        orderBy: { createdAt: 'desc' },
        take: limit,
      })
    );

    return (prismaDocs || []).map((d) => ({
      id: d.id,
      adminEmail: d.adminEmail,
      action: d.action,
      method: d.method ?? null,
      status: d.status,
      ipAddress: d.ipAddress ?? null,
      userAgent: d.userAgent ?? null,
      details: (d.details as Record<string, unknown> | null) ?? null,
      createdAt: d.createdAt,
    }));
  }
}

export const adminRepository = new AdminRepository();
