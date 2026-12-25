import { prisma } from '../../config/prisma';
import { getDatabaseStatus, isMongoReady, tryPrisma, DualDbStatus } from '../../config/dualDb';
import { SystemSettingMongoModel, ISystemSetting } from '../../models/systemSetting.model';
import { logger } from '../../utils/logger';

export type TransferMode = 'send' | 'receive' | 'bulk';

export interface PublicSystemStatus {
  aiEnabled: boolean;
  maintenance: {
    all: boolean;
    send: boolean;
    receive: boolean;
    bulk: boolean;
    message: string;
  };
}

export interface AdminSystemSnapshot extends PublicSystemStatus {
  usage: {
    aiTotalRequests: number;
    aiSuccessCount: number;
    aiErrorCount: number;
    aiWebRequests: number;
    aiAndroidRequests: number;
    lastAiUsedAt: string | null;
  };
  databases: DualDbStatus;
  updatedBy: string | null;
  updatedAt: string;
}

const DEFAULT_SETTING_KEY = 'global';
const DEFAULT_MAINTENANCE_MSG =
  'This DropLink module is temporarily under maintenance by the administrator. Please check back shortly.';

export class SystemService {
  private cachedSnapshot: AdminSystemSnapshot | null = null;
  private cacheFetchedAt = 0;
  private readonly cacheTtlMs = 5000;

  private buildDefaultSnapshot(): AdminSystemSnapshot {
    return {
      aiEnabled: true,
      maintenance: {
        all: false,
        send: false,
        receive: false,
        bulk: false,
        message: DEFAULT_MAINTENANCE_MSG,
      },
      usage: {
        aiTotalRequests: 0,
        aiSuccessCount: 0,
        aiErrorCount: 0,
        aiWebRequests: 0,
        aiAndroidRequests: 0,
        lastAiUsedAt: null,
      },
      databases: getDatabaseStatus(),
      updatedBy: null,
      updatedAt: new Date().toISOString(),
    };
  }

  private mapRecord(doc: Partial<ISystemSetting> & { updatedAt?: Date }): AdminSystemSnapshot {
    const all = Boolean(doc.maintenanceAll);
    return {
      aiEnabled: doc.aiEnabled !== false,
      maintenance: {
        all,
        send: all || Boolean(doc.disableSend),
        receive: all || Boolean(doc.disableReceive),
        bulk: all || Boolean(doc.disableBulk),
        message: (doc.maintenanceMessage || '').trim() || DEFAULT_MAINTENANCE_MSG,
      },
      usage: {
        aiTotalRequests: doc.aiTotalRequests ?? 0,
        aiSuccessCount: doc.aiSuccessCount ?? 0,
        aiErrorCount: doc.aiErrorCount ?? 0,
        aiWebRequests: doc.aiWebRequests ?? 0,
        aiAndroidRequests: doc.aiAndroidRequests ?? 0,
        lastAiUsedAt: doc.lastAiUsedAt ? new Date(doc.lastAiUsedAt).toISOString() : null,
      },
      databases: getDatabaseStatus(),
      updatedBy: doc.updatedBy ?? null,
      updatedAt: doc.updatedAt ? new Date(doc.updatedAt).toISOString() : new Date().toISOString(),
    };
  }

  private async ensureSettingsRecord(): Promise<AdminSystemSnapshot> {
    if (isMongoReady()) {
      const mongoDoc = await SystemSettingMongoModel.findOneAndUpdate(
        { key: DEFAULT_SETTING_KEY },
        { $setOnInsert: { key: DEFAULT_SETTING_KEY, aiEnabled: true } },
        { upsert: true, new: true }
      ).exec();
      if (mongoDoc) {
        return this.mapRecord(mongoDoc);
      }
    }

    const prismaRecord = await tryPrisma('system.ensureSettings', async () => {
      return prisma.systemSetting.upsert({
        where: { key: DEFAULT_SETTING_KEY },
        update: {},
        create: { key: DEFAULT_SETTING_KEY, aiEnabled: true },
      });
    });

    if (prismaRecord) {
      return this.mapRecord(prismaRecord);
    }

    return this.buildDefaultSnapshot();
  }

  public async getAdminSnapshot(forceRefresh = false): Promise<AdminSystemSnapshot> {
    const now = Date.now();
    if (!forceRefresh && this.cachedSnapshot && now - this.cacheFetchedAt < this.cacheTtlMs) {
      return {
        ...this.cachedSnapshot,
        databases: getDatabaseStatus(),
      };
    }

    let snapshot: AdminSystemSnapshot | null = null;

    if (isMongoReady()) {
      const mongoDoc = await SystemSettingMongoModel.findOne({ key: DEFAULT_SETTING_KEY }).exec();
      if (mongoDoc) {
        snapshot = this.mapRecord(mongoDoc);
      }
    }

    if (!snapshot) {
      const prismaDoc = await tryPrisma('system.getSettings', () =>
        prisma.systemSetting.findUnique({ where: { key: DEFAULT_SETTING_KEY } })
      );
      if (prismaDoc) {
        snapshot = this.mapRecord(prismaDoc);
      }
    }

    if (!snapshot) {
      snapshot = await this.ensureSettingsRecord();
    }

    this.cachedSnapshot = snapshot;
    this.cacheFetchedAt = now;
    return {
      ...snapshot,
      databases: getDatabaseStatus(),
    };
  }

  public async getPublicStatus(): Promise<PublicSystemStatus> {
    const snap = await this.getAdminSnapshot();
    return {
      aiEnabled: snap.aiEnabled,
      maintenance: snap.maintenance,
    };
  }

