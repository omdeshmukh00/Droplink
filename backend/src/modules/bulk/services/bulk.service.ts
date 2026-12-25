import crypto from 'crypto';
import { prisma } from '../../../config/prisma';
import { isMongoReady, tryPrisma } from '../../../config/dualDb';
import { BulkSession as BulkSessionMongo, IBulkSession } from '../../../models/bulkSession.model';
import { BulkParticipant as BulkParticipantMongo, IBulkParticipant } from '../../../models/bulkParticipant.model';
import { BulkSession, BulkParticipant, BulkSessionStatus, BulkParticipantStatus } from '@prisma/client';
import { BulkSessionStatus as BulkSessionStatusType } from '../../../models/bulkSession.model';
import { env } from '../../../config/env';
import { logger } from '../../../utils/logger';

function mapBulkSession(record: BulkSession): IBulkSession {
  return {
    _id: record.id,
    id: record.id,
    sessionId: record.sessionId,
    bulkCode: record.bulkCode,
    status: record.status as BulkSessionStatusType,
    hostSocketId: record.hostSocketId ?? undefined,
    lastHostHeartbeat: record.lastHostHeartbeat,
    createdAt: record.createdAt,
    updatedAt: record.updatedAt,
    closedAt: record.closedAt ?? undefined,
    participantCount: record.participantCount,
    maxParticipants: record.maxParticipants,
    settings: record.settings as unknown as {
      autoVerify: boolean;
      requireHostVerification: boolean;
      verificationCode?: string;
    },
  };
}

function mapMongoBulkSession(doc: IBulkSession): IBulkSession {
  return {
    _id: String(doc._id),
    id: String(doc._id),
    sessionId: doc.sessionId,
    bulkCode: doc.bulkCode,
    status: doc.status,
    hostSocketId: doc.hostSocketId ?? undefined,
    lastHostHeartbeat: doc.lastHostHeartbeat,
    createdAt: doc.createdAt,
    updatedAt: doc.updatedAt,
    closedAt: doc.closedAt ?? undefined,
    participantCount: doc.participantCount,
    maxParticipants: doc.maxParticipants,
    settings: doc.settings,
  };
}

function mapBulkParticipant(record: BulkParticipant): IBulkParticipant {
  return {
    _id: record.id,
    id: record.id,
    participantId: record.participantId,
    sessionId: record.sessionId,
    displayName: record.displayName,
    socketId: record.socketId ?? undefined,
    joinedAt: record.joinedAt,
    lastSeenAt: record.lastSeenAt,
    status: record.status as 'CONNECTED' | 'DISCONNECTED' | 'LEFT',
    filesUploaded: record.filesUploaded,
    totalBytesUploaded: Number(record.totalBytesUploaded),
    createdAt: record.createdAt,
    updatedAt: record.updatedAt,
  };
}

function mapMongoBulkParticipant(doc: IBulkParticipant): IBulkParticipant {
  return {
    _id: String(doc._id),
    id: String(doc._id),
    participantId: doc.participantId,
    sessionId: doc.sessionId,
    displayName: doc.displayName,
    socketId: doc.socketId ?? undefined,
    joinedAt: doc.joinedAt,
    lastSeenAt: doc.lastSeenAt,
    status: doc.status,
    filesUploaded: doc.filesUploaded,
    totalBytesUploaded: Number(doc.totalBytesUploaded || 0),
    createdAt: doc.createdAt,
    updatedAt: doc.updatedAt,
  };
}

export class BulkService {
  private static instance: BulkService;
  private isCheckingStale: boolean = false;
  private readonly prismaClient: typeof prisma;
  private readonly useCustomPrisma: boolean;

  constructor(prismaClient?: typeof prisma) {
    this.useCustomPrisma = Boolean(prismaClient);
    this.prismaClient = prismaClient ?? prisma;
  }

  public static getInstance(): BulkService {
    if (!BulkService.instance) {
      BulkService.instance = new BulkService();
    }
    return BulkService.instance;
  }

