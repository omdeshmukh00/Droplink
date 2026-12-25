import { Sender } from '@prisma/client';
import { prisma } from '../../../config/prisma';
import { isMongoReady, tryPrisma } from '../../../config/dualDb';
import { SenderMongoModel } from '../../../models/sender.model';

export interface ISender {
  id: string;
  senderCode: string;
  senderName?: string;
  createdAt: Date;
  updatedAt: Date;
}

export class SenderRepository {
  public async findOrCreateSender(senderCode: string, senderName?: string): Promise<ISender> {
    let mongoDoc: ISender | null = null;

    if (isMongoReady()) {
      const existingMongo = await SenderMongoModel.findOne({ senderCode }).exec();
      if (existingMongo) {
        if (senderName && existingMongo.senderName !== senderName) {
          existingMongo.senderName = senderName;
          await existingMongo.save();
        }
        mongoDoc = this.mapMongoSender(existingMongo);
      } else {
        const createdMongo = await SenderMongoModel.create({
          senderCode,
          senderName: senderName || null,
        });
        mongoDoc = this.mapMongoSender(createdMongo);
      }
    }

    const prismaRecord = await tryPrisma(
      'sender.findOrCreateSender',
      async () => {
        const existing = await prisma.sender.findUnique({ where: { senderCode } });
        if (existing) {
          if (senderName && existing.senderName !== senderName) {
            return prisma.sender.update({
              where: { id: existing.id },
              data: { senderName },
            });
          }
          return existing;
        }
        return prisma.sender.create({
          data: {
            senderCode,
            senderName: senderName || null,
          },
        });
      },
      !mongoDoc
    );

    if (prismaRecord) {
      return this.mapSender(prismaRecord);
    }
    if (mongoDoc) {
      return mongoDoc;
    }
    throw new Error('Failed to create or fetch sender across both databases');
  }

  public async findByCode(senderCode: string): Promise<ISender | null> {
    const prismaRecord = await tryPrisma('sender.findByCode', () =>
      prisma.sender.findUnique({ where: { senderCode } })
    );
    if (prismaRecord) return this.mapSender(prismaRecord);

    if (isMongoReady()) {
      const mongoRecord = await SenderMongoModel.findOne({ senderCode }).exec();
      if (mongoRecord) return this.mapMongoSender(mongoRecord);
    }
    return null;
  }

  public async findById(id: string): Promise<ISender | null> {
    const prismaRecord = await tryPrisma('sender.findById', () =>
      prisma.sender.findUnique({ where: { id } })
    );
    if (prismaRecord) return this.mapSender(prismaRecord);

    if (isMongoReady()) {
      const mongoRecord = await SenderMongoModel.findById(id).catch(() => null);
      if (mongoRecord) return this.mapMongoSender(mongoRecord);
    }
    return null;
  }

  private mapSender(record: Sender): ISender {
    return {
      id: record.id,
      senderCode: record.senderCode,
      senderName: record.senderName ?? undefined,
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
    };
  }

  private mapMongoSender(record: {
    _id: unknown;
    senderCode: string;
    senderName?: string | null;
    createdAt: Date;
    updatedAt: Date;
  }): ISender {
    return {
      id: String(record._id),
      senderCode: record.senderCode,
      senderName: record.senderName ?? undefined,
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
    };
  }
}

export const senderRepository = new SenderRepository();