  public async isModeBlocked(mode: TransferMode): Promise<{ blocked: boolean; message: string }> {
    const snap = await this.getPublicStatus();
    const blocked =
      snap.maintenance.all ||
      (mode === 'send' && snap.maintenance.send) ||
      (mode === 'receive' && snap.maintenance.receive) ||
      (mode === 'bulk' && snap.maintenance.bulk);

    return {
      blocked,
      message: snap.maintenance.message,
    };
  }

  public async updateSettings(
    updates: {
      aiEnabled?: boolean;
      maintenanceAll?: boolean;
      disableSend?: boolean;
      disableReceive?: boolean;
      disableBulk?: boolean;
      maintenanceMessage?: string | null;
    },
    updatedBy: string
  ): Promise<AdminSystemSnapshot> {
    const patch: Record<string, unknown> = { updatedBy };
    if (typeof updates.aiEnabled === 'boolean') patch.aiEnabled = updates.aiEnabled;
    if (typeof updates.maintenanceAll === 'boolean') patch.maintenanceAll = updates.maintenanceAll;
    if (typeof updates.disableSend === 'boolean') patch.disableSend = updates.disableSend;
    if (typeof updates.disableReceive === 'boolean') patch.disableReceive = updates.disableReceive;
    if (typeof updates.disableBulk === 'boolean') patch.disableBulk = updates.disableBulk;
    if (updates.maintenanceMessage !== undefined) {
      patch.maintenanceMessage = updates.maintenanceMessage?.trim() || null;
    }

    let updatedSnap: AdminSystemSnapshot | null = null;

    if (isMongoReady()) {
      const mongoDoc = await SystemSettingMongoModel.findOneAndUpdate(
        { key: DEFAULT_SETTING_KEY },
        { $set: patch, $setOnInsert: { key: DEFAULT_SETTING_KEY } },
        { upsert: true, new: true }
      ).exec();
      if (mongoDoc) {
        updatedSnap = this.mapRecord(mongoDoc);
      }
    }

    const prismaDoc = await tryPrisma('system.updateSettings', () =>
      prisma.systemSetting.upsert({
        where: { key: DEFAULT_SETTING_KEY },
        update: patch,
        create: {
          key: DEFAULT_SETTING_KEY,
          aiEnabled: updates.aiEnabled ?? true,
          maintenanceAll: updates.maintenanceAll ?? false,
          disableSend: updates.disableSend ?? false,
          disableReceive: updates.disableReceive ?? false,
          disableBulk: updates.disableBulk ?? false,
          maintenanceMessage: updates.maintenanceMessage?.trim() || null,
          updatedBy,
        },
      })
    );

    if (prismaDoc && !updatedSnap) {
      updatedSnap = this.mapRecord(prismaDoc);
    }

    this.cachedSnapshot = updatedSnap ?? {
      ...(this.cachedSnapshot ?? this.buildDefaultSnapshot()),
      ...this.mapRecord(patch as Partial<ISystemSetting>),
    };
    this.cacheFetchedAt = Date.now();

    // Broadcast live config change to connected web/mobile clients via Socket.IO
    try {
      const { socketService } = await import('../../services/socket.service');
      socketService.getNamespace().emit('system-config-updated', {
        aiEnabled: this.cachedSnapshot.aiEnabled,
        maintenance: this.cachedSnapshot.maintenance,
      });
    } catch {
      // Ignore if Socket.IO isn't booted (e.g. unit tests)
    }

    logger.info(`⚙️ [SystemSettings] Updated by ${updatedBy}`);
    return this.cachedSnapshot;
  }

  public async recordAiUsage(params: { success: boolean; platform?: string }): Promise<void> {
    const isWeb = (params.platform || '').toLowerCase() === 'web';
    const isAndroid = (params.platform || '').toLowerCase() === 'android';
    const now = new Date();

    if (isMongoReady()) {
      await SystemSettingMongoModel.findOneAndUpdate(
        { key: DEFAULT_SETTING_KEY },
        {
          $setOnInsert: { key: DEFAULT_SETTING_KEY, aiEnabled: true },
          $set: { lastAiUsedAt: now },
          $inc: {
            aiTotalRequests: 1,
            aiSuccessCount: params.success ? 1 : 0,
            aiErrorCount: params.success ? 0 : 1,
            aiWebRequests: isWeb ? 1 : 0,
            aiAndroidRequests: isAndroid ? 1 : 0,
          },
        },
        { upsert: true }
      ).catch(() => null);
    }

    await tryPrisma('system.recordAiUsage', () =>
      prisma.systemSetting.upsert({
        where: { key: DEFAULT_SETTING_KEY },
        update: {
          lastAiUsedAt: now,
          aiTotalRequests: { increment: 1 },
          aiSuccessCount: { increment: params.success ? 1 : 0 },
          aiErrorCount: { increment: params.success ? 0 : 1 },
          aiWebRequests: { increment: isWeb ? 1 : 0 },
          aiAndroidRequests: { increment: isAndroid ? 1 : 0 },
        },
        create: {
          key: DEFAULT_SETTING_KEY,
          aiEnabled: true,
          lastAiUsedAt: now,
          aiTotalRequests: 1,
          aiSuccessCount: params.success ? 1 : 0,
          aiErrorCount: params.success ? 0 : 1,
          aiWebRequests: isWeb ? 1 : 0,
          aiAndroidRequests: isAndroid ? 1 : 0,
        },
      })
    );

    this.cachedSnapshot = null;
  }

  public clearCache(): void {
    this.cachedSnapshot = null;
    this.cacheFetchedAt = 0;
  }
}

export const systemService = new SystemService();