  private async runPrisma<T>(opName: string, fn: () => Promise<T>): Promise<T | null> {
    if (this.useCustomPrisma) {
      return fn();
    }
    return tryPrisma(opName, fn);
  }

  public async generateUniqueBulkCode(): Promise<string> {
    const maxRetries = 10;
    for (let i = 0; i < maxRetries; i++) {
      const numericCode = crypto.randomInt(100000000, 1000000000).toString();
      const existingPrisma = await this.runPrisma('bulk.checkCode', () =>
        this.prismaClient.bulkSession.findFirst({
          where: {
            bulkCode: numericCode,
            status: { in: [BulkSessionStatus.CREATING, BulkSessionStatus.ACTIVE] },
          },
        })
      );

      let existingMongo = null;
      if (!this.useCustomPrisma && isMongoReady()) {
        existingMongo = await BulkSessionMongo.findOne({
          bulkCode: numericCode,
          status: { $in: ['CREATING', 'ACTIVE'] },
        }).exec();
      }

      if (!existingPrisma && !existingMongo) {
        return numericCode;
      }
    }
    throw new Error('Failed to generate a unique Bulk Code. Please try again.');
  }

  public async createBulkSession(hostSocketId?: string, clientOrigin?: string): Promise<{
    session: IBulkSession;
    shareUrl: string;
  }> {
    if (hostSocketId) {
      await this.runPrisma('bulk.closePrevHost', () =>
        this.prismaClient.bulkSession.updateMany({
          where: { hostSocketId, status: BulkSessionStatus.ACTIVE },
          data: { status: BulkSessionStatus.CLOSED, closedAt: new Date() },
        })
      ).catch(() => null);

      if (!this.useCustomPrisma && isMongoReady()) {
        await BulkSessionMongo.updateMany(
          { hostSocketId, status: 'ACTIVE' },
          { $set: { status: 'CLOSED', closedAt: new Date() } }
        ).catch(() => null);
      }
    }

    const sessionId = `bulk_${crypto.randomBytes(12).toString('hex')}`;
    const bulkCode = await this.generateUniqueBulkCode();
    const settingsPayload = {
      autoVerify: env.AUTO_VERIFY,
      requireHostVerification: !env.AUTO_VERIFY,
    };

    let mongoSession: IBulkSession | null = null;
    if (!this.useCustomPrisma && isMongoReady()) {
      const createdMongo = await BulkSessionMongo.create({
        sessionId,
        bulkCode,
        status: 'ACTIVE',
        hostSocketId: hostSocketId || undefined,
        lastHostHeartbeat: new Date(),
        participantCount: 0,
        maxParticipants: env.MAX_BULK_PARTICIPANTS || 50,
        settings: settingsPayload,
      });
      mongoSession = mapMongoBulkSession(createdMongo);
    }

    const createdPrisma = await this.runPrisma('bulk.createSession', () =>
      this.prismaClient.bulkSession.create({
        data: {
          sessionId,
          bulkCode,
          status: BulkSessionStatus.ACTIVE,
          hostSocketId: hostSocketId || null,
          lastHostHeartbeat: new Date(),
          participantCount: 0,
          maxParticipants: env.MAX_BULK_PARTICIPANTS || 50,
          settings: settingsPayload,
        },
      })
    );

    const session = createdPrisma ? mapBulkSession(createdPrisma) : mongoSession;
    if (!session) {
      throw new Error('Failed to create Bulk Session across both databases.');
    }

    let baseClientUrl = env.CLIENT_URL;
    if (clientOrigin) {
      try {
        const parsed = new URL(clientOrigin);
        baseClientUrl = `${parsed.protocol}//${parsed.host}`;
      } catch {
        baseClientUrl = clientOrigin.replace(/\/+$/, '');
      }
    }

    const shareUrl = `${baseClientUrl}/bulk?code=${bulkCode}`;
    logger.info(`📦 Bulk Session Created: ${sessionId} (Code: ${bulkCode}, URL: ${shareUrl})`);

    return { session, shareUrl };
  }

