import mongoose, { Schema, Document } from 'mongoose';

export interface ITransferFile {
  originalName: string;
  filename: string;
  path: string;
  size: number;
  mimeType: string;
}

export interface IZipFile {
  filename: string;
  path: string;
  size: number;
}

export type TransferStatus =
  | 'UPLOADING'
  | 'READY'
  | 'DOWNLOADING'
  | 'COMPLETED'
  | 'EXPIRED'
  | 'DELETED'
  | 'FAILED'
  | 'ready'
  | 'downloaded'
  | 'expired'
  | 'deleted';

export interface ITransfer extends Document {
  token: string;
  shareId: string;
  senderId?: string | null;
  driveFileId: string;
  originalName: string;
  storedName: string;
  mimeType: string;
  size: number;
  status: TransferStatus;
  downloadCount: number;
  maxDownloads: number;
  receiverLimitEnabled: boolean;
  receiverLimit?: number | null;
  expiresAt: Date;
  createdBy?: string | null;
  lastAccessedAt?: Date | null;
  downloadStartedAt?: Date | null;
  downloadCompletedAt?: Date | null;
  transferType: 'single' | 'zip';
  driveMetadata: Record<string, unknown>;
  files?: ITransferFile[];
  totalSize?: number;
  zipFile?: IZipFile;
  createdAt: Date;
  updatedAt: Date;
}

const TransferSchema = new Schema<ITransfer>(
  {
    token: {
      type: String,
      required: true,
      unique: true,
      index: true,
    },
    shareId: {
      type: String,
      required: true,
      unique: true,
      index: true,
    },
    senderId: {
      type: String,
      default: null,
      index: true,
    },
    driveFileId: {
      type: String,
      required: true,
      default: 'p2p_direct',
    },
    originalName: {
      type: String,
      required: true,
    },
    storedName: {
      type: String,
      required: true,
    },
    mimeType: {
      type: String,
      required: true,
      default: 'application/octet-stream',
    },
    size: {
      type: Number,
      required: true,
      default: 0,
    },
    status: {
      type: String,
      enum: [
        'UPLOADING',
        'READY',
        'DOWNLOADING',
        'COMPLETED',
        'EXPIRED',
        'DELETED',
        'FAILED',
        'ready',
        'downloaded',
        'expired',
        'deleted',
      ],
      default: 'UPLOADING',
      index: true,
    },
    downloadCount: {
      type: Number,
      required: true,
      default: 0,
    },
    maxDownloads: {
      type: Number,
      required: true,
      default: 1,
    },
    receiverLimitEnabled: {
      type: Boolean,
      default: false,
    },
    receiverLimit: {
      type: Number,
      default: null,
    },
    expiresAt: {
      type: Date,
      required: true,
      index: true,
    },
    createdBy: {
      type: String,
      default: null,
    },
    lastAccessedAt: {
      type: Date,
      default: null,
    },
    downloadStartedAt: {
      type: Date,
      default: null,
    },
    downloadCompletedAt: {
      type: Date,
      default: null,
    },
    transferType: {
      type: String,
      enum: ['single', 'zip'],
      default: 'single',
    },
    driveMetadata: {
      type: Schema.Types.Mixed,
      default: {},
    },
  },
  {
    collection: 'transfers',
    timestamps: true,
  }
);

export const TransferModel: mongoose.Model<ITransfer> =
  (mongoose.models.Transfer as mongoose.Model<ITransfer>) ||
  mongoose.model<ITransfer>('Transfer', TransferSchema);
