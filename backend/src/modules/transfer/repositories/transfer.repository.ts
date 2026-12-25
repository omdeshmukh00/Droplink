import { Transfer, TransferStatus, TransferType, Prisma } from '@prisma/client';
import { prisma } from '../../../config/prisma';
import { isMongoReady, tryPrisma } from '../../../config/dualDb';
import { TransferModel, ITransfer } from '../../../models/transfer.model';
import { ITransferDocument } from '../interfaces/transfer.interface';
import { TransferStatusType } from '../constants/transfer.constants';
import { DriveMetadata } from '../types/transfer.types';

function mapTransfer(record: Transfer): ITransferDocument {
  return {
    _id: record.id,
    id: record.id,
    token: record.token,
    shareId: record.shareId,
    senderId: record.senderId ?? undefined,
    driveFileId: record.driveFileId,
    originalName: record.originalName,
    storedName: record.storedName,
    mimeType: record.mimeType,
    size: Number(record.size),
    status: record.status as TransferStatusType,
    downloadCount: record.downloadCount,
    maxDownloads: record.maxDownloads,
    receiverLimitEnabled: record.receiverLimitEnabled,
    receiverLimit: record.receiverLimit ?? undefined,
    expiresAt: record.expiresAt,
    createdAt: record.createdAt,
    updatedAt: record.updatedAt,
    createdBy: record.createdBy ?? undefined,
    lastAccessedAt: record.lastAccessedAt ?? undefined,
    downloadStartedAt: record.downloadStartedAt ?? undefined,
    downloadCompletedAt: record.downloadCompletedAt ?? undefined,
    transferType: record.transferType as 'single' | 'zip',
    driveMetadata: record.driveMetadata as unknown as DriveMetadata,
  };
}

function mapMongoTransfer(doc: ITransfer): ITransferDocument {
  const idStr = String(doc._id);
  return {
    _id: idStr,
    id: idStr,
    token: doc.token,
    shareId: doc.shareId,
    senderId: doc.senderId ?? undefined,
    driveFileId: doc.driveFileId,
    originalName: doc.originalName,
    storedName: doc.storedName,
    mimeType: doc.mimeType,
    size: Number(doc.size || 0),
    status: doc.status as TransferStatusType,
    downloadCount: doc.downloadCount,
    maxDownloads: doc.maxDownloads,
    receiverLimitEnabled: Boolean(doc.receiverLimitEnabled),
    receiverLimit: doc.receiverLimit ?? undefined,
    expiresAt: doc.expiresAt,
    createdAt: doc.createdAt,
    updatedAt: doc.updatedAt,
    createdBy: doc.createdBy ?? undefined,
    lastAccessedAt: doc.lastAccessedAt ?? undefined,
    downloadStartedAt: doc.downloadStartedAt ?? undefined,
    downloadCompletedAt: doc.downloadCompletedAt ?? undefined,
    transferType: (doc.transferType as 'single' | 'zip') || 'single',
    driveMetadata: (doc.driveMetadata || {}) as unknown as DriveMetadata,
  };
}