  public async getSessionByCode(codeOrId: string): Promise<IBulkSession | null> {
    const normalized = codeOrId.replace(/\s+/g, '').replace(/-/g, '').trim();

    const prismaRecord = await this.runPrisma('bulk.getSessionByCode', () =>
      this.prismaClient.bulkSession.findFirst({
        where: {
          OR: [{ bulkCode: normalized }, { sessionId: normalized }],
          status: BulkSessionStatus.ACTIVE,
        },
      })
    );

    let session: IBulkSession | null = prismaRecord ? mapBulkSession(prismaRecord) : null;

    if (!session && !this.useCustomPrisma && isMongoReady()) {
      const mongoRecord = await BulkSessionMongo.findOne({
        $or: [{ bulkCode: normalized }, { sessionId: normalized }],
        status: 'ACTIVE',
      }).exec();
      if (mongoRecord) session = mapMongoBulkSession(mongoRecord);
    }

    if (!session) return null;

    const timeoutMs = env.BULK_HOST_TIMEOUT || 15000;
    const cutoff = new Date(Date.now() - timeoutMs);
    if (session.lastHostHeartbeat && session.lastHostHeartbeat < cutoff) {
      logger.info(`⏳ Stale session detected for code ${session.bulkCode}. Closing session.`);
      await this.closeSession(session.sessionId, 'Host heartbeat timeout');
      return null;
    }

    return session;
  }

  public async joinBulkSession(
    codeOrId: string,
    displayName: string,
    socketId?: string
  ): Promise<{
    session: IBulkSession;
    participant: IBulkParticipant;
  }> {
    const session = await this.getSessionByCode(codeOrId);
    if (!session) {
      throw new Error('Bulk session not found or has ended');
    }
    if (session.status !== 'ACTIVE') {
      throw new Error('Bulk session is no longer active');
    }

    const sanitizedName = displayName.trim().substring(0, env.MAX_DISPLAY_NAME_LENGTH || 40);
    if (!sanitizedName) {
      throw new Error('Valid display name is required');
    }

    if (socketId) {
      await this.runPrisma('bulk.dedupParticipant', () =>
        this.prismaClient.bulkParticipant.updateMany({
          where: {
            sessionId: session.sessionId,
            socketId,
            status: BulkParticipantStatus.CONNECTED,
          },
          data: {
            status: BulkParticipantStatus.LEFT,
            lastSeenAt: new Date(),
          },
        })
      ).catch(() => null);

      if (!this.useCustomPrisma && isMongoReady()) {
        await BulkParticipantMongo.updateMany(
          { sessionId: session.sessionId, socketId, status: 'CONNECTED' },
          { $set: { status: 'LEFT', lastSeenAt: new Date() } }
        ).catch(() => null);
      }
    }

    const participantId = `part_${crypto.randomBytes(8).toString('hex')}`;
    let mongoResult: { session: IBulkSession; participant: IBulkParticipant } | null = null;

    if (!this.useCustomPrisma && isMongoReady()) {
      const createdP = await BulkParticipantMongo.create({
        participantId,
        sessionId: session.sessionId,
        displayName: sanitizedName,
        socketId: socketId || undefined,
        status: 'CONNECTED',
      });
      const activeMongoCount = await BulkParticipantMongo.countDocuments({
        sessionId: session.sessionId,
        status: 'CONNECTED',
      });
      const updatedSess = await BulkSessionMongo.findOneAndUpdate(
        { sessionId: session.sessionId },
        { $set: { participantCount: activeMongoCount } },
        { new: true }
      ).exec();
      mongoResult = {
        session: updatedSess ? mapMongoBulkSession(updatedSess) : { ...session, participantCount: activeMongoCount },
        participant: mapMongoBulkParticipant(createdP),
      };
    }

    const prismaResult = await this.runPrisma('bulk.join', async () => {
      const createdParticipant = await this.prismaClient.bulkParticipant.create({
        data: {
          participantId,
          sessionId: session.sessionId,
          displayName: sanitizedName,
          socketId: socketId || null,
          status: BulkParticipantStatus.CONNECTED,
        },
      });
      const activeCount = await this.prismaClient.bulkParticipant.count({
        where: {
          sessionId: session.sessionId,
          status: BulkParticipantStatus.CONNECTED,
        },
      });
      const updatedSessionRecord = await this.prismaClient.bulkSession.update({
        where: { sessionId: session.sessionId },
        data: { participantCount: activeCount },
      });
      return {
        session: mapBulkSession(updatedSessionRecord),
        participant: mapBulkParticipant(createdParticipant),
      };
    });

    const finalResult = prismaResult ?? mongoResult;
    if (!finalResult) {
      throw new Error('Failed to join bulk session across both databases');
    }

    logger.info(`👤 Student '${sanitizedName}' joined Bulk Session ${session.sessionId}`);
    return finalResult;
  }

  public async markParticipantLeft(params: {
    sessionId: string;
    participantId?: string;
    socketId?: string;
  }): Promise<IBulkParticipant | null> {
    const { sessionId, participantId, socketId } = params;
    if (!sessionId || (!participantId && !socketId)) return null;

    let mongoTarget: IBulkParticipant | null = null;
    if (!this.useCustomPrisma && isMongoReady()) {
      const filter: Record<string, unknown> = participantId
        ? { sessionId, status: 'CONNECTED', participantId }
        : { sessionId, status: 'CONNECTED', socketId: socketId || undefined };
      const found = await BulkParticipantMongo.findOne(filter).sort({ joinedAt: -1 }).exec();
      if (found) mongoTarget = mapMongoBulkParticipant(found);

      const orConds = [];
      if (participantId) orConds.push({ participantId });
      if (socketId) orConds.push({ socketId });
      await BulkParticipantMongo.updateMany(
        { sessionId, status: 'CONNECTED', $or: orConds },
        { $set: { status: 'LEFT', lastSeenAt: new Date() } }
      ).catch(() => null);

      const activeMongoCount = await BulkParticipantMongo.countDocuments({ sessionId, status: 'CONNECTED' }).catch(() => 0);
      await BulkSessionMongo.updateMany({ sessionId }, { $set: { participantCount: activeMongoCount } }).catch(() => null);
    }

    const prismaTarget = await this.runPrisma('bulk.markParticipantLeft', async () => {
      const target = await this.prismaClient.bulkParticipant
        .findFirst({
          where: {
            sessionId,
            status: BulkParticipantStatus.CONNECTED,
            ...(participantId ? { participantId } : { socketId }),
          },
          orderBy: { joinedAt: 'desc' },
        })
        .catch(() => null);

      await this.prismaClient.bulkParticipant
        .updateMany({
          where: {
            sessionId,
            status: BulkParticipantStatus.CONNECTED,
            ...(participantId && socketId
              ? { OR: [{ participantId }, { socketId }] }
              : participantId
              ? { participantId }
              : { socketId }),
          },
          data: {
            status: BulkParticipantStatus.LEFT,
            lastSeenAt: new Date(),
          },
        })
        .catch(() => null);

      const activeCount = await this.prismaClient.bulkParticipant
        .count({
          where: {
            sessionId,
            status: BulkParticipantStatus.CONNECTED,
          },
        })
        .catch(() => 0);

      await this.prismaClient.bulkSession
        .updateMany({
          where: { sessionId },
          data: { participantCount: activeCount },
        })
        .catch(() => null);

      return target ? mapBulkParticipant(target) : null;
    });

    return prismaTarget ?? mongoTarget;
  }