export class TransferRepository {
  public async create(data: Partial<ITransferDocument>): Promise<ITransferDocument> {
    let mongoMapped: ITransferDocument | null = null;

    if (isMongoReady()) {
      const mongoCreated = await TransferModel.create({
        token: data.token!,
        shareId: data.shareId!,
        senderId: data.senderId ?? null,
        driveFileId: data.driveFileId!,
        originalName: data.originalName!,
        storedName: data.storedName!,
        mimeType: data.mimeType!,
        size: Number(data.size || 0),
        status: data.status || 'UPLOADING',
        downloadCount: data.downloadCount ?? 0,
        maxDownloads: data.maxDownloads ?? 1,
        receiverLimitEnabled: data.receiverLimitEnabled ?? false,
        receiverLimit: data.receiverLimit ?? null,
        expiresAt: data.expiresAt!,
        createdBy: data.createdBy ?? null,
        transferType: data.transferType || 'single',
        driveMetadata: (data.driveMetadata || {}) as Record<string, unknown>,
      });
      mongoMapped = mapMongoTransfer(mongoCreated);
    }

    const prismaCreated = await tryPrisma(
      'transfer.create',
      () =>
        prisma.transfer.create({
          data: {
            token: data.token!,
            shareId: data.shareId!,
            senderId: data.senderId ?? null,
            driveFileId: data.driveFileId!,
            originalName: data.originalName!,
            storedName: data.storedName!,
            mimeType: data.mimeType!,
            size: BigInt(data.size || 0),
            status: (data.status as TransferStatus) || TransferStatus.UPLOADING,
            downloadCount: data.downloadCount ?? 0,
            maxDownloads: data.maxDownloads ?? 1,
            receiverLimitEnabled: data.receiverLimitEnabled ?? false,
            receiverLimit: data.receiverLimit ?? null,
            expiresAt: data.expiresAt!,
            createdBy: data.createdBy ?? null,
            transferType: (data.transferType as TransferType) || TransferType.single,
            driveMetadata: (data.driveMetadata || {}) as unknown as Prisma.InputJsonValue,
          },
        }),
      !mongoMapped
    );

    if (prismaCreated) return mapTransfer(prismaCreated);
    if (mongoMapped) return mongoMapped;
    throw new Error('Failed to create transfer record across both databases');
  }

  public async findByToken(token: string): Promise<ITransferDocument | null> {
    const prismaRecord = await tryPrisma('transfer.findByToken', () =>
      prisma.transfer.findUnique({ where: { token } })
    );
    if (prismaRecord) return mapTransfer(prismaRecord);

    if (isMongoReady()) {
      const mongoRecord = await TransferModel.findOne({ token }).exec();
      if (mongoRecord) return mapMongoTransfer(mongoRecord);
    }
    return null;
  }

  public async findByShareId(shareId: string): Promise<ITransferDocument | null> {
    const prismaRecord = await tryPrisma('transfer.findByShareId', () =>
      prisma.transfer.findUnique({ where: { shareId } })
    );
    if (prismaRecord) return mapTransfer(prismaRecord);

    if (isMongoReady()) {
      const mongoRecord = await TransferModel.findOne({ shareId }).exec();
      if (mongoRecord) return mapMongoTransfer(mongoRecord);
    }
    return null;
  }

  public async incrementDownloadCount(id: string, maxAllowed: number): Promise<ITransferDocument | null> {
    let mongoDoc: ITransfer | null = null;
    if (isMongoReady()) {
      mongoDoc = await TransferModel.findOneAndUpdate(
        {
          $or: [{ _id: id.match(/^[0-9a-fA-F]{24}$/) ? id : undefined }, { token: id }].filter(
            (q) => q._id !== undefined || q.token !== undefined
          ),
          downloadCount: { $lt: maxAllowed },
          status: { $in: ['READY', 'DOWNLOADING'] },
        },
        {
          $inc: { downloadCount: 1 },
          $set: {
            status: 'DOWNLOADING',
            downloadStartedAt: new Date(),
            lastAccessedAt: new Date(),
          },
        },
        { new: true }
      ).exec();
    }

    const prismaRecord = await tryPrisma('transfer.incrementDownloadCount', async () => {
      const updated = await prisma.transfer.updateMany({
        where: {
          OR: [{ id }, { token: id }],
          downloadCount: { lt: maxAllowed },
          status: { in: [TransferStatus.READY, TransferStatus.DOWNLOADING] },
        },
        data: {
          downloadCount: { increment: 1 },
          status: TransferStatus.DOWNLOADING,
          downloadStartedAt: new Date(),
          lastAccessedAt: new Date(),
        },
      });
      if (updated.count === 0) return null;
      return prisma.transfer.findFirst({ where: { OR: [{ id }, { token: id }] } });
    });

    if (prismaRecord) return mapTransfer(prismaRecord);
    return mongoDoc ? mapMongoTransfer(mongoDoc) : null;
  }