  public async pruneDisconnectedParticipants(
    sessionId: string,
    activeRoomSocketIds: string[],
    graceMs = 6000
  ): Promise<number> {
    const cutoff = new Date(Date.now() - graceMs);
    const activeSet = new Set(activeRoomSocketIds);

    let mongoPruned = 0;
    if (!this.useCustomPrisma && isMongoReady()) {
      const mongoCandidates = await BulkParticipantMongo.find({
        sessionId,
        status: 'CONNECTED',
        lastSeenAt: { $lt: cutoff },
        socketId: { $ne: null },
      }).exec();
      const staleMongoIds = mongoCandidates
        .filter((p) => p.socketId && !activeSet.has(p.socketId))
        .map((p) => p._id);

      if (staleMongoIds.length > 0) {
        await BulkParticipantMongo.updateMany(
          { _id: { $in: staleMongoIds } },
          { $set: { status: 'LEFT', lastSeenAt: new Date() } }
        ).catch(() => null);
        const activeMongo = await BulkParticipantMongo.countDocuments({ sessionId, status: 'CONNECTED' }).catch(() => 0);
        await BulkSessionMongo.updateMany({ sessionId }, { $set: { participantCount: activeMongo } }).catch(() => null);
        mongoPruned = staleMongoIds.length;
      }
    }

    const prismaPruned = await this.runPrisma('bulk.pruneDisconnected', async () => {
      const candidates = await this.prismaClient.bulkParticipant
        .findMany({
          where: {
            sessionId,
            status: BulkParticipantStatus.CONNECTED,
            lastSeenAt: { lt: cutoff },
            socketId: { not: null },
          },
        })
        .catch(() => []);

      const staleIds = candidates
        .filter((p) => p.socketId && !activeSet.has(p.socketId))
        .map((p) => p.id);

      if (staleIds.length === 0) return 0;

      await this.prismaClient.bulkParticipant
        .updateMany({
          where: { id: { in: staleIds } },
          data: { status: BulkParticipantStatus.LEFT, lastSeenAt: new Date() },
        })
        .catch(() => null);

      const activeCount = await this.prismaClient.bulkParticipant
        .count({
          where: { sessionId, status: BulkParticipantStatus.CONNECTED },
        })
        .catch(() => 0);

      await this.prismaClient.bulkSession
        .updateMany({
          where: { sessionId },
          data: { participantCount: activeCount },
        })
        .catch(() => null);

      return staleIds.length;
    });

    return prismaPruned ?? mongoPruned;
  }

  public async getActiveParticipants(sessionId: string): Promise<IBulkParticipant[]> {
    const prismaRecords = await this.runPrisma('bulk.getActiveParticipants', () =>
      this.prismaClient.bulkParticipant.findMany({
        where: {
          sessionId,
          status: BulkParticipantStatus.CONNECTED,
        },
        orderBy: { joinedAt: 'asc' },
      })
    );

    if (prismaRecords) {
      return prismaRecords.map(mapBulkParticipant);
    }

    if (!this.useCustomPrisma && isMongoReady()) {
      const mongoRecords = await BulkParticipantMongo.find({
        sessionId,
        status: 'CONNECTED',
      })
        .sort({ joinedAt: 1 })
        .exec();
      return mongoRecords.map(mapMongoBulkParticipant);
    }

    return [];
  }

  public async updateParticipantStatus(
    participantId: string,
    status: 'CONNECTED' | 'DISCONNECTED' | 'LEFT',
    socketId?: string
  ): Promise<boolean> {
    let mongoOk = false;
    if (!this.useCustomPrisma && isMongoReady()) {
      const res = await BulkParticipantMongo.updateMany(
        { participantId },
        {
          $set: {
            status,
            ...(socketId ? { socketId } : {}),
            lastSeenAt: new Date(),
          },
        }
      ).catch(() => ({ modifiedCount: 0 }));
      mongoOk = (res.modifiedCount || 0) > 0;
    }

    const prismaOk = await this.runPrisma('bulk.updateParticipantStatus', async () => {
      const updated = await this.prismaClient.bulkParticipant
        .updateMany({
          where: { participantId },
          data: {
            status: status as BulkParticipantStatus,
            ...(socketId ? { socketId } : {}),
            lastSeenAt: new Date(),
          },
        })
        .catch(() => ({ count: 0 }));
      return updated.count > 0;
    });

    return Boolean(prismaOk || mongoOk);
  }

  public async updateHeartbeat(sessionId: string, hostSocketId?: string): Promise<boolean> {
    let mongoOk = false;
    if (!this.useCustomPrisma && isMongoReady()) {
      const res = await BulkSessionMongo.updateMany(
        { sessionId, status: 'ACTIVE' },
        {
          $set: {
            lastHostHeartbeat: new Date(),
            ...(hostSocketId ? { hostSocketId } : {}),
          },
        }
      ).catch(() => ({ modifiedCount: 0 }));
      mongoOk = (res.modifiedCount || 0) > 0;
    }

    const prismaOk = await this.runPrisma('bulk.updateHeartbeat', async () => {
      const session = await this.prismaClient.bulkSession.findFirst({
        where: { sessionId, status: BulkSessionStatus.ACTIVE },
      });
      if (!session) return false;

      await this.prismaClient.bulkSession.update({
        where: { id: session.id },
        data: {
          lastHostHeartbeat: new Date(),
          ...(hostSocketId ? { hostSocketId } : {}),
        },
      });
      return true;
    });

    return Boolean(prismaOk || mongoOk);
  }

  public async closeSession(sessionId: string, reason = 'Host ended session'): Promise<IBulkSession | null> {
    let mongoClosed: IBulkSession | null = null;
    if (!this.useCustomPrisma && isMongoReady()) {
      const updatedMongo = await BulkSessionMongo.findOneAndUpdate(
        { sessionId, status: { $ne: 'CLOSED' } },
        { $set: { status: 'CLOSED', closedAt: new Date() } },
        { new: true }
      ).exec();
      await BulkParticipantMongo.updateMany({ sessionId }, { $set: { status: 'LEFT' } }).catch(() => null);
      if (updatedMongo) mongoClosed = mapMongoBulkSession(updatedMongo);
    }

    const prismaClosed = await this.runPrisma('bulk.closeSession', async () => {
      const session = await this.prismaClient.bulkSession.findFirst({
        where: { sessionId, status: { not: BulkSessionStatus.CLOSED } },
      });
      if (!session) return null;

      const closedRecord = await this.prismaClient.bulkSession.update({
        where: { id: session.id },
        data: {
          status: BulkSessionStatus.CLOSED,
          closedAt: new Date(),
        },
      });

      await this.prismaClient.bulkParticipant.updateMany({
        where: { sessionId },
        data: { status: BulkParticipantStatus.LEFT },
      });

      return mapBulkSession(closedRecord);
    });

    const result = prismaClosed ?? mongoClosed;
    if (result) {
      logger.info(`📦 Bulk Session Closed: ${sessionId} (${reason})`);
    }
    return result;
  }

  public async checkStaleSessions(): Promise<string[]> {
    if (this.isCheckingStale) return [];

    this.isCheckingStale = true;
    try {
      const timeoutMs = env.BULK_HOST_TIMEOUT || 15000;
      const cutoff = new Date(Date.now() - timeoutMs);
      const closedSet = new Set<string>();

      const stalePrisma = await this.runPrisma('bulk.findStale', () =>
        this.prismaClient.bulkSession.findMany({
          where: {
            status: BulkSessionStatus.ACTIVE,
            lastHostHeartbeat: { lt: cutoff },
          },
        })
      );

      for (const s of stalePrisma || []) {
        await this.closeSession(s.sessionId, 'Host heartbeat timeout');
        closedSet.add(s.sessionId);
      }

      if (!this.useCustomPrisma && isMongoReady()) {
        const staleMongo = await BulkSessionMongo.find({
          status: 'ACTIVE',
          lastHostHeartbeat: { $lt: cutoff },
        }).exec();
        for (const s of staleMongo) {
          if (!closedSet.has(s.sessionId)) {
            await this.closeSession(s.sessionId, 'Host heartbeat timeout');
            closedSet.add(s.sessionId);
          }
        }
      }

      return Array.from(closedSet);
    } finally {
      this.isCheckingStale = false;
    }
  }
}

export const bulkService = BulkService.getInstance();