  public async updateStatus(
    id: string,
    status: TransferStatusType,
    extraData?: Partial<ITransferDocument>
  ): Promise<ITransferDocument | null> {
    let mongoUpdated: ITransfer | null = null;
    if (isMongoReady()) {
      const setPayload: Record<string, unknown> = { status };
      if (extraData?.downloadCompletedAt !== undefined) setPayload.downloadCompletedAt = extraData.downloadCompletedAt;
      if (extraData?.downloadStartedAt !== undefined) setPayload.downloadStartedAt = extraData.downloadStartedAt;
      if (extraData?.lastAccessedAt !== undefined) setPayload.lastAccessedAt = extraData.lastAccessedAt;

      mongoUpdated = await TransferModel.findOneAndUpdate(
        {
          $or: [{ _id: id.match(/^[0-9a-fA-F]{24}$/) ? id : undefined }, { token: id }].filter(
            (q) => q._id !== undefined || q.token !== undefined
          ),
        },
        { $set: setPayload },
        { new: true }
      ).exec();
    }

    const prismaUpdated = await tryPrisma('transfer.updateStatus', async () => {
      const target = await prisma.transfer.findFirst({
        where: { OR: [{ id }, { token: id }] },
      });
      if (!target) return null;

      const updateData: Prisma.TransferUpdateInput = {
        status: status as TransferStatus,
      };
      if (extraData) {
        if (extraData.downloadCompletedAt !== undefined) updateData.downloadCompletedAt = extraData.downloadCompletedAt;
        if (extraData.downloadStartedAt !== undefined) updateData.downloadStartedAt = extraData.downloadStartedAt;
        if (extraData.lastAccessedAt !== undefined) updateData.lastAccessedAt = extraData.lastAccessedAt;
      }

      return prisma.transfer.update({
        where: { id: target.id },
        data: updateData,
      });
    });

    if (prismaUpdated) return mapTransfer(prismaUpdated);
    return mongoUpdated ? mapMongoTransfer(mongoUpdated) : null;
  }

  public async deleteByToken(token: string): Promise<ITransferDocument | null> {
    let mongoDeleted: ITransfer | null = null;
    if (isMongoReady()) {
      mongoDeleted = await TransferModel.findOneAndUpdate(
        { token },
        { $set: { status: 'DELETED' } },
        { new: true }
      ).exec();
    }

    const prismaDeleted = await tryPrisma('transfer.deleteByToken', async () => {
      try {
        return await prisma.transfer.update({
          where: { token },
          data: { status: TransferStatus.DELETED },
        });
      } catch {
        return null;
      }
    });

    if (prismaDeleted) return mapTransfer(prismaDeleted);
    return mongoDeleted ? mapMongoTransfer(mongoDeleted) : null;
  }

  public async findExpired(now: Date = new Date()): Promise<ITransferDocument[]> {
    const prismaRecords = await tryPrisma('transfer.findExpired', () =>
      prisma.transfer.findMany({
        where: {
          OR: [
            { expiresAt: { lte: now }, status: { not: TransferStatus.DELETED } },
            { status: TransferStatus.EXPIRED },
          ],
        },
      })
    );

    if (prismaRecords && prismaRecords.length > 0) {
      return prismaRecords.map(mapTransfer);
    }

    if (isMongoReady()) {
      const mongoRecords = await TransferModel.find({
        $or: [
          { expiresAt: { $lte: now }, status: { $ne: 'DELETED' } },
          { status: 'EXPIRED' },
        ],
      }).exec();
      return mongoRecords.map(mapMongoTransfer);
    }

    return prismaRecords ? prismaRecords.map(mapTransfer) : [];
  }
}

export const transferRepository = new TransferRepository();
